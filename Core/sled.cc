// SPDX-License-Identifier: GPL-3.0-or-later
#include "sled.h"

#include <algorithm>
#include <atomic>
#include <cmath>

#include "sst/filters++.h"
#include "voice.h"

namespace {
constexpr double kRate = 48000.0;
constexpr int N = Voice::kBlock;
constexpr auto relaxed = std::memory_order_relaxed;
namespace sf = sst::filtersplusplus;

template <class T> using A = std::atomic<T>;
bool ok(int t) { return t >= 0 && t < SLED_TRACKS; }
bool ok(int t, int s) { return ok(t) && s >= 0 && s < SLED_STEPS; }

struct Step {
  A<uint8_t> on{0}, notes_used{0};
  A<float> velocity{1.0f};
  A<uint32_t> locked{0};
  A<float> lock[SLED_PARAMS]{};
  A<float> note[SLED_NOTES]{};
};

struct Track {
  // written by the app
  A<float> param[SLED_PARAMS]{};
  A<int> mute{0}, solo{0}, choke{0}, now{-2};
  Step step[SLED_STEPS];
  // read by the app
  A<uint64_t> hits{0};
  A<float> meter{0};
  // audio thread only
  Voice voice[SLED_NOTES];
  int voices = 0;            // how many sound right now
  float buf[N]{};
  int left = 0;              // unread frames in buf
  float level = 0, pan_l = 0.7f, pan_r = 0.7f, last = 0, residue = 0;
  float gain = 1;            // fades when muted or choked
  bool choked = false;
  int quiet = 1 << 30;       // blocks without sound
  sf::Filter filter;
  int filter_type = 0;
  float cutoff = 0, reso = 0;
};
}  // namespace

struct SledCore {
  Track track[SLED_TRACKS];
  A<bool> playing{false};
  A<float> bpm{120}, swing{0};
  A<int> length{16}, at{-1};
  bool was_playing = false;
  int next = 0;
  double wait = 0;  // frames until the next step

  static bool set_filter(Track& t, int type) {
    using namespace sf;
    static constexpr struct { uint32_t model, pass, slope, drive, sub; } kType[] = {
        {0, 0, 0, 0, 0}, {0x50, 0x04, 0, 0, 0x20}, {0x35, 0x04, 0x24, 0, 0}, {0x40, 0x04, 0x24, 0, 0},
        {0x30, 0x04, 0, 0x34, 0}, {0x10, 0x08, 0x12, 0x10, 0}, {0x10, 0x0c, 0x12, 0x10, 0}};
    if (type < 1 || type > 6) return false;
    const auto& k = kType[type];
    t.filter.reset();
    t.filter.setFilterModel(static_cast<FilterModel>(k.model));
    ModelConfig c;
    c.pt = static_cast<Passband>(k.pass); c.st = static_cast<Slope>(k.slope);
    c.dt = static_cast<DriveMode>(k.drive); c.mt = static_cast<FilterSubModel>(k.sub);
    t.filter.setModelConfiguration(c);
    t.filter.setSampleRateAndBlockSize(kRate, N);
    t.filter.setMono();
    return t.filter.prepareInstance();
  }

