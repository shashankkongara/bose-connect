#pragma once
#include <stdint.h>
// Tone engine. Setters may be called from any thread; dsp_process runs on the audio thread and never allocates.
typedef struct DSP DSP;
enum { P_BOOST, P_BASS, P_MIDS, P_VOCALS, P_TREBLE, P_NIGHT, P_COUNT };
DSP *_Nonnull dsp_create(double rate);
void dsp_destroy(DSP *_Nonnull);
void dsp_set(DSP *_Nonnull, int param, float value);       // dB, or 0/1 for P_NIGHT
float dsp_peak(DSP *_Nonnull, int output);                 // peak since last call; 0 = input, 1 = output
void dsp_recent(DSP *_Nonnull, float *_Nonnull out, int n, int delay);  // n output samples ending delay samples ago, mono, for drawing
void dsp_curve(double rate, const float *_Nonnull values, const double *_Nonnull freqs, float *_Nonnull db, int n); // true EQ response
void dsp_process(DSP *_Nonnull, float *_Nonnull l, float *_Nonnull r, int stride, int frames); // in place
