// Runs the relay against made-up clocks, so hours pass in seconds. A steady tone goes in; any click, gap or drift shows.
#include "relay.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
static int bad;
static void ok(const char *n, double v, double lo, double hi) { int g = v>=lo && v<=hi; bad += !g; printf("%s %-52s %9.3f  [%g, %g]\n", g?"ok  ":"FAIL", n, v, lo, hi); }
typedef struct { double in, out, ppm, late, secs, stallAt, stallFor; int nin, nout, ch; double behindAt; } Case;
typedef struct { double jump, quiet, minDelay, maxDelay, err; int gaps; } Res;
static double rnd(void) { return rand()/(double)RAND_MAX; }
// Late: how long after its due time a callback may run, seconds.
static Res go(Case c) {
    Relay *r = relay_create(c.in, c.out); Res z = {0, 0, 1e9, 0, 0, 0};
    double real = c.in*(1 + c.ppm*1e-6), f = 440, tIn = 1000, tOut = 1000.0037, prev = 0, prev2 = 0, silent = 0;
    unsigned long long w = 0; float a[4096], b[4096]; int seen = 0;
    double runIn = tIn + c.nin/real, runOut = tOut;
    while (runOut < 1000 + c.secs) {
        if (runIn <= runOut) {
            for (int i = 0; i < c.nin; i++) a[2*i] = a[2*i+1] = 0.5f*(float)sin(2*M_PI*fmod(f/c.in*(double)(w + i), 1));
            relay_write(r, a, 2, c.nin, tIn); w += c.nin; tIn += c.nin/real;
            runIn = tIn + c.nin/real + rnd()*c.late + (c.behindAt > 0 && tIn > 1000 + c.behindAt ? 512/c.out : 0);
            if (c.stallFor > 0 && runIn > 1000 + c.stallAt) { tIn += c.stallFor; runIn += c.stallFor; c.stallFor = 0; }
        } else {
            relay_read(r, b, c.ch, c.nout, tOut); int warm = runOut > 1001;
            for (int i = 0; i < c.nout; i++) { double x = b[i*c.ch];
                // A pure tone obeys x[n] = 2cos(w)x[n-1] - x[n-2]; a click or skip breaks it.
                if (warm) { double e = fabs(x - 2*cos(2*M_PI*f/c.out)*prev + prev2); if (e > z.jump) z.jump = e;
                    silent = fabs(x) < 1e-4 ? silent + 1 : 0; if (silent > z.quiet) z.quiet = silent; }
                prev2 = prev; prev = x; }
            RelayStats s = relay_stats(r); if (warm) { seen = 1; z.minDelay = fmin(z.minDelay, s.delayMs); z.maxDelay = fmax(z.maxDelay, s.delayMs); }
            tOut += c.nout/c.out; runOut = tOut + rnd()*c.late*0.5;
        }
    }
    z.gaps = relay_stats(r).gaps; z.quiet = z.quiet/c.out*1000; if (!seen) z.maxDelay = 1e9; relay_destroy(r); return z;
}
int main(void) {
    char t[80]; Res z;
    // Same clock, as measured on a real speaker: samples must come out untouched.
    { Relay *r = relay_create(44100, 44100); float a[512], b[1024]; int w = 0, wrong = 0, got = 0; long off = -1; double tw = 5, tr = 5.003;
      for (int k = 0; k < 4000; k++) { while (tw + 256/44100.0 <= tr) { for (int i = 0; i < 256; i++, w++) a[2*i] = a[2*i+1] = (float)((w % 9973) + 1)/10000; relay_write(r, a, 2, 256, tw); tw += 256/44100.0; }
        relay_read(r, b, 2, 512, tr); tr += 512/44100.0; if (k < 20) continue;
        for (int i = 0; i < 512; i++) { long v = lround(b[2*i]*10000) - 1; if (off < 0) off = v; wrong += v != off || b[2*i] != (float)(off + 1)/10000; off = (off + 1) % 9973; got++; } }
      ok("same clock: samples changed", wrong, 0, 0); ok("same clock: samples checked", got, 1e6, 1e8); relay_destroy(r); }
    const double drift[] = {0, 50, -50, 300, -300};
    for (int i = 0; i < 5; i++) {
        z = go((Case){44100, 44100, drift[i], 0.0015, 1800, 0, 0, 128, 512, 2});
        snprintf(t, sizeof t, "clocks %+.0f ppm apart, 30 min: gaps", drift[i]); ok(t, z.gaps, 0, 0);
        ok("  worst click (tone is 0.5)", z.jump, 0, 0.0006); ok("  longest delay held, ms", z.maxDelay, 5, 30); ok("  shortest delay held, ms", z.minDelay, 24, 30);
    }
    z = go((Case){44100, 44100, 0, 0.0015, 60, 20, 0.5, 128, 512, 2}); ok("half-second stall: breaks", z.gaps, 1, 2); ok("  silence, ms", z.quiet, 400, 560); ok("  delay afterwards, ms (must not grow)", z.maxDelay, 5, 29);
    z = go((Case){44100, 44100, 0, 0.012, 300, 0, 0, 128, 512, 2}); ok("callbacks up to 12 ms late: gaps", z.gaps, 0, 0); ok("  delay, ms", z.maxDelay, 5, 30);
    z = go((Case){44100, 44100, 0, 0.001, 300, 0, 0, 128, 512, 2, 60}); ok("catching falls a whole buffer behind and stays there: gaps", z.gaps, 0, 0); ok("  delay, ms", z.maxDelay, 5, 30);
    z = go((Case){44100, 44100, 0, 0.018, 300, 0, 0, 128, 512, 2}); ok("callbacks up to 18 ms late: breaks, then settles", z.gaps, 0, 8); ok("  delay, ms", z.maxDelay, 5, 38);
    z = go((Case){48000, 44100, 40, 0.001, 120, 0, 0, 128, 512, 2}); ok("48 kHz caught, 44.1 kHz played: gaps", z.gaps, 0, 0); ok("  worst click", z.jump, 0, 0.0006);
    z = go((Case){44100, 48000, 40, 0.001, 120, 0, 0, 512, 512, 2}); ok("44.1 kHz caught, 48 kHz played: gaps", z.gaps, 0, 0); ok("  worst click", z.jump, 0, 0.0006);
    z = go((Case){16000, 16000, 20, 0.001, 120, 0, 0, 128, 256, 1}); ok("mono call mode at 16 kHz: gaps", z.gaps, 0, 0); ok("  worst click", z.jump, 0, 0.002);
    Relay *r = relay_create(44100, 44100); float o[1024]; memset(o, 1, sizeof o); int any = 0; for (int i = 0; i < 100; i++) any += relay_read(r, o, 2, 512, 9 + i*0.0116);
    ok("nothing caught: stays silent", any, 0, 0); ok("  and is not called a gap", relay_stats(r).gaps, 0, 0); relay_destroy(r);
    return bad != 0; }
