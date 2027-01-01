/*
 * sdr_rx: samples of an Airspy (R2, Mini) or a MiriSDR (MSi2500/MSi001) on stdout, for receive_sat.sh (v1.26.0),
 * with rtl_sdr's options and sdrplay_rx.c's output. The install builds it twice, with the drivers' libraries on
 * this computer:
 *   -DAIRSPY    /usr/local/bin/rd1-airspy-rx    (libairspy)
 *   -DMIRISDR   /usr/local/bin/rd1-mirisdr-rx   (libmirisdr 4 or 5)
 *
 *   rd1-airspy-rx -l                        the receivers: "<serial> <model>" a line
 *   rd1-airspy-rx -s RATE -f HZ [-g DB] [-p PPM] [-n SAMPLES] [-S SERIAL] [-d N] [-T] -
 *
 * Output: signed 16-bit I and Q, interleaved (full scale 32767), at RATE. An Airspy samples at its own rates only
 * (R2 2.5 and 10 MS/s, Mini 3 and 6): the lowest one above RATE is taken and resampled here.
 *   -g  1-49.6, the more the louder, as on an RTL-SDR. Airspy: its 22 linearity steps spread over that range, 0 = its
 *       own automatic gain. MiriSDR: 49.6 is 82 dB of the tuner's 102, each dB less takes one back, 0 = 60 dB (it
 *       has no automatic gain).
 *   -p  how far its crystal is off, in ppm (> 0: it runs fast), like rtl_sdr's
 *   -S  the serial number; a MiriSDR has none: "MSi2500", the second one "MSi2500.2"
 *   -d  the station's number for it: not used here, other scripts find this process by it
 *   -a  taken and not used (sdrplay_rx's antenna socket)
 *   -T  the bias tee on (on a MiriSDR only where the board has one)
 * It ends with an error when the receiver goes away or sends nothing for 10 s.
 */
#define _GNU_SOURCE
#include <errno.h>
#include <math.h>
#include <pthread.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#define RING (1u << 24)         /* samples: 7 s at 2.38 MS/s, 64 MB */
#define SILENT_S 10

static short *ring;
static unsigned long long head, tail, lost_ring, lost_usb;      /* samples in, samples out */
static pthread_mutex_t mu = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t more = PTHREAD_COND_INITIALIZER;
static volatile sig_atomic_t quit;

static void on_signal(int s) { (void)s; quit = 1; }

static void put(const short *iq, unsigned int n) {
  unsigned int i;
  pthread_mutex_lock(&mu);
  for (i = 0; i < n; i++) {
    if (head - tail >= RING) { lost_ring += n - i; break; }
    ring[2 * (head % RING)] = iq[2 * i];
    ring[2 * (head % RING) + 1] = iq[2 * i + 1];
    head++;
  }
  pthread_cond_signal(&more);
  pthread_mutex_unlock(&mu);
}

#ifdef AIRSPY
#define NAME "airspy_rx"
#include <libairspy/airspy.h>

/* The resampler: a Kaiser-windowed sinc of TAPS input samples, tabled at PHASES places between two samples and
 * interpolated between those. */
#define TAPS 48
#define PHASES 256
#define BLOCK 4096
static float coef[PHASES + 1][TAPS], hist[2 * (TAPS + BLOCK)];
static unsigned int held = TAPS - 1;            /* samples in hist, the first TAPS - 1 silent */
static unsigned long long frac_num;             /* the next output's place after hist[0], in 1/out_rate samples */
static uint32_t in_rate, out_rate;
static struct airspy_device *dev;

static double bessel0(double x) {
  double s = 1, t = 1;
  int k;
  for (k = 1; k < 40; k++) { t *= (x / 2 / k) * (x / 2 / k); s += t; }
  return s;
}

static void make_filter(void) {
  double cut = 0.5 * out_rate / in_rate, beta = 6.0;
  int p, k;
  for (p = 0; p <= PHASES; p++) {
    double sum = 0;
    for (k = 0; k < TAPS; k++) {
      double t = k - (TAPS / 2 - 1) - (double)p / PHASES, u = t / (TAPS / 2);
      double w = fabs(u) < 1 ? bessel0(beta * sqrt(1 - u * u)) / bessel0(beta) : 0;
      coef[p][k] = (float)((fabs(t) < 1e-9 ? 2 * cut : sin(2 * M_PI * cut * t) / (M_PI * t)) * w);
      sum += coef[p][k];
    }
    for (k = 0; k < TAPS; k++) coef[p][k] = (float)(coef[p][k] / sum);
  }
}

