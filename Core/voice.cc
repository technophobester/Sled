// SPDX-License-Identifier: GPL-3.0-or-later
#include "voice.h"

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>

#include "braids/macro_oscillator.h"
#include "elements/dsp/part.h"
#include "peaks/drums/bass_drum.h"
#include "peaks/drums/fm_drum.h"
#include "peaks/drums/high_hat.h"
#include "peaks/drums/snare_drum.h"
#include "plaits/dsp/voice.h"
#include "rings/dsp/part.h"

namespace {
constexpr float kRate = 48000.0f;
constexpr int N = Voice::kBlock;
constexpr double kPi = 3.14159265358979323846;

// Windowed-sinc low-pass used to bring Braids (96 kHz) and Elements (32 kHz) to 48 kHz.
template <int L> void sinc(float* h, double cutoff, double gain) {
  double sum = 0;
  for (int i = 0; i < L; ++i) {
    const double t = i - (L - 1) / 2.0, w = 0.42 - 0.5 * std::cos(2 * kPi * i / (L - 1)) + 0.08 * std::cos(4 * kPi * i / (L - 1));
    h[i] = static_cast<float>((t == 0 ? 2 * cutoff : std::sin(2 * kPi * cutoff * t) / (kPi * t)) * w);
    sum += h[i];
  }
  for (int i = 0; i < L; ++i) h[i] = static_cast<float>(h[i] / sum * gain);
}

struct Filters {
  float down[63], up[96];
  Filters() { sinc<63>(down, 0.225, 1.0); sinc<96>(up, 0.155, 3.0); }
};
const Filters kFilters;

// Sled's own clap: a few quick bursts of hand noise, then the room of the hands.
// Controls: Spread, Tone, Decay, Body.
struct Clap {
  uint32_t seed = 1;
  int t = 1 << 30;
  float env = 0, lp[2] = {}, bp[2] = {}, hp = 0, soft = 0;
  void strike() { t = 0; env = 0; seed = 0x5eed; }
  void render(const float* c, float* out) {
    const int gap = static_cast<int>(kRate * (0.005f + 0.016f * c[0]));
    const float burst = std::exp(-1.0f / (kRate * 0.0035f));
    const float tail = std::exp(-1.0f / (kRate * (0.018f * std::pow(14.0f, c[2]))));
    const float f = 2.0f * std::sin(static_cast<float>(kPi) * 650.0f * std::pow(4.2f, c[1]) / kRate);
    const float damp = 0.95f - 0.6f * c[3];
    for (int i = 0; i < N; ++i, ++t) {
      const int k = gap > 0 ? t / gap : 0;
      if (k < 4 && t % gap == 0) env = k == 3 ? 1.0f : 0.75f + 0.08f * k;
      seed = seed * 1664525u + 1013904223u;
      const float n = static_cast<int32_t>(seed) / 2147483648.0f;
      // two band-passes in a row: the slap of the palms
      float x = n * env;
      const float h1 = x - lp[0] - damp * bp[0]; bp[0] += f * h1; lp[0] += f * bp[0];
      const float h2 = bp[0] * damp - lp[1] - 1.1f * bp[1]; bp[1] += f * h2; lp[1] += f * bp[1];
      const float air = x - hp; hp += 0.22f * air;  // hands are bright, but not hissy
      soft += 0.42f * (air - soft);
      out[i] = std::tanh(1.5f * bp[1] + 0.7f * bp[0] + 0.55f * soft) * 0.9f;
      env *= k >= 3 ? tail : burst;
    }
  }
};
}  // namespace

struct Voice::Impl {
  // Plaits
  plaits::Voice plaits;
  char plaits_ram[32768];
  // Braids
  braids::MacroOscillator braids;
  float braids_in[62 + 2 * N];
  float amp = 0;
  // Rings
  rings::Part rings;
  uint16_t rings_reverb[32768];
  // Elements
  elements::Part elements;
  uint16_t elements_reverb[32768];
  float elements_in[32 + 16];
  // Peaks
  peaks::BassDrum bd; peaks::SnareDrum sd; peaks::FmDrum fm; peaks::HighHat hh;
  peaks::GateFlags gate_flag = peaks::GATE_FLAG_LOW;
  Clap clap;

  VoiceSettings s{};
  int64_t t = 1ll << 40;   // frames since the strike
  bool strike = false;
  float dc_x = 0, dc_y = 0;

