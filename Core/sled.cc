// SPDX-License-Identifier: GPL-3.0-or-later
#include "sled.h"

#include <atomic>
#include <cmath>

#include "plaits/dsp/drums/analog_bass_drum.h"

namespace {
constexpr uint32_t kRate = 48000;
constexpr uint32_t kBlock = 24;
}

struct SledCore {
  plaits::AnalogBassDrum kick;
  std::atomic<bool> playing{false};
  std::atomic<float> bpm{120.0f};
  std::atomic<uint64_t> frames{0}, hits{0};
  std::atomic<float> peak{0.0f};
  bool was_playing = false;
  double to_next = 0.0;  // frames until the next kick
};

SledCore* sled_create(void) {
  SledCore* s = new SledCore();
  s->kick.Init();
  return s;
}
void sled_destroy(SledCore* s) { delete s; }
void sled_set_playing(SledCore* s, int p) { s->playing = p != 0; }
void sled_set_tempo(SledCore* s, float bpm) {
  s->bpm = std::fmin(300.0f, std::fmax(30.0f, bpm));
}
uint64_t sled_frames(const SledCore* s) { return s->frames; }
uint64_t sled_hits(const SledCore* s) { return s->hits; }
float sled_peak(const SledCore* s) { return s->peak; }

void sled_render(SledCore* s, float* out, uint32_t frames) {
  const bool playing = s->playing;
  if (playing && !s->was_playing) s->to_next = 0.0;
  s->was_playing = playing;
  const double beat = 60.0 * kRate / s->bpm;
  float peak = s->peak;
  for (uint32_t done = 0; done < frames;) {
    uint32_t n = frames - done < kBlock ? frames - done : kBlock;
    bool hit = false;
    if (playing) {
      if (s->to_next < 1.0) {  // the hit lands on this exact frame
        hit = true;
        s->to_next += beat;
        ++s->hits;
      }
      if (s->to_next < n) n = static_cast<uint32_t>(s->to_next);
      s->to_next -= n;
    }
    s->kick.Render(false, hit, 0.8f, 50.0f / kRate, 0.45f, 0.45f, 0.5f, 0.25f,
                   out + done, n);
    for (uint32_t i = done; i < done + n; ++i) peak = std::fmax(peak, std::fabs(out[i]));
    done += n;
  }
  s->peak = peak;
  s->frames += frames;
}