  void strike(int ti, int si, bool with_locks) {
    Track& t = track[ti];
    const Step* s = si >= 0 ? &t.step[si] : nullptr;
    const uint32_t mask = s && with_locks ? s->locked.load(relaxed) : 0;
    auto get = [&](int p) { return mask >> p & 1 ? s->lock[p].load(relaxed) : t.param[p].load(relaxed); };
    VoiceSettings v;
    for (int i = 0; i < SLED_CONTROLS; ++i) v.control[i] = std::clamp(get(i), 0.0f, 1.0f);
    v.engine = static_cast<int>(get(SLED_ENGINE));
    if (!Voice::known(v.engine)) return;
    v.gate_seconds = static_cast<float>(std::max(0.0f, get(SLED_GATE)) * 15.0 / bpm.load(relaxed));
    v.attack = get(SLED_ATTACK); v.fade = get(SLED_FADE);
    v.velocity = s ? s->velocity.load(relaxed) : 1.0f;
    const int count = s ? std::min<int>(SLED_NOTES, s->notes_used.load(relaxed)) : 0;
    const float base = get(SLED_NOTE);
    t.residue += t.last;     // whatever was sounding glides to zero instead of clicking
    t.voices = std::max(1, count);
    v.velocity *= count > 1 ? 1.0f / std::sqrt(static_cast<float>(count)) : 1.0f;
    for (int i = 0; i < t.voices; ++i) {
      v.note = count ? s->note[i].load(relaxed) + (mask >> SLED_NOTE & 1 ? base - t.param[SLED_NOTE].load(relaxed) : 0) : base;
      t.voice[i].strike(v);
    }
    const float pan = std::clamp(get(SLED_PAN), -1.0f, 1.0f), a = (pan + 1) * 0.78539816f;
    t.level = std::clamp(get(SLED_LEVEL), 0.0f, 1.0f);
    t.level *= t.level * std::clamp(get(SLED_TRIM), 0.0f, 100.0f);
    t.pan_l = std::cos(a); t.pan_r = std::sin(a);
    const int type = static_cast<int>(get(SLED_FILTER));
    if (type != t.filter_type) t.filter_type = set_filter(t, type) ? type : 0;
    t.cutoff = -48.0f + 118.0f * std::clamp(get(SLED_CUTOFF), 0.0f, 1.0f);
    t.reso = std::clamp(get(SLED_RESONANCE), 0.0f, 1.0f) * 0.96f;
    t.left = 0; t.quiet = 0; t.choked = false;
    if (!silenced(t)) t.gain = 1;
    t.hits.fetch_add(1, relaxed);
    if (const int g = t.choke.load(relaxed))
      for (int o = 0; o < SLED_TRACKS; ++o)
        if (o != ti && track[o].choke.load(relaxed) == g) track[o].choked = true;
  }

  bool any_solo() const {
    bool any = false;
    for (auto& t : track) any |= t.solo.load(relaxed) != 0;
    return any;
  }
  bool silenced(const Track& t) const { return t.mute.load(relaxed) || (!t.solo.load(relaxed) && any_solo()); }

  void fill(Track& t) {
    float mix[N] = {}, one[N];
    for (int i = 0; i < t.voices; ++i) {
      t.voice[i].render(one);
      for (int k = 0; k < N; ++k) mix[k] += one[k];
    }
    if (t.filter_type) {
      t.filter.makeCoefficients(0, t.cutoff, t.reso);
      t.filter.prepareBlock();
      for (int k = 0; k < N; ++k) mix[k] = t.filter.processMonoSample(mix[k]);
      t.filter.concludeBlock();
    }
    float peak = 0;
    for (int k = 0; k < N; ++k) {
      if (!std::isfinite(mix[k])) mix[k] = 0;
      t.buf[k] = mix[k] * t.level;
      peak = std::max(peak, std::fabs(t.buf[k]));
    }
    t.quiet = peak < 2e-5f ? t.quiet + 1 : 0;
    if (peak > t.meter.load(relaxed)) t.meter.store(peak, relaxed);
    t.left = N;
  }

  void run(float* l, float* r, uint32_t n) {
    std::fill(l, l + n, 0.0f);
    std::fill(r, r + n, 0.0f);
    // Tracks refill in a fixed order in time, so the phone's buffer size never changes the sound.
    for (uint32_t done = 0; done < n;) {
      uint32_t m = n - done;
      for (auto& t : track) {
        if (asleep(t)) { t.last = t.residue = 0; continue; }
        if (!t.left) fill(t);
        m = std::min<uint32_t>(m, t.left);
      }
      for (auto& t : track) {
        if (!t.left) continue;
        const float goal = t.choked || silenced(t) ? 0.0f : 1.0f;
        for (uint32_t i = done; i < done + m; ++i) {
          t.gain += (goal - t.gain) * 0.006f;
          t.residue *= 0.985f;
          const float x = t.buf[N - t.left--] + t.residue;
          t.last = x;
          l[i] += x * t.gain * t.pan_l;
          r[i] += x * t.gain * t.pan_r;
        }
      }
      done += m;
    }
  }
  // After half a second of silence a track stops using the processor.
  static bool asleep(const Track& t) { return !t.left && t.quiet > 1000; }
};

