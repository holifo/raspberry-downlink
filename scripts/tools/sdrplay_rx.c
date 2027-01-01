/*
 * sdrplay_rx: samples of an SDRplay RSP on stdout, for receive_sat.sh (v1.25.0), with rtl_sdr's options.
 * The install builds it as /usr/local/bin/rd1-sdrplay-rx against SDRplay's API (version 3), which comes
 * from sdrplay.com and talks to the receiver through its own service (sdrplay).
 *
 *   rd1-sdrplay-rx -l                       the receivers the service lists: "<serial> <model>" a line
 *   rd1-sdrplay-rx -s RATE -f HZ [-g DB] [-p PPM] [-n SAMPLES] [-S SERIAL] [-d N] [-a A|B|C] [-T] -
 *
 * Output: signed 16-bit I and Q, interleaved (full scale 32767).
 *   -g  0 = automatic; else 1-49.6, the more the louder, as on an RTL-SDR: 49.6 is the receiver's most
 *       gain. Lower values take it back in the IF first (to 59 dB of reduction), then in the LNA.
 *       When the receiver says its converter is overloaded, the gain goes down by itself.
 *   -p  how far its crystal is off, in ppm (> 0: it runs fast), like rtl_sdr's
 *   -S  the serial number; with a single receiver listed, that one is used whatever -S says (not every
 *       model tells USB its serial, so the station may only know it as "RSP1A")
 *   -d  the station's number for it: not used here, other scripts find this process by it
 *   -a  the antenna socket: A or B (RSP2), A, B or C (RSPdx), tuner A or B (RSPduo)
 *   -T  the bias tee on (all but the RSP1; on the RSPduo on tuner B, on the RSPdx on socket B)
 * It ends with an error when the receiver goes away or sends nothing for 10 s.
 */
#define _GNU_SOURCE
#include <errno.h>
#include <pthread.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#include <sdrplay_api.h>

#define RING (1u << 24)         /* samples: 7 s at 2.38 MS/s, 64 MB */
#define SILENT_S 10

static short *ring;
static volatile unsigned long long head, tail;      /* samples in, samples out */
static unsigned long long lost_ring, lost_usb;
static unsigned int expect;
static int have_expect;
static pthread_mutex_t mu = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t more = PTHREAD_COND_INITIALIZER;
static volatile sig_atomic_t quit;
static volatile int gone, overload;

static void on_signal(int s) { (void)s; quit = 1; }

static const char *model(unsigned char hw) {
  switch (hw) {
    case SDRPLAY_RSP1_ID: return "RSP1";
    case SDRPLAY_RSP1A_ID: return "RSP1A";
    case SDRPLAY_RSP2_ID: return "RSP2";
    case SDRPLAY_RSPduo_ID: return "RSPduo";
    case SDRPLAY_RSPdx_ID: return "RSPdx";
#ifdef SDRPLAY_RSP1B_ID
    case SDRPLAY_RSP1B_ID: return "RSP1B";
#endif
#ifdef SDRPLAY_RSPdxR2_ID
    case SDRPLAY_RSPdxR2_ID: return "RSPdx-R2";
#endif
  }
  return "RSP";
}
static int is_dx(unsigned char hw) {
#ifdef SDRPLAY_RSPdxR2_ID
  if (hw == SDRPLAY_RSPdxR2_ID) return 1;
#endif
  return hw == SDRPLAY_RSPdx_ID;
}
static int is_1a(unsigned char hw) {
#ifdef SDRPLAY_RSP1B_ID
  if (hw == SDRPLAY_RSP1B_ID) return 1;
#endif
  return hw == SDRPLAY_RSP1A_ID;
}
/* the weakest LNA state that exists on every band we use (145 and 435 MHz) */
static int lna_last(unsigned char hw) {
  if (hw == SDRPLAY_RSP1_ID) return 3;
  if (hw == SDRPLAY_RSP2_ID) return 5;
  return is_dx(hw) ? 18 : 8;
}

