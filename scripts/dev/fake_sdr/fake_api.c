/* A made-up Airspy and MiriSDR for test_sdr_rx.sh. Both send the signed 16-bit 22 050 Hz audio of FAKE_AUDIO in FM
 * (repeated) with some noise, else a carrier, FAKE_HZ (264 600) above the tuned frequency, as fast as they are read or,
 * with FAKE_REALTIME=1, at the sample rate. What they were set to goes to FAKE_LOG. FAKE_GONE=N: unplugged after N
 * samples. FAKE_AIRSPY "SERIAL;…" (hex), FAKE_RATES "2500000 10000000"; FAKE_MIRI "NAME;…". */
#define _GNU_SOURCE
#include <math.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#include "libairspy/airspy.h"
#include "mirisdr.h"

static uint32_t rate, freq;
static int gain = -1, agc, bias, bw;
static volatile int run, unplugged;

static void note(const char *what, const char *who) {
  FILE *o = getenv("FAKE_LOG") ? fopen(getenv("FAKE_LOG"), "a") : NULL;
  if (!o) return;
  fprintf(o, "%s %s fs=%u rf=%u gain=%d agc=%d bias=%d bw=%d\n", what, who, rate, freq, gain, agc, bias, bw);
  fclose(o);
}
/* N samples, -1..1, from the nth on */
#define N 4096
static void make(float *iq, unsigned long long n) {
  static FILE *f;
  static double ph, at;
  static short a;
  static unsigned int seed = 1;
  double hz = getenv("FAKE_HZ") ? atof(getenv("FAKE_HZ")) : 264600;
  int i;
  if (!f && getenv("FAKE_AUDIO")) f = fopen(getenv("FAKE_AUDIO"), "rb");
  for (i = 0; i < N; i++) {
    if (f) {
      for (at += 22050.0 / rate; at >= 1; at -= 1) if (fread(&a, 2, 1, f) < 1) { rewind(f); if (fread(&a, 2, 1, f) < 1) return; }
      ph = fmod(ph + 2 * M_PI * (hz + 3000.0 * a / 32768) / rate, 2 * M_PI);
      iq[2 * i] = (float)((1500 * cos(ph) + rand_r(&seed) % 1000 - 500) / 32768);
      iq[2 * i + 1] = (float)((1500 * sin(ph) + rand_r(&seed) % 1000 - 500) / 32768);
    } else {
      double w = 2 * M_PI * fmod(hz * (double)(n + (unsigned)i) / rate, 1);
      iq[2 * i] = (float)(0.1 * cos(w)); iq[2 * i + 1] = (float)(0.1 * sin(w));
    }
  }
}
static void pace(unsigned long long n, struct timespec *t0) {
  struct timespec t;
  double due;
  if (!getenv("FAKE_REALTIME")) { usleep(200); return; }
  clock_gettime(CLOCK_MONOTONIC, &t);
  due = (double)n / rate - ((double)(t.tv_sec - t0->tv_sec) + (double)(t.tv_nsec - t0->tv_nsec) / 1e9);
  if (due > 0) usleep((useconds_t)(due * 1e6));
}
static int over(unsigned long long n) { return getenv("FAKE_GONE") && n >= strtoull(getenv("FAKE_GONE"), NULL, 10); }
/* the i-th entry of "a;b;c", or NULL */
static const char *item(const char *list, int i) {
  static char buf[256];
  char *t, *save;
  snprintf(buf, sizeof buf, "%s", list ? list : "");
  for (t = strtok_r(buf, ";", &save); t && i > 0; i--) t = strtok_r(NULL, ";", &save);
  return t;
}

