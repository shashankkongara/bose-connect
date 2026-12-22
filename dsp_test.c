#include "dsp.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>
static int bad;
static void ok(const char *n, double v, double lo, double hi) { int g = v>=lo && v<=hi; bad += !g; printf("%s %-44s %8.2f  [%g, %g]\n", g?"ok  ":"FAIL", n, v, lo, hi); }
#define N 96000
static float L[N], R[N];
static double gainAt(double f, double amp, int side, int p, float v, int p2, float v2, double *peak) {
    DSP *d = dsp_create(48000); dsp_set(d,p,v); if (p2>=0) dsp_set(d,p2,v2);
    for (int i=0;i<N;i++){ L[i]=amp*sin(2*M_PI*f*i/48000); R[i]=side?-L[i]:L[i]; }
    for (int i=0;i<N;i+=512) dsp_process(d,L+i,R+i,1,N-i<512?N-i:512);
    double s=0,m=0; for(int i=0;i<N;i++) m=fmax(m,fabs(L[i])); for(int i=N/2;i<N;i++) s+=L[i]*L[i];
    if(peak)*peak=m; dsp_destroy(d); return 20*log10(sqrt(s/(N/2))/(amp/M_SQRT2));
}
int main(void){
    double pk;
    ok("flat 1 kHz", gainAt(1000,.05,0,P_BASS,0,-1,0,0),-.05,.05);
    ok("bass +9 at 40 Hz", gainAt(40,.05,0,P_BASS,9,-1,0,0),8,9.2);
    ok("bass +9 at 3 kHz (untouched)", gainAt(3000,.05,0,P_BASS,9,-1,0,0),-.2,.2);
    ok("bass -9 at 40 Hz", gainAt(40,.05,0,P_BASS,-9,-1,0,0),-9.2,-8);
    ok("mids +6 at 600 Hz", gainAt(600,.05,0,P_MIDS,6,-1,0,0),5.8,6.2);
    ok("vocals +8 at 2.4 kHz, centre", gainAt(2400,.05,0,P_VOCALS,8,-1,0,0),7.8,8.2);
    ok("vocals +8 at 2.4 kHz, sides (untouched)", gainAt(2400,.05,1,P_VOCALS,8,-1,0,0),-.1,.1);
    ok("treble +9 at 14 kHz", gainAt(14000,.05,0,P_TREBLE,9,-1,0,0),8,9.2);
    ok("treble +9 at 200 Hz (untouched)", gainAt(200,.05,0,P_TREBLE,9,-1,0,0),-.2,.2);
    ok("boost +12", gainAt(1000,.05,0,P_BOOST,12,-1,0,0),11.9,12.1);
    gainAt(60,.9,0,P_BOOST,12,P_BASS,12,&pk); ok("peak, loud input with +12 boost +12 bass", pk,.5,.985);
    ok("night: quiet -46 dB", gainAt(1000,.005,0,P_NIGHT,1,-1,0,0),8.5,9.5);
    ok("night: loud -6 dB", gainAt(1000,.5,0,P_NIGHT,1,-1,0,0),-9,-4);
    srand(1); DSP*d=dsp_create(48000); dsp_set(d,P_BOOST,12); dsp_set(d,P_NIGHT,1); int nan=0; clock_t t=clock();
    for(int k=0;k<60;k++){ for(int i=0;i<48000;i++){L[i]=rand()/(float)RAND_MAX*2-1;R[i]=rand()/(float)RAND_MAX*2-1;} if(k==5)L[7]=NAN;
      for(int p=0;p<5;p++) dsp_set(d,p,(rand()%25)-12);
      for(int i=0;i<48000;i+=480) dsp_process(d,L+i,R+i,1,480); for(int i=0;i<48000;i++) nan+=!isfinite(L[i])||fabsf(L[i])>1; }
    ok("bad samples in 60 s of noise + slider abuse",nan,0,0); ok("CPU % of one core",(double)(clock()-t)/CLOCKS_PER_SEC/60*100,0,8);
    return bad!=0; }
