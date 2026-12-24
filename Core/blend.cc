// SPDX-License-Identifier: GPL-3.0-or-later
#include <algorithm>
#include <cmath>
#include <numeric>

#include "sled.h"

void sled_blend(const float* x, const float* y, const float* levels, const float* velocities, int count,
                float at_x, float at_y, float busy, float* out) {
  constexpr int kCells = 256, kMost = 64;
  std::fill(out, out + kCells, 0.0f);
  count = std::min(count, kMost);
  double weight[kMost], sum = 0;
  int exact = -1;
  for (int i = 0; i < count; ++i) {
    const double d = std::hypot(at_x - x[i], at_y - y[i]);
    if (d < 0.002 && exact < 0) exact = i;
    weight[i] = std::max(1e-9, 1.0 / (d + 0.004) - 2.5);  // near grooves lead, far ones fall silent
    sum += weight[i];
  }
  double level[kCells] = {}, loud[kCells] = {}, hits = 0;
  for (int i = 0; i < count; ++i) {
    const double w = exact < 0 ? weight[i] / sum : i == exact;
    int own = 0;
    for (int c = 0; c < kCells; ++c) {
      const double l = levels[i * kCells + c];
      level[c] += w * l;
      loud[c] += w * l * velocities[i * kCells + c];
      own += l >= 101 - busy;
    }
    hits += w * own;
  }
  int order[kCells];
  std::iota(order, order + kCells, 0);
  std::sort(order, order + kCells, [&](int a, int b) { return level[a] != level[b] ? level[a] > level[b] : a < b; });
  const int keep = static_cast<int>(std::floor(hits + 0.5));
  for (int k = 0; k < keep && k < kCells && level[order[k]] > 0; ++k) {
    const int c = order[k];
    out[c] = static_cast<float>(std::clamp(loud[c] / level[c] / 127.0, 0.2, 1.0));
  }
}
