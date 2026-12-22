#include "relay.h"
#include <mach/mach_time.h>
#include <math.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

#define SIZE 32768              // frames, a power of two
#define HALF 16                 // the interpolator looks this far to each side
#define PHASES 256
#define FADE 96                 // ramp around any break, so it does not click
#define MARGIN 0.013            // spare sound held for late callbacks, seconds: a little over one speaker buffer
#define MARGIN_MAX 0.021

struct Relay {
    double in, out;             // sample rates
    float ring[SIZE][2];
    float sinc[PHASES + 1][2*HALF];
    // Written by the catching side. mark is odd while the pair below it changes.
    _Atomic uint32_t mark;
    _Atomic uint64_t end;       // frames written so far
    _Atomic double endTime;     // host time just after the last of them
    _Atomic int chunk;
    // Private to the playing side.
    uint64_t seenEnd; double seenTime;
    int going, started, correcting;
    int ranShort; double pos, err, env, margin, brokeAt, shortAt, calmSince;
    // For the log and tests.
    _Atomic uint64_t caught, played;
    _Atomic uint32_t gaps;
    _Atomic float delay, speed, waited, offBy;
};

double relay_seconds(uint64_t t) {
    static mach_timebase_info_data_t b;         // same values every time, so a race is harmless
    if (!b.denom) mach_timebase_info(&b);
    return (double)t * b.numer / b.denom * 1e-9;
}
static double bessel(double x) { double s = 1, t = 1; for (int k = 1; k < 30; k++) { t *= x/(2*k); s += t*t; } return s; }

Relay *relay_create(double in, double out) {
    Relay *r = calloc(1, sizeof *r);
    r->in = in > 0 ? in : 48000; r->out = out > 0 ? out : r->in; r->margin = MARGIN;
    double cut = fmin(1, r->out/r->in);
    for (int p = 0; p <= PHASES; p++) {
        double sum = 0;
        for (int k = 0; k < 2*HALF; k++) {
            double x = k - (HALF - 1) - (double)p/PHASES, u = x/HALF;
            double w = fabs(u) >= 1 ? 0 : bessel(7*sqrt(1 - u*u))/bessel(7), a = M_PI*x*cut;
            double v = (fabs(a) < 1e-9 ? 1 : sin(a)/a)*w; r->sinc[p][k] = (float)v; sum += v;
        }
        for (int k = 0; k < 2*HALF; k++) r->sinc[p][k] /= (float)sum;
    }
    relay_seconds(1);
    return r;
}
void relay_destroy(Relay *r) { free(r); }

void relay_write(Relay *r, const float *in, int ch, int n, double t) {
    if (ch < 1 || n < 1) return;
    uint64_t w = atomic_load_explicit(&r->end, memory_order_relaxed);
    for (int i = 0; i < n; i++) { float *f = r->ring[(w + i) & (SIZE-1)]; f[0] = in[i*ch]; f[1] = ch > 1 ? in[i*ch+1] : in[i*ch]; }
    uint32_t m = atomic_load_explicit(&r->mark, memory_order_relaxed);
    atomic_store_explicit(&r->mark, m + 1, memory_order_relaxed);
    atomic_thread_fence(memory_order_release);
    atomic_store_explicit(&r->endTime, t + n/r->in, memory_order_relaxed);
    atomic_store_explicit(&r->chunk, n, memory_order_relaxed);
    atomic_store_explicit(&r->end, w + n, memory_order_release);
    atomic_store_explicit(&r->mark, m + 2, memory_order_release);
    atomic_fetch_add_explicit(&r->caught, 1, memory_order_relaxed);
}
/// Reads a matching count and time. If the writer is mid-update every time, the last pair is still good.
static void look(Relay *r) {
    for (int i = 0; i < 4; i++) {
        uint32_t a = atomic_load_explicit(&r->mark, memory_order_acquire);
        uint64_t e = atomic_load_explicit(&r->end, memory_order_acquire); double t = atomic_load_explicit(&r->endTime, memory_order_relaxed);
        atomic_thread_fence(memory_order_acquire);
        if (!(a & 1) && atomic_load_explicit(&r->mark, memory_order_relaxed) == a) { r->seenEnd = e; r->seenTime = t; return; }
    }
}
static inline void sample(const Relay *r, double pos, float *a, float *b) {
    uint64_t i = (uint64_t)pos; double f = pos - (double)i;
    if (f == 0) { const float *s = r->ring[i & (SIZE-1)]; *a = s[0]; *b = s[1]; return; }
    int p = (int)(f*PHASES); float u = (float)(f*PHASES - p); const float *c = r->sinc[p], *d = r->sinc[p+1];
    float x = 0, y = 0;
    for (int k = 0; k < 2*HALF; k++) { const float *s = r->ring[(i - (HALF-1) + k) & (SIZE-1)]; float h = c[k] + (d[k] - c[k])*u; x += s[0]*h; y += s[1]*h; }
    *a = x; *b = y;
}
static void stop(Relay *r, double now, double off) {
    r->going = 0; r->brokeAt = now;
    atomic_store_explicit(&r->waited, (float)((now - r->seenTime)*1000), memory_order_relaxed); atomic_store_explicit(&r->offBy, (float)(off/r->in*1000), memory_order_relaxed);
    atomic_fetch_add_explicit(&r->gaps, 1, memory_order_relaxed);
}

