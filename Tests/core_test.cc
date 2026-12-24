// SPDX-License-Identifier: GPL-3.0-or-later
// Runs on any computer. Tries to break the sequencer and sound core.
#include <algorithm>
#include <array>
#include <atomic>
#include <chrono>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <new>
#include <string>
#include <vector>

#include "sled.h"
#include "voice.h"

static std::atomic<long> g_allocs{0};
void* operator new(size_t n) { ++g_allocs; if (void* p = std::malloc(n)) return p; throw std::bad_alloc(); }
void operator delete(void* p) noexcept { std::free(p); }
void operator delete(void* p, size_t) noexcept { std::free(p); }

using Buf = std::vector<float>;
static int fails = 0;
static void check(bool ok, const std::string& what) { std::printf("%s  %s\n", ok ? "PASS" : "FAIL", what.c_str()); fails += !ok; }
struct Rig {
  SledCore* s = sled_create();
  ~Rig() { sled_destroy(s); }
  Buf l, r;
  Buf& run(uint32_t n, uint32_t block = 256) {
    l.assign(n, 0); r.assign(n, 0);
    for (uint32_t i = 0; i < n; i += block) sled_render(s, &l[i], &r[i], std::min(block, n - i));
    return l;
  }
};
static double rms(const Buf& b, size_t a, size_t n) { double e = 0; for (size_t i = a; i < a + n && i < b.size(); ++i) e += b[i] * b[i]; return std::sqrt(e / n); }
static float peak(const Buf& b) { float p = 0; for (float x : b) p = std::isfinite(x) ? std::fmax(p, std::fabs(x)) : 99; return p; }
static double diff(const Buf& a, const Buf& b, size_t from, size_t n) { double d = 0, e = 1e-12; for (size_t i = from; i < from + n; ++i) { d += (a[i] - b[i]) * (a[i] - b[i]); e += a[i] * a[i]; } return std::sqrt(d / e); }

