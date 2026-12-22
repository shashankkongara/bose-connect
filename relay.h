#pragma once
#include <stdint.h>
// Carries sound from the callback that catches it to the callback that plays it, a fixed short time later.
// One writer thread and one reader thread. Neither waits, locks or allocates. Times are host-clock seconds.
typedef struct Relay Relay;
typedef struct { uint64_t caught, played; uint32_t gaps; float delayMs, speedPpm, waitMs, offMs; } RelayStats;
// callbacks so far, breaks in the sound, delay held here, speed correction; and at the last break: time since anything was caught, distance from the wanted delay
Relay *_Nonnull relay_create(double catchRate, double playRate);
void relay_destroy(Relay *_Nonnull);
void relay_write(Relay *_Nonnull, const float *_Nonnull in, int channels, int frames, double time);  // time of the first sample
int relay_read(Relay *_Nonnull, float *_Nonnull out, int channels, int frames, double now);          // fills out; returns 0 if all silence
RelayStats relay_stats(Relay *_Nonnull);
double relay_seconds(uint64_t hostTime);
