#include "dsp.h"
#include <math.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

typedef struct { double b0, b1, b2, a1, a2; } Coef;
typedef struct { double z1, z2; } State;
#define LOOK 256
#define RING 65536
struct DSP {
    double rate;
    _Atomic float target[P_COUNT];
    _Atomic float peakIn, peakOut;
    float now[P_COUNT];
    Coef bass, mids, vocals, treble;
    State sb[2], sm[2], sv, st[2];
    double gain, nightEnv, limGain;
    float delay[2][LOOK];
    float hold[LOOK];
    int pos, look;
    _Atomic float ring[RING];
    _Atomic unsigned ringPos;
};

static Coef norm(double b0, double b1, double b2, double a0, double a1, double a2) {
    Coef c = { b0/a0, b1/a0, b2/a0, a1/a0, a2/a0 }; return c;
}
static Coef peaking(double rate, double f, double q, double db) {
    double A = pow(10, db/40), w = 2*M_PI*f/rate, al = sin(w)/(2*q), c = cos(w);
    return norm(1+al*A, -2*c, 1-al*A, 1+al/A, -2*c, 1-al/A);
}
static Coef shelf(double rate, double f, double db, int high) {
    double A = pow(10, db/40), w = 2*M_PI*f/rate, c = cos(w), s = sin(w), k = 2*sqrt(A)*s/2*M_SQRT2;
    if (high) return norm(A*((A+1)+(A-1)*c+k), -2*A*((A-1)+(A+1)*c), A*((A+1)+(A-1)*c-k), (A+1)-(A-1)*c+k, 2*((A-1)-(A+1)*c), (A+1)-(A-1)*c-k);
    return norm(A*((A+1)-(A-1)*c+k), 2*A*((A-1)-(A+1)*c), A*((A+1)-(A-1)*c-k), (A+1)+(A-1)*c+k, -2*((A-1)+(A+1)*c), (A+1)+(A-1)*c-k);
}
static inline double run(const Coef *c, State *s, double x) {
    double y = c->b0*x + s->z1;
    s->z1 = c->b1*x - c->a1*y + s->z2;
    s->z2 = c->b2*x - c->a2*y;
    return y;
}
static void coefs(DSP *d) {
    double hi = fmin(6500, d->rate*0.4), vo = fmin(2400, d->rate*0.3);
    d->bass = shelf(d->rate, 140, d->now[P_BASS], 0);
    d->mids = peaking(d->rate, 600, 0.8, d->now[P_MIDS]);
    d->vocals = peaking(d->rate, vo, 0.7, d->now[P_VOCALS]);
    d->treble = shelf(d->rate, hi, d->now[P_TREBLE], 1);
}
DSP *dsp_create(double rate) {
    DSP *d = calloc(1, sizeof *d);
    d->rate = rate > 0 ? rate : 48000; d->gain = 1; d->limGain = 1;
    d->look = (int)fmin(LOOK - 1, d->rate * 0.004);
    coefs(d); return d;
}
void dsp_destroy(DSP *d) { free(d); }
void dsp_set(DSP *d, int p, float v) { if (p >= 0 && p < P_COUNT && isfinite(v)) atomic_store(&d->target[p], v); }
float dsp_peak(DSP *d, int o) { return atomic_exchange(o ? &d->peakOut : &d->peakIn, 0); }

void dsp_recent(DSP *d, float *out, int n, int delay) {
    if (delay < 0) delay = 0;
    if (delay > RING - n - 4096) delay = RING - n - 4096;
    unsigned p = atomic_load_explicit(&d->ringPos, memory_order_acquire);
    for (int i = 0; i < n; i++) out[i] = atomic_load_explicit(&d->ring[(p - delay - n + i) & (RING-1)], memory_order_relaxed);
}
static double mag2(const Coef *c, double w) {
    double c1 = cos(w), s1 = sin(w), c2 = cos(2*w), s2 = sin(2*w);
    double nr = c->b0 + c->b1*c1 + c->b2*c2, ni = c->b1*s1 + c->b2*s2, dr = 1 + c->a1*c1 + c->a2*c2, di = c->a1*s1 + c->a2*s2;
    return (nr*nr + ni*ni)/(dr*dr + di*di);
}
void dsp_curve(double rate, const float *v, const double *f, float *db, int n) {
    DSP t; t.rate = rate; memcpy(t.now, v, sizeof t.now); coefs(&t);
    for (int i = 0; i < n; i++) { double w = 2*M_PI*f[i]/rate;
        db[i] = (float)(10*log10(mag2(&t.bass,w)*mag2(&t.mids,w)*mag2(&t.vocals,w)*mag2(&t.treble,w))); }
}