SledCore* sled_create(void) {
  SledCore* s = new SledCore();
  Voice::restart_noise();
  for (auto& t : s->track) {
    for (int i = 0; i < SLED_CONTROLS; ++i) t.param[i] = 0.5f;
    t.param[SLED_ENGINE] = 21; t.param[SLED_NOTE] = 36; t.param[SLED_LEVEL] = 0.75f;
    t.param[SLED_ATTACK] = 0.001f; t.param[SLED_CUTOFF] = 1; t.param[SLED_TRIM] = 1;
  }
  return s;
}
void sled_destroy(SledCore* s) { delete s; }
void sled_set_playing(SledCore* s, int p) { s->playing = p != 0; }
void sled_set_tempo(SledCore* s, float b) { s->bpm = std::clamp(b, 30.0f, 300.0f); }
void sled_set_swing(SledCore* s, float a) { s->swing = std::clamp(a, 0.0f, 0.5f); }
void sled_set_length(SledCore* s, int n) { s->length = std::clamp(n, 1, (int)SLED_STEPS); }
void sled_set_param(SledCore* s, int t, int p, float v) { if (ok(t) && p >= 0 && p < SLED_PARAMS && std::isfinite(v)) s->track[t].param[p] = v; }
void sled_set_mute(SledCore* s, int t, int on) { if (ok(t)) s->track[t].mute = on; }
void sled_set_solo(SledCore* s, int t, int on) { if (ok(t)) s->track[t].solo = on; }
void sled_set_choke(SledCore* s, int t, int g) { if (ok(t)) s->track[t].choke = g; }
void sled_set_step(SledCore* s, int t, int i, int on, float v) {
  if (!ok(t, i)) return;
  s->track[t].step[i].velocity = std::clamp(v, 0.0f, 1.0f);
  s->track[t].step[i].on = on != 0;
}
void sled_set_step_notes(SledCore* s, int t, int i, const float* n, int c) {
  if (!ok(t, i)) return;
  c = std::clamp(c, 0, (int)SLED_NOTES);
  for (int k = 0; k < c; ++k) s->track[t].step[i].note[k] = n[k];
  s->track[t].step[i].notes_used = static_cast<uint8_t>(c);
}
void sled_lock(SledCore* s, int t, int i, int p, float v) {
  if (!ok(t, i) || p < 0 || p >= SLED_PARAMS || !std::isfinite(v)) return;
  s->track[t].step[i].lock[p] = v;
  s->track[t].step[i].locked.fetch_or(1u << p);
}
void sled_unlock(SledCore* s, int t, int i, int p) {
  if (!ok(t, i) || p >= SLED_PARAMS) return;
  s->track[t].step[i].locked.fetch_and(p < 0 ? 0u : ~(1u << p));
}
void sled_play_now(SledCore* s, int t, int i) { if (ok(t) && i < SLED_STEPS) s->track[t].now = std::max(-1, i); }
int sled_step(const SledCore* s) { return s->at; }
uint64_t sled_hits(const SledCore* s, int t) { return ok(t) ? s->track[t].hits.load() : 0; }
float sled_meter(SledCore* s, int t) { return ok(t) ? s->track[t].meter.exchange(0) : 0; }

void sled_render(SledCore* s, float* l, float* r, uint32_t frames) {
  const bool playing = s->playing.load();
  if (playing && !s->was_playing) { s->next = 0; s->wait = 0; }
  if (!playing) s->at = -1;
  s->was_playing = playing;
  for (int t = 0; t < SLED_TRACKS; ++t) {
    const int i = s->track[t].now.exchange(-2);
    if (i > -2) s->strike(t, i, true);
  }
  uint32_t done = 0;
  while (done < frames) {
    uint32_t n = frames - done;
    if (playing) {
      if (s->wait < 1.0) {  // this step starts on this exact frame
        if (s->next >= s->length.load(relaxed)) s->next = 0;
        const int i = s->next++;
        s->at = i;
        for (int t = 0; t < SLED_TRACKS; ++t)
          if (s->track[t].step[i].on.load()) s->strike(t, i, true);
        const double sw = s->swing.load(relaxed);
        s->wait += (15.0 * kRate / s->bpm.load(relaxed)) * (i & 1 ? 1.0 - sw : 1.0 + sw);
      }
      if (s->wait < n) n = static_cast<uint32_t>(s->wait);
      s->wait -= n;
    }
    s->run(l + done, r + done, n);
    done += n;
  }
  for (uint32_t i = 0; i < frames; ++i) {  // clean up to -3 dB, then rounds off instead of clipping
    for (float* x : {l + i, r + i}) {
      const float a = std::fabs(*x), k = 0.7f;
      if (a > k) *x = std::copysign(k + (1 - k) * std::tanh((a - k) / (1 - k)), *x);
    }
  }
}