static short to16(float v) {
  v *= 32767.f;
  return (short)(v > 32767.f ? 32767.f : v < -32767.f ? -32767.f : v < 0 ? v - .5f : v + .5f);
}

static void resample(const float *iq, unsigned int n) {
  static short out[2 * 2 * BLOCK];
  while (n) {
    unsigned int take = n > BLOCK ? BLOCK : n, made = 0;
    unsigned long long used;
    memcpy(hist + 2 * held, iq, take * 2 * sizeof(float));
    held += take; iq += 2 * take; n -= take;
    for (;; made++, frac_num += in_rate) {
      unsigned long long at = frac_num / out_rate;
      double ph = (double)(frac_num % out_rate) * PHASES / out_rate;
      int p = (int)ph, k;
      const float *x = hist + 2 * at, *a = coef[p], *b = coef[p + 1];
      float i = 0, q = 0, m = (float)(ph - p);
      if (at + TAPS > held) break;
      for (k = 0; k < TAPS; k++) {
        float c = a[k] + m * (b[k] - a[k]);
        i += c * x[2 * k];
        q += c * x[2 * k + 1];
      }
      out[2 * made] = to16(i);
      out[2 * made + 1] = to16(q);
    }
    used = frac_num / out_rate;                 /* keep what the next output still needs */
    if (used > held) used = held;
    memmove(hist, hist + 2 * used, (held - used) * 2 * sizeof(float));
    held -= (unsigned int)used;
    frac_num -= used * out_rate;
    put(out, made);
  }
}

static int on_samples(airspy_transfer *t) {
  lost_usb += t->dropped_samples;
  resample(t->samples, (unsigned int)t->sample_count);
  return 0;
}

static void print_list(void) {
  uint64_t sn[16];
  int i, n = airspy_list_devices(sn, 16);
  for (i = 0; i < n && i < 16; i++) printf("%016llX Airspy\n", (unsigned long long)sn[i]);
}

static int bad(const char *what, int e) {
  if (e == AIRSPY_SUCCESS) return 0;
  fprintf(stderr, NAME ": Failed to open the receiver: %s: %s\n", what, airspy_error_name((enum airspy_error)e));
  return 1;
}

/* opens, sets and starts the receiver; 0 when it runs */
static int start(uint32_t rate, uint32_t hz, double gain, int bias, const char *serial) {
  uint32_t n = 0, rates[32], i;
  char *end, text[32];
  uint64_t want = strtoull(serial, &end, 16);
  int e = AIRSPY_ERROR_NOT_FOUND, tries, step;
  if (*end) {
    fprintf(stderr, NAME ": No supported devices: %s is not an Airspy's serial number\n", serial);
    return 1;
  }
  for (tries = 0; tries < 10 && !quit; tries++) {        /* another program has perhaps only just let go */
    if ((e = *serial ? airspy_open_sn(&dev, want) : airspy_open(&dev)) == AIRSPY_SUCCESS) break;
    dev = NULL;
    usleep(500000);
  }
  if (!dev) return bad(*serial ? serial : "any Airspy", e == AIRSPY_SUCCESS ? AIRSPY_ERROR_NOT_FOUND : e);
  if (bad("its sample rates", airspy_get_samplerates(dev, &n, 0))) return 1;
  if (n > 32) n = 32;
  if (bad("its sample rates", airspy_get_samplerates(dev, rates, n))) return 1;
  for (i = 0; i < n; i++) if (rates[i] >= rate && (!in_rate || rates[i] < in_rate)) in_rate = rates[i];
  if (!in_rate) { fprintf(stderr, NAME ": Failed to open the receiver: no sample rate of %u or more\n", rate); return 1; }
  out_rate = rate;
  make_filter();
  if (bad("sample type", airspy_set_sample_type(dev, AIRSPY_SAMPLE_FLOAT32_IQ)) ||
      bad("sample rate", airspy_set_samplerate(dev, in_rate)) || bad("bias tee", airspy_set_rf_bias(dev, (uint8_t)bias))) return 1;
  if (gain > 0) {
    step = (int)(gain / 49.6 * 21 + 0.5);
    if (step > 21) step = 21;
    if (bad("gain", airspy_set_linearity_gain(dev, (uint8_t)step))) return 1;
    snprintf(text, sizeof text, "gain step %d of 21", step);
  } else {
    if (bad("gain", airspy_set_lna_agc(dev, 1)) || bad("gain", airspy_set_mixer_agc(dev, 1)) || bad("gain", airspy_set_vga_gain(dev, 11))) return 1;
    snprintf(text, sizeof text, "automatic gain");
  }
  if (bad("stream", airspy_start_rx(dev, on_samples, NULL)) || bad("frequency", airspy_set_freq(dev, hz))) return 1;
  fprintf(stderr, NAME ": Airspy %s at %.6f MHz, %.4f MS/s made from %.1f, %s\n", serial, hz / 1e6, rate / 1e6, in_rate / 1e6, text);
  return 0;
}
static int running(void) { return airspy_is_streaming(dev) == AIRSPY_TRUE; }
static void stop(void) {
  if (!dev) return;
  airspy_stop_rx(dev);
  airspy_set_rf_bias(dev, 0);
  airspy_close(dev);
}