  void init_family(int f) {
    if (f == 0) {
      std::memset(plaits_ram, 0, sizeof plaits_ram);
      stmlib::BufferAllocator a(plaits_ram, sizeof plaits_ram);
      plaits.Init(&a);
    } else if (f == 1) {
      braids.Init();
      std::memset(braids_in, 0, sizeof braids_in);
    } else if (f == 2) {
      std::memset(rings_reverb, 0, sizeof rings_reverb);
      rings.Init(rings_reverb);
      rings.set_polyphony(1);
    } else if (f == 3) {
      std::memset(elements_reverb, 0, sizeof elements_reverb);
      std::memset(elements_in, 0, sizeof elements_in);
      elements.Init(elements_reverb);
      uint32_t seed[3] = {1, 2, 3};
      elements.Seed(seed, 3);
    } else if (f == 4) {
      bd.Init(); sd.Init(); fm.Init(); hh.Init();
    }
  }
};

Voice::Voice() : p_(static_cast<Impl*>(std::calloc(1, sizeof(Impl)))) {
  new (p_.get()) Impl();
  for (int f = 0; f < 5; ++f) p_->init_family(f);
  p_->s.engine = 21;
}
Voice::~Voice() { if (Impl* q = p_.release()) { q->~Impl(); std::free(q); } }

void Voice::restart_noise() { stmlib::Random::Seed(0x21); }

bool Voice::known(int e) {
  const int f = e / 100, m = e % 100;
  if (e < 0) return false;
  // Plaits 2-4 need FM presets, which Sled does not ship.
  return (f == 0 && m < 24 && !(m >= 2 && m <= 4)) || (f == 1 && m <= braids::MACRO_OSC_SHAPE_DIGITAL_MODULATION) ||
         (f == 2 && m < 6) || e == 300 || (f == 4 && m < 5) || e == 500;
}

void Voice::strike(const VoiceSettings& v) {
  Impl& p = *p_;
  if (!known(v.engine)) return;
  // Plaits glides towards new settings. A locked step should jump there, so let it settle silently first.
  const bool moved = v.engine != p.s.engine || std::memcmp(v.control, p.s.control, sizeof v.control) || std::fabs(v.note - p.s.note) > 0.01f;
  p.s = v;
  if (v.engine < 100 && moved) {
    plaits::Patch q{};
    q.note = v.note - 0.046f; q.harmonics = v.control[0]; q.timbre = v.control[1]; q.morph = v.control[2];
    q.engine = v.engine; q.decay = v.control[3]; q.lpg_colour = v.control[4];
    plaits::Modulations d{};
    d.trigger_patched = true; d.level_patched = v.gate_seconds > 0;
    plaits::Voice::Frame b[12];
    for (int i = 0; i < 100; ++i) p.plaits.Render(q, d, b, 12);
  }
  p.t = 0;
  p.strike = true;
  p.amp = 0;
  if (v.engine == 500) p.clap.strike();
}