/* ---- Airspy */
static struct airspy_device air;
static airspy_sample_block_cb_fn cb;
static void *cbx;
static pthread_t th;
static char name[20];
static void *stream(void *x) {
  float iq[2 * N];
  unsigned long long n;
  struct timespec t0;
  (void)x;
  clock_gettime(CLOCK_MONOTONIC, &t0);
  for (n = 0; run; n += N) {
    airspy_transfer t = { &air, cbx, iq, N, 0, AIRSPY_SAMPLE_FLOAT32_IQ };
    if (over(n)) { unplugged = 1; break; }
    make(iq, n);
    cb(&t);
    pace(n, &t0);
  }
  return NULL;
}
int airspy_list_devices(uint64_t *s, int count) {
  int i;
  for (i = 0; i < count && item(getenv("FAKE_AIRSPY"), i); i++) s[i] = strtoull(item(getenv("FAKE_AIRSPY"), i), NULL, 16);
  return i;
}
int airspy_open_sn(struct airspy_device **d, uint64_t serial) {
  uint64_t s[8];
  int i, n = airspy_list_devices(s, 8);
  for (i = 0; i < n; i++) if (s[i] == serial || !serial) {
    air.serial = s[i]; *d = &air;
    snprintf(name, sizeof name, "%016llX", (unsigned long long)s[i]);
    return AIRSPY_SUCCESS;
  }
  return AIRSPY_ERROR_NOT_FOUND;
}
int airspy_open(struct airspy_device **d) { return airspy_open_sn(d, 0); }
int airspy_close(struct airspy_device *d) { (void)d; note("close", name); return 0; }
int airspy_get_samplerates(struct airspy_device *d, uint32_t *b, const uint32_t len) {
  const char *r = getenv("FAKE_RATES") ? getenv("FAKE_RATES") : "10000000 2500000";
  uint32_t v[2];
  (void)d;
  sscanf(r, "%u %u", &v[0], &v[1]);
  if (len) memcpy(b, v, (len < 2 ? len : 2) * sizeof *b); else *b = 2;
  return 0;
}
int airspy_set_samplerate(struct airspy_device *d, uint32_t r) { (void)d; rate = r; return 0; }
int airspy_set_sample_type(struct airspy_device *d, enum airspy_sample_type t) { (void)d; (void)t; return 0; }
int airspy_start_rx(struct airspy_device *d, airspy_sample_block_cb_fn c, void *x) { (void)d; cb = c; cbx = x; run = 1; return pthread_create(&th, NULL, stream, NULL); }
int airspy_stop_rx(struct airspy_device *d) { (void)d; if (run) { run = 0; pthread_join(th, NULL); } return 0; }
int airspy_is_streaming(struct airspy_device *d) { (void)d; return run && !unplugged; }
int airspy_set_freq(struct airspy_device *d, const uint32_t hz) { (void)d; freq = hz; note("init", name); return 0; }
int airspy_set_linearity_gain(struct airspy_device *d, uint8_t v) { (void)d; gain = v; return 0; }
int airspy_set_vga_gain(struct airspy_device *d, uint8_t v) { (void)d; gain = v; return 0; }
int airspy_set_lna_agc(struct airspy_device *d, uint8_t v) { (void)d; agc = v; return 0; }
int airspy_set_mixer_agc(struct airspy_device *d, uint8_t v) { (void)d; agc = v; return 0; }
int airspy_set_rf_bias(struct airspy_device *d, uint8_t v) { (void)d; bias = v; return 0; }
const char *airspy_error_name(enum airspy_error e) { return e == AIRSPY_ERROR_NOT_FOUND ? "AIRSPY_ERROR_NOT_FOUND" : "AIRSPY_ERROR"; }

/* ---- MiriSDR */
struct mirisdr_dev { int n; };
static struct mirisdr_dev miri;
static char mname[64];
uint32_t mirisdr_get_device_count(void) { uint32_t n = 0; while (item(getenv("FAKE_MIRI"), (int)n)) n++; return n; }
const char *mirisdr_get_device_name(uint32_t i) { return item(getenv("FAKE_MIRI"), (int)i); }
int mirisdr_open(mirisdr_dev_t **p, uint32_t i) { snprintf(mname, sizeof mname, "#%u", i); *p = &miri; return 0; }
int mirisdr_close(mirisdr_dev_t *p) { (void)p; note("close", mname); return 0; }
int mirisdr_read_async(mirisdr_dev_t *p, mirisdr_read_async_cb_t c, void *ctx, uint32_t num, uint32_t len) {
  float iq[2 * N];
  short s[2 * N];
  unsigned long long n;
  struct timespec t0;
  int i;
  (void)p; (void)num; (void)len;
  note("init", mname);
  clock_gettime(CLOCK_MONOTONIC, &t0);
  run = 1;
  for (n = 0; run; n += N) {
    if (over(n)) return -1;
    make(iq, n);
    for (i = 0; i < 2 * N; i++) s[i] = (short)(iq[i] * 32767);
    c((unsigned char *)s, sizeof s, ctx);
    pace(n, &t0);
  }
  return 0;
}
int mirisdr_cancel_async(mirisdr_dev_t *p) { (void)p; run = 0; return 0; }
int mirisdr_set_sample_rate(mirisdr_dev_t *p, uint32_t r) { (void)p; rate = r; return 0; }
int mirisdr_set_center_freq(mirisdr_dev_t *p, uint32_t f) { (void)p; freq = f; return 0; }
int mirisdr_set_if_freq(mirisdr_dev_t *p, uint32_t f) { (void)p; (void)f; return 0; }
int mirisdr_set_bandwidth(mirisdr_dev_t *p, uint32_t b) { (void)p; bw = (int)b; return 0; }
int mirisdr_set_tuner_gain(mirisdr_dev_t *p, int g) { (void)p; gain = g; return 0; }
int mirisdr_get_tuner_gain(mirisdr_dev_t *p) { (void)p; return gain; }
int mirisdr_set_bias(mirisdr_dev_t *p, int b) { (void)p; bias = b; return 0; }