#elif defined MIRISDR
#define NAME "mirisdr_rx"
#include <mirisdr.h>

static mirisdr_dev_t *dev;
static pthread_t reader;
static int reading;
static volatile int ended;

static void on_samples(unsigned char *buf, uint32_t len, void *ctx) { (void)ctx; put((const short *)(const void *)buf, len / 4); }
static void *read_all(void *x) {
  (void)x;
  mirisdr_read_async(dev, on_samples, NULL, 0, 0);
  ended = 1;                                    /* it returns when stopped, or when the receiver is gone */
  return NULL;
}
/* the library's number of the nth MiriSDR, or -1: it lists some SDRplay receivers too, which need SDRplay's API */
static int nth(int n) {
  uint32_t i, all = mirisdr_get_device_count();
  for (i = 0; i < all; i++) {
    const char *name = mirisdr_get_device_name(i);
    if (strcasestr(name ? name : "", "sdrplay")) continue;
    if (--n == 0) return (int)i;
  }
  return -1;
}
static void print_list(void) {
  int n;
  for (n = 1; nth(n) >= 0; n++) {
    if (n > 1) printf("MSi2500.%d %s\n", n, mirisdr_get_device_name((uint32_t)nth(n)));
    else printf("MSi2500 %s\n", mirisdr_get_device_name((uint32_t)nth(n)));
  }
}
static int start(uint32_t rate, uint32_t hz, double gain, int bias, const char *serial) {
  const char *dot = strrchr(serial, '.');
  int tries, n = nth(dot ? atoi(dot + 1) : 1), db = gain > 0 ? (int)(gain + 82 - 49.6 + 0.5) : 60;
  if (n < 0) {
    fprintf(stderr, NAME ": No supported devices: %s is not on USB\n", *serial ? serial : "a MiriSDR");
    return 1;
  }
  for (tries = 0; tries < 10 && !quit; tries++) {
    if (mirisdr_open(&dev, (uint32_t)n) == 0 && dev) break;
    dev = NULL;
    usleep(500000);
  }
  if (!dev) { fprintf(stderr, NAME ": Failed to open the receiver\n"); return 1; }
  if (db > 82) db = 82;
  if (mirisdr_set_if_freq(dev, 0) < 0 || mirisdr_set_bandwidth(dev, 1536000) < 0 || mirisdr_set_sample_rate(dev, rate) < 0 ||
      mirisdr_set_center_freq(dev, hz) < 0 || mirisdr_set_bias(dev, bias) < 0 || mirisdr_set_tuner_gain(dev, db) < 0 ||
      pthread_create(&reader, NULL, read_all, NULL)) {
    fprintf(stderr, NAME ": Failed to open the receiver's settings\n");
    return 1;
  }
  reading = 1;
  fprintf(stderr, NAME ": %s at %.6f MHz, %.4f MS/s, tuner gain %d dB\n", *serial ? serial : "MSi2500", hz / 1e6, rate / 1e6, mirisdr_get_tuner_gain(dev));
  return 0;
}
static int running(void) { return !ended; }
static void stop(void) {
  if (!dev) return;
  if (reading) {
    while (!ended) { mirisdr_cancel_async(dev); usleep(100000); }     /* (asked again: it may not have begun yet) */
    pthread_join(reader, NULL);
  }
  mirisdr_set_bias(dev, 0);
  mirisdr_close(dev);
}
#else
#error "build with -DAIRSPY or -DMIRISDR"
#endif