static void on_samples(short *xi, short *xq, sdrplay_api_StreamCbParamsT *p, unsigned int n, unsigned int reset, void *ctx) {
  unsigned int i, missing;
  (void)ctx;
  pthread_mutex_lock(&mu);
  if (have_expect && !reset && (missing = p->firstSampleNum - expect) < 20000000u) lost_usb += missing;
  expect = p->firstSampleNum + n;
  have_expect = 1;
  for (i = 0; i < n; i++) {
    if (head - tail >= RING) { lost_ring += n - i; break; }
    ring[2 * (head % RING)] = xi[i];
    ring[2 * (head % RING) + 1] = xq[i];
    head++;
  }
  pthread_cond_signal(&more);
  pthread_mutex_unlock(&mu);
}
static void no_samples(short *xi, short *xq, sdrplay_api_StreamCbParamsT *p, unsigned int n, unsigned int reset, void *ctx) {
  (void)xi; (void)xq; (void)p; (void)n; (void)reset; (void)ctx;
}
/* only notes what happened: the API is called from the main loop */
static void on_event(sdrplay_api_EventT id, sdrplay_api_TunerSelectT t, sdrplay_api_EventParamsT *p, void *ctx) {
  (void)t; (void)ctx;
  if (id == sdrplay_api_PowerOverloadChange)
    overload = p->powerOverloadParams.powerOverloadChangeType == sdrplay_api_Overload_Detected ? 1 : 2;
  else if (id == sdrplay_api_DeviceRemoved || id == sdrplay_api_DeviceFailure)
    gone = 1;
}

static int say(const char *what, sdrplay_api_ErrT e) {
  fprintf(stderr, "sdrplay_rx: %s: %s\n", what, sdrplay_api_GetErrorString(e));
  return 1;
}

/* the receivers, asked again for about 10 s while the service lists none (it has just started, or
 * another program has only just let go); returns with the API locked when there is one */
static unsigned int find(sdrplay_api_DeviceT *devs, int tries) {
  unsigned int n = 0;
  for (; tries > 0 && !quit; tries--) {
    sdrplay_api_LockDeviceApi();
    n = 0;
    if (sdrplay_api_GetDevices(devs, &n, SDRPLAY_MAX_DEVICES) == sdrplay_api_Success && n > 0) return n;
    sdrplay_api_UnlockDeviceApi();
    if (tries > 1) usleep(500000);
  }
  return 0;
}

static void set_gain(sdrplay_api_RxChannelParamsT *ch, double g, unsigned char hw) {
  double r = 49.6 - g;                           /* dB below the most gain */
  int gr, lna = 0;
  if (r < 0) r = 0;
  gr = 20 + (int)(r + 0.5);
  if (gr > 59) { lna = 1 + (gr - 60) / 6; gr = 59; }
  if (lna > lna_last(hw)) lna = lna_last(hw);
  ch->tunerParams.gain.gRdB = gr;
  ch->tunerParams.gain.LNAstate = (unsigned char)lna;
}