void dsp_process(DSP *d, float *l, float *r, int stride, int frames) {
    const double ceil = 0.966;                                  // -0.3 dBFS
    const double rel = 1 - exp(-1/(0.12*d->rate)), att = 1 - exp(-5.0/d->look);
    const double nAtt = 1 - exp(-1/(0.01*d->rate)), nRel = 1 - exp(-1/(0.4*d->rate));
    float pin = 0, pout = 0;
    for (int start = 0; start < frames; start += 32) {
        int n = frames - start < 32 ? frames - start : 32, moved = 0;
        for (int p = 0; p < P_COUNT; p++) {                     // glide so sliders do not click
            float t = atomic_load_explicit(&d->target[p], memory_order_relaxed), dif = t - d->now[p];
            if (dif != 0) { d->now[p] = fabsf(dif) < 0.005f ? t : d->now[p] + dif*0.04f; moved = 1; }
        }
        if (moved) coefs(d);
        double g = pow(10, d->now[P_BOOST]/20), night = d->now[P_NIGHT];
        for (int i = start; i < start + n; i++) {
            float *pl = l + i*stride, *pr = r + i*stride;
            double a = isfinite(*pl) ? *pl : 0, b = isfinite(*pr) ? *pr : 0;
            float ai = fmaxf(fabsf((float)a), fabsf((float)b)); if (ai > pin) pin = ai;
            a = run(&d->mids, &d->sm[0], run(&d->bass, &d->sb[0], a));
            b = run(&d->mids, &d->sm[1], run(&d->bass, &d->sb[1], b));
            // Voices sit in the centre of a stereo mix, so only the centre gets the vocal band.
            double mid = (a+b)*0.5, side = (a-b)*0.5;
            mid = run(&d->vocals, &d->sv, mid);
            a = run(&d->treble, &d->st[0], mid+side); b = run(&d->treble, &d->st[1], mid-side);
            // Night mode: squeeze loud parts 3:1 above -30 dB, then lift everything 9 dB.
            double lev = fmax(fabs(a), fabs(b));
            d->nightEnv += (lev - d->nightEnv) * (lev > d->nightEnv ? nAtt : nRel);
            double ng = 1;
            if (night > 0) {
                double db = 20*log10(d->nightEnv + 1e-9), over = db + 30;
                ng = pow(10, night*(9 - (over > 0 ? over*2/3 : 0))/20);
            }
            a *= g*ng; b *= g*ng;
            // Look-ahead limiter: boost gets louder without crackling.
            d->delay[0][d->pos] = (float)a; d->delay[1][d->pos] = (float)b;
            double pk = fmax(fabs(a), fabs(b));
            d->hold[d->pos] = (float)(pk > ceil ? ceil/pk : 1);
            double want = 1;
            for (int k = 0; k <= d->look; k++) { double h = d->hold[(d->pos - k + LOOK) & (LOOK-1)]; if (h && h < want) want = h; }
            d->limGain += (want - d->limGain) * (want < d->limGain ? att : rel);
            int q = (d->pos - d->look + LOOK) & (LOOK-1);
            double x = d->delay[0][q]*d->limGain, y = d->delay[1][q]*d->limGain;
            d->pos = (d->pos + 1) & (LOOK-1);
            *pl = (float)fmax(-1, fmin(1, x)); *pr = (float)fmax(-1, fmin(1, y));
            unsigned rp = atomic_load_explicit(&d->ringPos, memory_order_relaxed);
            atomic_store_explicit(&d->ring[rp & (RING-1)], (*pl + *pr)*0.5f, memory_order_relaxed);
            atomic_store_explicit(&d->ringPos, rp + 1, memory_order_release);
            float ao = fmaxf(fabsf(*pl), fabsf(*pr)); if (ao > pout) pout = ao;
        }
    }
    if (pin > atomic_load(&d->peakIn)) atomic_store(&d->peakIn, pin);
    if (pout > atomic_load(&d->peakOut)) atomic_store(&d->peakOut, pout);
}
