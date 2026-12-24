// One sound-making slot. It holds every engine at once, so a single step can switch engine
// without any memory being allocated while audio runs.
// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <memory>

// Engine ids: family * 100 + model
//   0xx Plaits model 0-23   1xx Braids model   2xx Rings resonator 0-5
//   300 Elements            4xx Peaks: 0 bass drum, 1 snare, 2 FM drum, 3 FM snare, 4 hi-hat
//   500 Clap (Sled's own)
struct VoiceSettings {
  float control[14];
  int engine;
  float note, gate_seconds, attack, fade, velocity;
};

class Voice {
 public:
  static constexpr int kBlock = 24;  // frames at 48 kHz
  Voice();
  ~Voice();
  void strike(const VoiceSettings&);
  void render(float* out);           // adds nothing, writes kBlock frames
  static bool known(int engine);
  static void restart_noise();       // same project, same sound
 private:
  struct Impl;
  std::unique_ptr<Impl> p_;
};
