/* A made-up SDRplay API for tests (test_sdrplay.py): the receivers in FAKE_RSP ("SERIAL:HWVER;…") send
 * the signed 16-bit 22 050 Hz audio of FAKE_AUDIO in FM (repeated), else a carrier, 264.6 kHz above the tuned frequency, as fast
 * as they are read or, with FAKE_REALTIME=1, at the sample rate. What they were set to goes to FAKE_LOG.
 * FAKE_OVERLOAD=1: overloaded until the gain is 12 dB lower. FAKE_GONE=N: unplugged after N samples. */
#include <math.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <sdrplay_api.h>

static sdrplay_api_DevParamsT dp;
static sdrplay_api_RxChannelParamsT ca, cb;
static sdrplay_api_DeviceParamsT par = { &dp, &ca, &cb };
static sdrplay_api_CallbackFnsT fns;
static void *ctx;
static sdrplay_api_DeviceT used;
static volatile int run;
static pthread_t th;
static int locked, start_gr;

static void note(const char *what) {
  const char *f = getenv("FAKE_LOG");
  FILE *o = f ? fopen(f, "a") : NULL;
  sdrplay_api_RxChannelParamsT *c = used.tuner == sdrplay_api_Tuner_B ? &cb : &ca;
  if (!o) return;
  fprintf(o, "%s serial=%s tuner=%d fs=%.0f rf=%.0f bw=%d gr=%d lna=%d agc=%d dxant=%d dxbias=%d r2ant=%d r2bias=%d duobias=%d 1abias=%d\n", what,
          used.SerNo, used.tuner, dp.fsFreq.fsHz, c->tunerParams.rfFreq.rfHz, c->tunerParams.bwType, c->tunerParams.gain.gRdB,
          c->tunerParams.gain.LNAstate, c->ctrlParams.agc.enable, dp.rspDxParams.antennaSel, dp.rspDxParams.biasTEnable,
          c->rsp2TunerParams.antennaSel, c->rsp2TunerParams.biasTEnable, c->rspDuoTunerParams.biasTEnable, c->rsp1aTunerParams.biasTEnable);
  fclose(o);
}

static void event(sdrplay_api_EventT id, int overload) {
  sdrplay_api_EventParamsT p;
  memset(&p, 0, sizeof p);
  p.powerOverloadParams.powerOverloadChangeType = overload ? sdrplay_api_Overload_Detected : sdrplay_api_Overload_Corrected;
  fns.EventCbFn(id, used.tuner, &p, ctx);
}

static void *stream(void *x) {
  enum { N = 1260 };
  short xi[N], xq[N], a = 0;
  unsigned long long n = 0, gone = getenv("FAKE_GONE") ? strtoull(getenv("FAKE_GONE"), NULL, 10) : 0;
  FILE *f = getenv("FAKE_AUDIO") ? fopen(getenv("FAKE_AUDIO"), "rb") : NULL;
  double ph = 0;
  unsigned int seed = 1;
  int real = getenv("FAKE_REALTIME") != NULL, over = getenv("FAKE_OVERLOAD") != NULL, i;
  sdrplay_api_RxChannelParamsT *c = used.tuner == sdrplay_api_Tuner_B ? &cb : &ca;
  (void)x;
  for (; run; n += N) {
    sdrplay_api_StreamCbParamsT p;
    memset(&p, 0, sizeof p);
    p.firstSampleNum = (unsigned int)n;
    if (gone && n >= gone) { event(sdrplay_api_DeviceRemoved, 0); return NULL; }
    if (f) {
      for (i = 0; i < N; i++) {                   /* 3 kHz of deviation, and some noise */
        if ((n + i) % 108 == 0 && fread(&a, 2, 1, f) < 1) { rewind(f); if (fread(&a, 2, 1, f) < 1) return NULL; }
        ph += 2 * M_PI * (264600.0 + 3000.0 * a / 32768) / dp.fsFreq.fsHz;
        if (ph > 2 * M_PI) ph -= 2 * M_PI;
        xi[i] = (short)(1500 * cos(ph) + rand_r(&seed) % 1000 - 500);
        xq[i] = (short)(1500 * sin(ph) + rand_r(&seed) % 1000 - 500);
      }
    } else {
      for (i = 0; i < N; i++) {
        double w = 2 * M_PI * 264600.0 * (double)(n + i) / dp.fsFreq.fsHz;
        xi[i] = (short)(3000 * cos(w)); xq[i] = (short)(3000 * sin(w));
      }
    }
    fns.StreamACbFn(xi, xq, &p, N, n == 0, ctx);
    if (over && n % (N * 200) == 0 && c->tunerParams.gain.gRdB < start_gr + 12) event(sdrplay_api_PowerOverloadChange, 1);
    usleep(real ? (useconds_t)(N * 1e6 / dp.fsFreq.fsHz * 0.9) : 60);
  }
  if (f) fclose(f);
  return NULL;
}

