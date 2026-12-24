// SPDX-License-Identifier: GPL-3.0-or-later
// Runs anywhere: checks timing, level and that buffer size never changes the sound.
#include <cmath>
#include <cstdio>
#include <vector>
#include "sled.h"

static std::vector<float> run(uint32_t block, float bpm, uint32_t total) {
  SledCore* s = sled_create();
  sled_set_tempo(s, bpm);
  sled_set_playing(s, 1);
  std::vector<float> v(total);
  for (uint32_t i = 0; i < total; i += block)
    sled_render(s, &v[i], i + block > total ? total - i : block);
  sled_destroy(s);
  return v;
}
static int fails = 0;
static void check(bool ok, const char* what) {
  std::printf("%s  %s\n", ok ? "PASS" : "FAIL", what);
  fails += !ok;
}
int main() {
  const uint32_t rate = 48000, total = rate * 60;
  SledCore* s = sled_create();
  sled_set_tempo(s, 133);
  sled_set_playing(s, 1);
  std::vector<float> b(1);
  uint64_t last = 0; double worst = 0;
  for (uint32_t i = 0; i < total; ++i) {
    sled_render(s, b.data(), 1);
    if (sled_hits(s) != last) {
      worst = std::fmax(worst, std::fabs(i - last * 60.0 * rate / 133));
      last = sled_hits(s);
    }
  }
  std::printf("      %llu kicks in a minute, worst timing error %.2f samples\n", (unsigned long long)last, worst);
  check(last == 133, "133 bpm gives 133 kicks a minute");
  check(worst <= 1.0, "every kick within one sample of the grid");
  sled_destroy(s);
  auto x = run(256, 120, rate * 4), y = run(471, 120, rate * 4);
  float peak = 0; bool finite = true;
  for (float f : x) { peak = std::fmax(peak, std::fabs(f)); finite &= std::isfinite(f); }
  std::printf("      peak %.3f\n", peak);
  check(finite && peak > 0.2f && peak < 1.0f, "audible and not clipping");
  auto env = [&](std::vector<float>& v, size_t at) { double e = 0; for (int i = 0; i < 4800; ++i) e += v[at + i] * v[at + i]; return e; };
  check(env(x, 48000) > 20 * env(x, 48000 - 4800), "separate hits, not a drone");
  double d = 0, e = 0;
  for (size_t i = 0; i < x.size(); ++i) { d += (x[i] - y[i]) * (x[i] - y[i]); e += x[i] * x[i]; }
  check(d < 1e-3 * e, "same sound at any buffer size");
  return fails != 0;
}