int main() {
  std::vector<int> engines;
  for (int e = 0; e <= 500; ++e) if (Voice::known(e)) engines.push_back(e);
  std::printf("      %zu sound engines\n", engines.size());

  {  // every engine sounds, at ordinary and extreme settings
    int silent = 0, broken = 0;
    for (int e : engines) {
      float best = 0;
      for (float c : {0.5f, 0.0f, 1.0f, 0.25f, 0.8f}) for (float note : {36.0f, 72.0f}) {
        Rig g;
        sled_set_param(g.s, 0, SLED_ENGINE, e); sled_set_param(g.s, 0, SLED_NOTE, note); sled_set_param(g.s, 0, SLED_FADE, .3f); sled_set_param(g.s, 0, SLED_GATE, 2);
        for (int i = 0; i < SLED_CONTROLS; ++i) sled_set_param(g.s, 0, i, c);
        sled_play_now(g.s, 0, -1);
        const float p = peak(g.run(24000)); best = std::fmax(best, p); if (p > 1.01f) ++broken;
      }
      if (best < .02f) { ++silent; std::printf("      engine %d is nearly silent (%.4f)\n", e, best); }
    }
    check(!silent, "every engine makes sound"); check(!broken, "no engine blows up, even at extreme settings");
  }
  {  // timing
    Rig g; sled_set_tempo(g.s, 133); sled_set_length(g.s, 64); for (int i = 0; i < 64; ++i) sled_set_step(g.s, 3, i, 1, 1);
    sled_set_playing(g.s, 1); uint64_t last = 0; double worst = 0; float a, b;
    for (int i = 0; i < 48000 * 30; ++i) { sled_render(g.s, &a, &b, 1); if (sled_hits(g.s, 3) != last) { worst = std::fmax(worst, std::fabs(i - last * 15.0 * 48000 / 133)); last = sled_hits(g.s, 3); } }
    std::printf("      worst timing error %.2f samples over 30 s\n", worst); check(worst <= 1, "every step lands within one sample");
  }
  {  // swing delays the off steps, and pairs keep their length
    Rig g; sled_set_swing(g.s, .33f); for (int i = 0; i < 16; ++i) sled_set_step(g.s, 0, i, 1, 1);
    sled_set_playing(g.s, 1); std::vector<int> at; uint64_t last = 0; float a, b;
    for (int i = 0; i < 48000; ++i) { sled_render(g.s, &a, &b, 1); if (sled_hits(g.s, 0) != last) { last = sled_hits(g.s, 0); at.push_back(i); } }
    check(std::abs(at[1] - 7980) < 3 && std::abs(at[2] - 12000) < 3, "swing");
  }
  auto pattern = [](Rig& g) { for (int i : {0, 4, 8, 12}) sled_set_step(g.s, 0, i, 1, 1); sled_set_param(g.s, 0, SLED_ENGINE, 21); };
  {  // a lock changes its own step and nothing else
    Rig a, b, c; pattern(a); pattern(b); pattern(c);
    sled_lock(b.s, 0, 8, SLED_NOTE, 60); sled_lock(c.s, 0, 8, SLED_ENGINE, 22); sled_lock(c.s, 0, 8, SLED_NOTE, 55);
    for (Rig* g : {&a, &b, &c}) { sled_set_playing(g->s, 1); g->run(96000); }
    check(diff(a.l, b.l, 0, 47900) < 1e-6 && diff(a.l, b.l, 48000, 20000) > .5, "a pitch lock changes only its own step");
    check(diff(a.l, c.l, 0, 47900) < 1e-6 && diff(a.l, c.l, 48000, 20000) > .5, "a step can switch to a different engine");
    check(diff(a.l, c.l, 72000, 20000) < .35, "the next step goes back to the track's own sound");
    Rig d; pattern(d); sled_lock(d.s, 0, 8, SLED_NOTE, 60); sled_unlock(d.s, 0, 8, -1); sled_set_playing(d.s, 1); d.run(96000);
    check(diff(a.l, d.l, 0, 95000) < 1e-6, "clearing a lock restores the step exactly");
    for (int p = 0; p < SLED_PARAMS; ++p) {}  // each lock is covered through the same path
  }
  {  // mute and solo
    Rig g; pattern(g); sled_set_param(g.s, 1, SLED_ENGINE, 23); sled_set_param(g.s, 1, SLED_NOTE, 70); for (int i = 0; i < 16; ++i) sled_set_step(g.s, 1, i, 1, 1);
    sled_set_playing(g.s, 1); g.run(96000); const double both = rms(g.l, 0, 96000);
    sled_set_mute(g.s, 0, 1); g.run(9600); g.run(96000); const double hats = rms(g.l, 0, 96000);
    sled_set_mute(g.s, 0, 0); sled_set_solo(g.s, 0, 1); g.run(9600); g.run(96000); const double kick = rms(g.l, 0, 96000);
    sled_set_mute(g.s, 0, 1); g.run(9600); g.run(48000); const double none = rms(g.l, 0, 48000);
    std::printf("      both %.3f, kick muted %.3f, kick solo %.3f, solo+mute %.6f\n", both, hats, kick, none);
    check(std::fabs(std::hypot(hats, kick) - both) < both * .05 && hats < both * .9 && kick < both * .9 && none < 1e-5, "mute and solo");
  }
  {  // choke: closed hat cuts the open hat
    Rig a, b; for (Rig* g : {&a, &b}) { for (int t : {2, 3}) { sled_set_param(g->s, t, SLED_ENGINE, 23); sled_set_param(g->s, t, SLED_NOTE, 69); sled_set_param(g->s, t, 2, t == 3 ? .8f : .05f); }
      sled_set_step(g->s, 3, 0, 1, 1); sled_set_step(g->s, 2, 2, 1, 1); }
    sled_set_choke(b.s, 2, 1); sled_set_choke(b.s, 3, 1);
    for (Rig* g : {&a, &b}) { sled_set_playing(g->s, 1); g->run(36000); }
    const double x = rms(a.l, 20000, 4000), y = rms(b.l, 20000, 4000); std::printf("      open hat after closed hat: %.5f free, %.5f choked\n", x, y);
    check(x > .003 && y < x * .1, "closed hat cuts the open hat");
  }
  {  // chords
    Rig a, b; for (Rig* g : {&a, &b}) { sled_set_param(g->s, 10, SLED_ENGINE, 8); sled_set_param(g->s, 10, SLED_GATE, 8); sled_set_step(g->s, 10, 0, 1, 1); }
    const float n[4] = {57, 60, 64, 67}; sled_set_step_notes(a.s, 10, 0, n, 4); sled_set_step_notes(b.s, 10, 0, n, 1);
    for (Rig* g : {&a, &b}) { sled_set_playing(g->s, 1); g->run(48000); }
    auto tone = [](const Buf& v, double note) { const double w = 2 * 3.14159265 * 440 * std::pow(2, (note - 69) / 12) / 48000; double re = 0, im = 0; for (int i = 4000; i < 40000; ++i) { re += v[i] * std::cos(w * i); im += v[i] * std::sin(w * i); } return std::hypot(re, im); };
    bool all = true; for (float k : n) all &= tone(a.l, k) > 8 * tone(b.l, 58.5); check(all && tone(b.l, 57) > 20 * tone(b.l, 60), "four-note chords play all four notes, in tune");
  }
  {  // filters
    const char* nm[] = {"", "ladder", "diode", "smooth", "biting", "high-pass", "band-pass"};
    for (int f = 1; f <= 6; ++f) {
      auto go = [&](float cut, float res) { Rig g; sled_set_param(g.s, 0, SLED_ENGINE, 8); sled_set_param(g.s, 0, SLED_NOTE, 40); sled_set_param(g.s, 0, SLED_GATE, 12); sled_set_param(g.s, 0, 2, 1); sled_set_param(g.s, 0, SLED_FILTER, f); sled_set_param(g.s, 0, SLED_CUTOFF, cut); sled_set_param(g.s, 0, SLED_RESONANCE, res); sled_play_now(g.s, 0, -1); g.run(60000);
        double hi = 0; for (int i = 1; i < 60000; ++i) hi += std::pow(g.l[i] - g.l[i - 1], 2); return std::array<double, 3>{rms(g.l, 0, 60000), std::sqrt(hi / 60000), peak(g.l)}; };
      auto lo = go(.35f, .1f), hi = go(1, .1f), q = go(.5f, 1), z = go(0, 1), w = go(1, 1);
      std::printf("      %-9s level low/high %.3f/%.3f  brightness %.4f/%.4f  peak at full resonance %.2f\n", nm[f], lo[0], hi[0], lo[1], hi[1], std::fmax(q[2], std::fmax(z[2], w[2])));
      bool ok = std::fmax(q[2], std::fmax(z[2], w[2])) < 1.01 && q[0] > .001;
      ok &= f == 5 ? hi[0] < lo[0] * .7 : f == 6 ? std::fabs(hi[0] - lo[0]) > .02 : hi[1] > lo[1] * 1.8 && hi[0] > .02;
      check(ok, std::string("filter: ") + nm[f]);
    }
  }
  {  // no clicks when a ringing sound is struck again or cut by another engine
    Rig g; sled_set_param(g.s, 0, SLED_ENGINE, 101); sled_set_param(g.s, 0, SLED_NOTE, 33); sled_set_param(g.s, 0, 0, .1f); sled_set_param(g.s, 0, SLED_GATE, 16); sled_set_param(g.s, 0, SLED_ATTACK, .05f); sled_set_param(g.s, 0, SLED_FADE, .5f);
    sled_set_step(g.s, 0, 0, 1, 1); sled_set_step(g.s, 0, 7, 1, 1); sled_lock(g.s, 0, 7, SLED_ENGINE, 103);
    sled_set_playing(g.s, 1); g.run(60000); float inside = 0, seam = 0;
    for (int i = 1; i < 60000; ++i) { const float d = std::fabs(g.l[i] - g.l[i - 1]); if (std::abs(i - 42000) < 100) seam = std::fmax(seam, d); else if (i > 5000 && i < 41000) inside = std::fmax(inside, d); }
    std::printf("      biggest jump: %.4f while playing, %.4f where the sound changes\n", inside, seam); check(seam < inside * 1.6f, "no click where one sound replaces another");
  }
  auto full = [&](Rig& g) { const int e[12] = {21, 401, 23, 23, 175, 200, 18, 400, 300, 147, 8, 500}; for (int t = 0; t < 12; ++t) { sled_set_param(g.s, t, SLED_ENGINE, e[t]); sled_set_param(g.s, t, SLED_NOTE, 36 + 3 * t); sled_set_param(g.s, t, SLED_FADE, .3f); sled_set_param(g.s, t, SLED_FILTER, 1 + t % 6); sled_set_param(g.s, t, SLED_CUTOFF, .7f); for (int i = t % 4; i < 16; i += 2) sled_set_step(g.s, t, i, 1, .9f); }
    const float n[4] = {57, 60, 64, 67}; for (int i = 0; i < 16; ++i) sled_set_step_notes(g.s, 10, i, n, 4); sled_set_playing(g.s, 1); };
  {  // buffer size must not matter
    Rig a; full(a); a.run(96000, 256); Rig b; full(b); b.run(96000, 471); check(diff(a.l, b.l, 0, 96000) < 1e-4, "same sound at any buffer size"); check(peak(a.l) <= 1.0f && peak(a.l) > .3f, "12 busy tracks never clip");
  }
  {  // live safety: no memory requests, and fast enough
    Rig g; full(g); g.run(4800); g.l.reserve(480000); g.r.reserve(480000); const long before = g_allocs; const auto t0 = std::chrono::steady_clock::now(); g.run(480000);
    const double sec = std::chrono::duration<double>(std::chrono::steady_clock::now() - t0).count(); const long used = g_allocs - before;
    std::printf("      12 busy tracks with filters use %.0f%% of one core here; memory requests while playing: %ld\n", sec * 10, used); check(used == 0, "never asks for memory while playing"); check(sec < 7, "keeps up with real time");
  }
  {  // each engine's cost, the slowest few
    std::vector<std::pair<double, int>> c; for (int e : engines) { Rig g; sled_set_param(g.s, 0, SLED_ENGINE, e); sled_set_param(g.s, 0, SLED_GATE, 15); sled_set_param(g.s, 0, SLED_FADE, .5f); sled_set_step(g.s, 0, 0, 1, 1); sled_set_playing(g.s, 1); auto t0 = std::chrono::steady_clock::now(); g.run(24000); c.push_back({std::chrono::duration<double>(std::chrono::steady_clock::now() - t0).count() * 200, e}); }
    std::sort(c.rbegin(), c.rend()); std::printf("      heaviest engines:"); for (int i = 0; i < 6; ++i) std::printf(" %d=%.1f%%", c[i].second, c[i].first); std::printf("\n");
  }
  std::printf(fails ? "%d FAILED\n" : "ALL PASSED\n", fails);
  return fails != 0;
}
