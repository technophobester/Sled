// Sled sound core: plain C interface used by the app and the tests.
// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
typedef struct SledCore SledCore;
SledCore* sled_create(void);
void sled_destroy(SledCore*);
void sled_set_playing(SledCore*, int playing);   // safe from any thread
void sled_set_tempo(SledCore*, float bpm);       // safe from any thread
void sled_render(SledCore*, float* out, uint32_t frames);  // audio thread, 48 kHz mono
uint64_t sled_frames(const SledCore*);           // total frames rendered
uint64_t sled_hits(const SledCore*);             // total kicks triggered
float sled_peak(const SledCore*);                // loudest sample so far
#ifdef __cplusplus
}
#endif