void Voice::render(float* out) {
  Impl& p = *p_;
  const VoiceSettings& s = p.s;
  const int f = s.engine / 100, m = s.engine % 100;
  const float* c = s.control;
  const float now = p.t / kRate;
  const bool held = now < s.gate_seconds;
  if (f == 0) {
    plaits::Patch q{};
    q.note = s.note - 0.046f;  // the original hardware runs at 47872 Hz
    q.harmonics = c[0]; q.timbre = c[1]; q.morph = c[2]; q.engine = m; q.decay = c[3]; q.lpg_colour = c[4];
    plaits::Modulations d{};
    d.trigger_patched = true;
    d.trigger = s.gate_seconds > 0 ? held : now < 0.01f;
    d.level_patched = s.gate_seconds > 0;
    d.level = held ? 1.0f : 0.0f;
    plaits::Voice::Frame b[12];
    for (int k = 0; k < N; k += 12) {
      p.plaits.Render(q, d, b, 12);
      for (int i = 0; i < 12; ++i) out[k + i] = b[i].out / 32768.0f;
    }
  } else if (f == 1) {
    p.braids.set_shape(static_cast<braids::MacroOscillatorShape>(m));
    p.braids.set_pitch(static_cast<int16_t>(std::min(127.0f, std::max(0.0f, s.note)) * 128.0f));
    p.braids.set_parameters(static_cast<int16_t>(c[0] * 32767), static_cast<int16_t>(c[1] * 32767));
    if (p.strike) p.braids.Strike();
    uint8_t sync[N] = {};
    int16_t b[N];
    std::memmove(p.braids_in, p.braids_in + 2 * N, 62 * sizeof(float));
    for (int k = 0; k < 2; ++k) {
      p.braids.Render(sync, b, N);
      for (int i = 0; i < N; ++i) p.braids_in[62 + k * N + i] = b[i] / 32768.0f;
    }
    // Struck, plucked, bowed and blown models fade by themselves; the rest need an envelope.
    const bool self = m >= braids::MACRO_OSC_SHAPE_PLUCKED && m <= braids::MACRO_OSC_SHAPE_SNARE && s.fade <= 0;
    const float up = 1.0f / (kRate * std::max(0.0008f, s.attack)), down = std::exp(-4.6f / (kRate * std::max(0.005f, s.fade)));
    for (int i = 0; i < N; ++i) {
      float y = 0;
      for (int j = 0; j < 63; ++j) y += kFilters.down[j] * p.braids_in[2 * i + j];
      if (!self) {
        const float at = (p.t + i) / kRate;
        if (at < std::max(s.attack, s.gate_seconds)) p.amp = std::min(1.0f, p.amp + up); else p.amp *= down;
        y *= p.amp;
      }
      out[i] = y;
    }
  } else if (f == 2) {
    rings::PerformanceState q{};
    q.strum = p.strike; q.internal_exciter = true; q.note = s.note;
    rings::Patch r{c[0], c[1], c[2], c[3]};
    p.rings.set_model(static_cast<rings::ResonatorModel>(m));
    float in[N] = {}, aux[N];
    p.rings.Process(q, r, in, out, aux, N);
  } else if (f == 3) {
    elements::Patch* q = p.elements.mutable_patch();
    q->exciter_envelope_shape = c[0]; q->exciter_bow_level = c[1]; q->exciter_blow_level = c[2]; q->exciter_strike_level = c[3];
    q->exciter_blow_meta = c[4]; q->exciter_strike_meta = c[5];
    q->exciter_bow_timbre = c[6]; q->exciter_blow_timbre = c[7]; q->exciter_strike_timbre = c[8];
    q->resonator_geometry = c[9]; q->resonator_brightness = c[10]; q->resonator_damping = c[11]; q->resonator_position = c[12];
    q->space = c[13];
    elements::PerformanceState e{};
    e.gate = now < std::max(0.02f, s.gate_seconds) && !p.strike; e.note = s.note; e.strength = 1.0f;
    float zero[16] = {}, aux[16];
    std::memmove(p.elements_in, p.elements_in + 16, 32 * sizeof(float));
    p.elements.Process(e, zero, zero, p.elements_in + 32, aux, 16);
    for (int i = 0; i < N; ++i) {  // 2 samples in, 3 samples out
      const int pos = i * 2, base = pos / 3, phase = pos % 3;
      float y = 0;
      for (int j = 0; j < 32; ++j) y += kFilters.up[phase + 3 * j] * p.elements_in[32 + base - j];
      out[i] = y * 0.5f;
    }
  } else if (f == 4) {
    uint16_t q[4];
    for (int i = 0; i < 4; ++i) q[i] = static_cast<uint16_t>(c[i] * 65535);
    peaks::GateFlags g[N];
    int16_t b[N];
    for (int i = 0; i < N; ++i) {
      g[i] = p.strike && i == 0 ? (peaks::GATE_FLAG_RISING | peaks::GATE_FLAG_HIGH) : p.t + i < 480 ? peaks::GATE_FLAG_HIGH : peaks::GATE_FLAG_LOW;
    }
    if (m == 0) { p.bd.Configure(q, peaks::CONTROL_MODE_FULL); p.bd.Process(g, b, N); }
    else if (m == 1) { p.sd.Configure(q, peaks::CONTROL_MODE_FULL); p.sd.Process(g, b, N); }
    else if (m == 4) { p.hh.Process(g, b, N); }
    else { p.fm.set_sd_range(m == 3); p.fm.Configure(q, peaks::CONTROL_MODE_FULL); p.fm.Process(g, b, N); }
    for (int i = 0; i < N; ++i) out[i] = b[i] / 32768.0f;
  } else {
    p.clap.render(c, out);
  }
  for (int i = 0; i < N; ++i) {  // remove DC, as the hardware's outputs do
    float x = out[i];
    if (!std::isfinite(x)) x = 0;
    p.dc_y = x - p.dc_x + 0.99843f * p.dc_y;
    p.dc_x = x;
    out[i] = p.dc_y * s.velocity;
  }
  p.strike = false;
  p.t += N;
}
