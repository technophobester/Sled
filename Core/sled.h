// Sled sound core: plain C interface used by the app and the tests.
// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif

enum { SLED_TRACKS = 12, SLED_STEPS = 64, SLED_CONTROLS = 14, SLED_NOTES = 4 };

// Everything a track has, and everything a single step can change ("lock").
enum SledParam {
  // 0-13: the chosen engine's own controls, in the engine's own order, 0..1
  SLED_ENGINE = 14,   // which sound engine: family * 100 + model (see voice.h)
  SLED_NOTE,          // MIDI note, may be fractional
  SLED_LEVEL,         // 0..1
  SLED_PAN,           // -1..1
  SLED_GATE,          // note length in steps; 0 = just struck
  SLED_ATTACK,        // seconds, only for engines that have no envelope of their own
  SLED_FADE,          // seconds, same
  SLED_FILTER,        // 0 off, 1 ladder, 2 diode, 3 smooth, 4 biting, 5 high-pass, 6 band-pass
  SLED_CUTOFF,        // 0..1
  SLED_RESONANCE,     // 0..1
  SLED_TRIM,          // loudness correction that comes with a sound, 1 = none
  SLED_PARAMS
};

typedef struct SledCore SledCore;
SledCore* sled_create(void);
void sled_destroy(SledCore*);

// All setters are safe to call from the main thread while audio is running.
void sled_set_playing(SledCore*, int playing);
void sled_set_tempo(SledCore*, float bpm);
void sled_set_swing(SledCore*, float amount);              // 0..0.5 of a step
void sled_set_length(SledCore*, int steps);                // 1..64
void sled_set_param(SledCore*, int track, int param, float value);
void sled_set_mute(SledCore*, int track, int on);
void sled_set_solo(SledCore*, int track, int on);
void sled_set_choke(SledCore*, int track, int group);      // tracks in one group cut each other off; 0 = none
void sled_set_step(SledCore*, int track, int step, int on, float velocity);
void sled_set_step_notes(SledCore*, int track, int step, const float* notes, int count);  // 0 = track note
void sled_lock(SledCore*, int track, int step, int param, float value);
void sled_unlock(SledCore*, int track, int step, int param);  // param < 0 clears all
void sled_play_now(SledCore*, int track, int step);        // hear a track; step < 0 = without locks

void sled_render(SledCore*, float* left, float* right, uint32_t frames);  // audio thread, 48 kHz

int sled_step(const SledCore*);                            // step now playing, -1 when stopped
uint64_t sled_hits(const SledCore*, int track);
float sled_meter(SledCore*, int track);                    // recent peak; reading resets it

// Blends the grooves around a point on a map. `count` grooves at x[i], y[i], each with 256 levels and
// velocities (8 lanes of 32 steps). Exactly on a groove gives that groove. Writes 256 velocities, 0 = no hit.
void sled_blend(const float* x, const float* y, const float* levels, const float* velocities, int count,
                float at_x, float at_y, float busy, float* out);
#ifdef __cplusplus
}
#endif