int main(int argc, char **argv) {
  double rate = 0, hz = 0, gain = 40, ppm = 0;
  unsigned long long want = 0, sent = 0;
  const char *serial = "";
  char ant = 'A';
  int list = 0, bias = 0, c, rc = 0, open_dev = 0, steps = 0;
  unsigned int n, i, pick = 0;
  sdrplay_api_DeviceT devs[SDRPLAY_MAX_DEVICES], dev;
  sdrplay_api_DeviceParamsT *par = NULL;
  sdrplay_api_RxChannelParamsT *ch;
  sdrplay_api_CallbackFnsT cb = { on_samples, no_samples, on_event };
  sdrplay_api_ErrT e;
  struct sigaction sa;
  time_t last_data, last_step = 0;

  while ((c = getopt(argc, argv, "ls:f:g:p:n:S:d:a:T")) != -1)
    switch (c) {
      case 'l': list = 1; break;
      case 's': rate = atof(optarg); break;
      case 'f': hz = atof(optarg); break;
      case 'g': gain = atof(optarg); break;
      case 'p': ppm = atof(optarg); break;
      case 'n': want = strtoull(optarg, NULL, 10); break;
      case 'S': serial = optarg; break;
      case 'd': break;
      case 'a': ant = optarg[0] & ~0x20; break;
      case 'T': bias = 1; break;
      default: return 2;
    }
  if (!list && (rate < 2e6 || rate > 10e6 || hz < 1e3 || hz > 2e9)) {
    fprintf(stderr, "usage: sdrplay_rx -l | -s RATE (2-10 MS/s) -f HZ [-g dB] [-p ppm] [-n samples] [-S serial] [-a A|B|C] [-T] -\n");
    return 2;
  }
  memset(&sa, 0, sizeof sa);
  sa.sa_handler = on_signal;
  sigaction(SIGTERM, &sa, NULL);
  sigaction(SIGINT, &sa, NULL);
  signal(SIGPIPE, SIG_IGN);

  if ((e = sdrplay_api_Open()) != sdrplay_api_Success)
    return say("SDRplay's service does not answer (systemctl status sdrplay)", e);
  n = find(devs, list ? 4 : 20);
  if (!n) {
    if (!list) fprintf(stderr, "sdrplay_rx: No supported devices: SDRplay's service lists no free receiver\n");
    sdrplay_api_Close();
    return 1;
  }
  if (list) {
    for (i = 0; i < n; i++) printf("%s %s\n", devs[i].SerNo, model(devs[i].hwVer));
    sdrplay_api_UnlockDeviceApi();
    sdrplay_api_Close();
    return 0;
  }
  for (i = 0; i < n; i++)
    if (*serial && !strcasecmp(devs[i].SerNo, serial)) break;
  if (i < n) pick = i;
  else if (n > 1 && *serial) {                   /* "RSP1A", "RSP1A.2": the model's first, second, … */
    size_t len = strcspn(serial, ".");
    int nth = serial[len] ? atoi(serial + len + 1) : 1;
    for (i = 0; i < n; i++)
      if (strlen(model(devs[i].hwVer)) == len && !strncasecmp(model(devs[i].hwVer), serial, len) && --nth == 0) break;
    if (i == n) {
      fprintf(stderr, "sdrplay_rx: No supported devices: receiver %s is not free (%u others are)\n", serial, n);
      sdrplay_api_UnlockDeviceApi();
      sdrplay_api_Close();
      return 1;
    }
    pick = i;
  }
  dev = devs[pick];
  if (dev.hwVer == SDRPLAY_RSPduo_ID) {          /* one tuner, at any rate */
    dev.tuner = ant == 'B' ? sdrplay_api_Tuner_B : sdrplay_api_Tuner_A;
    dev.rspDuoMode = sdrplay_api_RspDuoMode_Single_Tuner;
  }
  e = sdrplay_api_SelectDevice(&dev);
  sdrplay_api_UnlockDeviceApi();
  if (e != sdrplay_api_Success) { say("Failed to open the receiver", e); sdrplay_api_Close(); return 1; }
  open_dev = 1;
  sdrplay_api_DebugEnable(dev.dev, sdrplay_api_DbgLvl_Disable);
  if ((e = sdrplay_api_GetDeviceParams(dev.dev, &par)) != sdrplay_api_Success || !par || !par->devParams) {
    rc = say("Failed to open the receiver's settings", e);
    goto out;
  }
  ch = dev.hwVer == SDRPLAY_RSPduo_ID && dev.tuner == sdrplay_api_Tuner_B ? par->rxChannelB : par->rxChannelA;
  par->devParams->fsFreq.fsHz = rate;
  ch->tunerParams.rfFreq.rfHz = hz / (1 + ppm * 1e-6);
  ch->tunerParams.ifType = sdrplay_api_IF_Zero;
  ch->tunerParams.bwType = rate < 5e6 ? sdrplay_api_BW_1_536 : sdrplay_api_BW_5_000;
  ch->tunerParams.dcOffsetTuner.dcCal = 4;
  ch->tunerParams.dcOffsetTuner.speedUp = 0;
  ch->tunerParams.dcOffsetTuner.trackTime = 63;
  ch->ctrlParams.dcOffset.DCenable = 1;
  ch->ctrlParams.dcOffset.IQenable = 1;
  if (gain > 0) {
    ch->ctrlParams.agc.enable = sdrplay_api_AGC_DISABLE;
    set_gain(ch, gain, dev.hwVer);
  } else {
    ch->ctrlParams.agc.enable = sdrplay_api_AGC_50HZ;
    ch->ctrlParams.agc.setPoint_dBfs = -30;
    ch->tunerParams.gain.gRdB = 40;
    ch->tunerParams.gain.LNAstate = 1;
  }
  if (is_dx(dev.hwVer)) {
    par->devParams->rspDxParams.antennaSel = ant == 'B' ? sdrplay_api_RspDx_ANTENNA_B
                                             : ant == 'C' ? sdrplay_api_RspDx_ANTENNA_C : sdrplay_api_RspDx_ANTENNA_A;
    par->devParams->rspDxParams.biasTEnable = bias;
  } else if (dev.hwVer == SDRPLAY_RSP2_ID) {
    ch->rsp2TunerParams.antennaSel = ant == 'B' ? sdrplay_api_Rsp2_ANTENNA_B : sdrplay_api_Rsp2_ANTENNA_A;
    ch->rsp2TunerParams.amPortSel = sdrplay_api_Rsp2_AMPORT_2;
    ch->rsp2TunerParams.biasTEnable = bias;
  } else if (dev.hwVer == SDRPLAY_RSPduo_ID) {
    ch->rspDuoTunerParams.tuner1AmPortSel = sdrplay_api_RspDuo_AMPORT_2;
    ch->rspDuoTunerParams.biasTEnable = bias;
  } else if (is_1a(dev.hwVer)) {
    ch->rsp1aTunerParams.biasTEnable = bias;
  } else if (bias) {
    fprintf(stderr, "sdrplay_rx: this receiver (%s) has no bias tee\n", model(dev.hwVer));
  }

  ring = malloc((size_t)RING * 2 * sizeof *ring);
  if (!ring) { fprintf(stderr, "sdrplay_rx: not enough memory\n"); rc = 1; goto out; }
  if ((e = sdrplay_api_Init(dev.dev, &cb, NULL)) != sdrplay_api_Success) {
    rc = say("Failed to open the receiver's stream", e);
    goto out;
  }
  fprintf(stderr, "sdrplay_rx: %s %s at %.6f MHz, %.4f MS/s, ", model(dev.hwVer), dev.SerNo, hz / 1e6, rate / 1e6);
  if (gain > 0) fprintf(stderr, "LNA state %d, %d dB taken back in the IF\n", ch->tunerParams.gain.LNAstate, ch->tunerParams.gain.gRdB);
  else fprintf(stderr, "automatic gain\n");

  last_data = time(NULL);
  while (!quit && (!want || sent < want)) {
    unsigned long long have, at;
    if (overload) {
      int o = overload;
      overload = 0;
      sdrplay_api_Update(dev.dev, dev.tuner, sdrplay_api_Update_Ctrl_OverloadMsgAck, sdrplay_api_Update_Ext1_None);
      if (o == 1 && gain > 0 && time(NULL) != last_step) {
        sdrplay_api_GainT *t = &ch->tunerParams.gain;
        int was = t->gRdB + t->LNAstate;
        if (t->gRdB < 50) t->gRdB = t->gRdB + 6 > 50 ? 50 : t->gRdB + 6;
        else if (t->LNAstate < lna_last(dev.hwVer)) t->LNAstate++;
        if (t->gRdB + t->LNAstate != was &&
            sdrplay_api_Update(dev.dev, dev.tuner, sdrplay_api_Update_Tuner_Gr, sdrplay_api_Update_Ext1_None) == sdrplay_api_Success)
          steps++;
        last_step = time(NULL);
      }
    }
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
      if (gone) { fprintf(stderr, "sdrplay_rx: the receiver is gone (LIBUSB_ERROR or unplugged)\n"); rc = 1; break; }
      if (time(NULL) - last_data > SILENT_S) { fprintf(stderr, "sdrplay_rx: Short read, no samples for %d s\n", SILENT_S); rc = 1; break; }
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
        b += w; left -= w;
      }
    }
    sent += have;
    pthread_mutex_lock(&mu);
    tail += have;
    pthread_mutex_unlock(&mu);
  }
  sdrplay_api_Uninit(dev.dev);
  if (steps) fprintf(stderr, "sdrplay_rx: overloaded, so the gain went down %d time(s): LNA state %d, %d dB in the IF. A lower gain setting avoids it\n",
                     steps, ch->tunerParams.gain.LNAstate, ch->tunerParams.gain.gRdB);
  if (lost_usb || lost_ring) fprintf(stderr, "sdrplay_rx: %llu samples lost on USB, %llu because this computer was too slow\n", lost_usb, lost_ring);
out:
  if (open_dev) {
    sdrplay_api_LockDeviceApi();
    sdrplay_api_ReleaseDevice(&dev);
    sdrplay_api_UnlockDeviceApi();
  }
  sdrplay_api_Close();
  return rc;
}