int relay_read(Relay *r, float *out, int ch, int n, double now) {
    atomic_fetch_add_explicit(&r->played, 1, memory_order_relaxed);
    memset(out, 0, sizeof(float)*(size_t)n*(size_t)ch);
    look(r);
    const double base = r->in/r->out, need = n*base + HALF + 1;
    // Where the catching side is right now, between its callbacks too. Comparing against this
    // instead of the raw count keeps the delay steady whatever order the two callbacks run in.
    const double head = (double)r->seenEnd + (now - r->seenTime)*r->in;
    const double goal = need + atomic_load_explicit(&r->chunk, memory_order_relaxed) + r->margin*r->in;
    if (!r->going) {
        double p = floor(head - goal);
        if (now - r->seenTime > 0.1 || p < HALF || p + need > (double)r->seenEnd) return 0;
        // Running short twice within a minute means catching has become later, so hold a little more.
        // A single break is a passing hiccup of the whole Mac: more delay would not have helped.
        if (r->ranShort) {
            if (now - r->brokeAt < 0.1 && r->shortAt > 0 && r->brokeAt - r->shortAt < 60) { r->margin = fmin(MARGIN_MAX, r->margin + 0.002); p = fmax(HALF, p - floor(0.002*r->in)); }
            r->shortAt = r->brokeAt; r->ranShort = 0;
        }
        r->pos = p; r->err = 0; r->env = 0; r->correcting = 0; r->calmSince = now; r->going = r->started = 1;
    } else if (now - r->calmSince > 120) { r->margin = fmax(MARGIN, r->margin - 0.001); r->calmSince = now; }

    double off = head - r->pos - goal;
    r->err += (off - r->err)*fmin(1, n/r->out/0.5);
    // Two clocks never quite agree. Past half a millisecond, play up to 0.05% faster or slower until it is made up.
    // With matching clocks this stays off and every sample passes through unchanged.
    double lim = 0.0005*r->in, step = base;
    if (fabs(r->err) > lim) r->correcting = 1;
    if (r->correcting) {
        step = base*(1 + fmax(-0.0005, fmin(0.0005, r->err*5e-6)));
        if (fabs(r->err) < 2) { r->correcting = 0; step = base; }
    }
    if (!r->correcting && base == 1) step = 1 + (round(r->pos) - r->pos)/n;      // land back on whole samples

    int have = n, breaking = 0, ranShort = 0;
    double last = (double)r->seenEnd - HALF - 1;
    if (r->pos + n*step > last) { have = (int)fmax(0, fmin(n, floor((last - r->pos)/step))); breaking = 1; ranShort = off > -0.03*r->in; }
    else if (fabs(off) > 0.03*r->in) breaking = 1;                                // far off after a stall: fade and start again
    int tail = have < FADE ? have : FADE;
    float peak = 0;
    for (int i = 0; i < have; i++) {
        float a, b; sample(r, r->pos + i*step, &a, &b);
        r->env = fmin(1, r->env + 1.0/FADE);
        float g = (float)r->env; if (breaking && i >= have - tail) g *= (float)(have - 1 - i)/tail;
        a *= g; b *= g; peak = fmaxf(peak, fmaxf(fabsf(a), fabsf(b)));
        if (ch > 1) { out[i*ch] = a; out[i*ch+1] = b; } else out[i] = (a + b)*0.5f;
    }
    r->pos += n*step;
    if (!r->correcting && base == 1) r->pos = round(r->pos);
    atomic_store_explicit(&r->delay, (float)((head - r->pos + n*step)/r->in*1000), memory_order_relaxed);
    atomic_store_explicit(&r->speed, (float)((step/base - 1)*1e6), memory_order_relaxed);
    if (breaking) { r->ranShort = ranShort; stop(r, now, off); }
    return peak > 0;
}
RelayStats relay_stats(Relay *r) {
    RelayStats s = { atomic_load(&r->caught), atomic_load(&r->played), atomic_load(&r->gaps), atomic_load(&r->delay), atomic_load(&r->speed), atomic_load(&r->waited), atomic_load(&r->offBy) }; return s;
}