sdrplay_api_ErrT sdrplay_api_Open(void) { return getenv("FAKE_NO_SERVICE") ? sdrplay_api_Fail : sdrplay_api_Success; }
sdrplay_api_ErrT sdrplay_api_Close(void) { return sdrplay_api_Success; }
sdrplay_api_ErrT sdrplay_api_LockDeviceApi(void) { locked++; return sdrplay_api_Success; }
sdrplay_api_ErrT sdrplay_api_UnlockDeviceApi(void) { locked--; return sdrplay_api_Success; }
sdrplay_api_ErrT sdrplay_api_GetDevices(sdrplay_api_DeviceT *d, unsigned int *n, unsigned int max) {
  char *s = strdup(getenv("FAKE_RSP") ? getenv("FAKE_RSP") : ""), *t, *save;
  *n = 0;
  for (t = strtok_r(s, ";", &save); t && *n < max; t = strtok_r(NULL, ";", &save), (*n)++) {
    char *c = strchr(t, ':');
    memset(&d[*n], 0, sizeof *d);
    *c = 0;
    snprintf(d[*n].SerNo, sizeof d[*n].SerNo, "%s", t);
    d[*n].hwVer = (unsigned char)atoi(c + 1);
    d[*n].tuner = d[*n].hwVer == SDRPLAY_RSPduo_ID ? (sdrplay_api_TunerSelectT)3 : sdrplay_api_Tuner_A;
  }
  free(s);
  return sdrplay_api_Success;
}
sdrplay_api_ErrT sdrplay_api_SelectDevice(sdrplay_api_DeviceT *d) { d->dev = &dp; used = *d; return locked == 1 ? sdrplay_api_Success : sdrplay_api_Fail; }
sdrplay_api_ErrT sdrplay_api_ReleaseDevice(sdrplay_api_DeviceT *d) { (void)d; note("release"); return sdrplay_api_Success; }
const char *sdrplay_api_GetErrorString(sdrplay_api_ErrT e) { return e == sdrplay_api_Success ? "Success" : "Fail"; }
sdrplay_api_ErrT sdrplay_api_DebugEnable(HANDLE h, sdrplay_api_DbgLvl_t l) { (void)h; (void)l; return sdrplay_api_Success; }
sdrplay_api_ErrT sdrplay_api_GetDeviceParams(HANDLE h, sdrplay_api_DeviceParamsT **p) { (void)h; *p = &par; return sdrplay_api_Success; }
sdrplay_api_ErrT sdrplay_api_Init(HANDLE h, sdrplay_api_CallbackFnsT *c, void *x) {
  (void)h; fns = *c; ctx = x; run = 1;
  start_gr = (used.tuner == sdrplay_api_Tuner_B ? &cb : &ca)->tunerParams.gain.gRdB;
  note("init");
  return pthread_create(&th, NULL, stream, NULL) ? sdrplay_api_Fail : sdrplay_api_Success;
}
sdrplay_api_ErrT sdrplay_api_Uninit(HANDLE h) { (void)h; run = 0; pthread_join(th, NULL); note("uninit"); return sdrplay_api_Success; }
sdrplay_api_ErrT sdrplay_api_Update(HANDLE h, sdrplay_api_TunerSelectT t, sdrplay_api_ReasonForUpdateT r, sdrplay_api_ReasonForUpdateExtension1T x) {
  (void)h; (void)t; (void)x;
  if (r == sdrplay_api_Update_Tuner_Gr) note("gain");
  return sdrplay_api_Success;
}