int main(int argc, char **argv) {
  double rate = 0, hz = 0, gain = 40, ppm = 0;
  unsigned long long want = 0, sent = 0;
  const char *serial = "";
  int list = 0, bias = 0, c, rc = 0;
  struct sigaction sa;
  time_t last_data;

  while ((c = getopt(argc, argv, "ls:f:g:p:n:S:d:a:T")) != -1)
    switch (c) {
      case 'l': list = 1; break;
      case 's': rate = atof(optarg); break;
      case 'f': hz = atof(optarg); break;
      case 'g': gain = atof(optarg); break;
      case 'p': ppm = atof(optarg); break;
      case 'n': want = strtoull(optarg, NULL, 10); break;
      case 'S': serial = optarg; break;
      case 'd': case 'a': break;
      case 'T': bias = 1; break;
      default: return 2;
    }
  if (list) { print_list(); return 0; }
  if (rate < 2e6 || rate > 6e6 || hz < 24e6 || hz > 1.75e9) {
    fprintf(stderr, "usage: " NAME " -l | -s RATE (2-6 MS/s) -f HZ [-g dB] [-p ppm] [-n samples] [-S serial] [-T] -\n");
    return 2;
  }
  memset(&sa, 0, sizeof sa);
  sa.sa_handler = on_signal;
  sigaction(SIGTERM, &sa, NULL);
  sigaction(SIGINT, &sa, NULL);
  signal(SIGPIPE, SIG_IGN);
  ring = malloc((size_t)RING * 2 * sizeof *ring);
  if (!ring) { fprintf(stderr, NAME ": not enough memory\n"); return 1; }
  if (start((uint32_t)(rate + 0.5), (uint32_t)(hz / (1 + ppm * 1e-6) + 0.5), gain, bias, serial)) { stop(); return 1; }

  last_data = time(NULL);
  while (!quit && (!want || sent < want)) {
    unsigned long long have, at;
    pthread_mutex_lock(&mu);
    if (head == tail) {
      struct timespec ts;
      clock_gettime(CLOCK_REALTIME, &ts);
      ts.tv_nsec += 200000000L;
      if (ts.tv_nsec >= 1000000000L) { ts.tv_nsec -= 1000000000L; ts.tv_sec++; }
      pthread_cond_timedwait(&more, &mu, &ts);
    }
    have = head - tail;
    at = tail % RING;
    pthread_mutex_unlock(&mu);
    if (!have) {
      if (!running()) { fprintf(stderr, NAME ": the receiver is gone (LIBUSB_ERROR or unplugged)\n"); rc = 1; break; }
      if (time(NULL) - last_data > SILENT_S) { fprintf(stderr, NAME ": Short read, no samples for %d s\n", SILENT_S); rc = 1; break; }
      continue;
    }
    last_data = time(NULL);
    if (have > 65536) have = 65536;
    if (have > RING - at) have = RING - at;
    if (want && have > want - sent) have = want - sent;
    {
      const char *b = (const char *)(ring + 2 * at);
      size_t left = have * 4;
      while (left) {
        ssize_t w = write(1, b, left);
        if (w < 0 && errno == EINTR && !quit) continue;
        if (w <= 0) { quit = 1; break; }
        b += w;
        left -= (size_t)w;
      }
    }
    sent += have;
    pthread_mutex_lock(&mu);
    tail += have;
    pthread_mutex_unlock(&mu);
  }
  stop();
  if (lost_usb || lost_ring) fprintf(stderr, NAME ": %llu samples lost on USB, %llu because this computer was too slow\n", lost_usb, lost_ring);
  return rc;
}
