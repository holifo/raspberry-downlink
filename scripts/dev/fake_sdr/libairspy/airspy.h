/* A stand-in for libairspy's header with what sdr_rx.c uses, for test_sdr_rx.sh (fake_api.c). */
#ifndef FAKE_AIRSPY_H
#define FAKE_AIRSPY_H
#include <stdint.h>
enum airspy_error { AIRSPY_SUCCESS = 0, AIRSPY_TRUE = 1, AIRSPY_ERROR_NOT_FOUND = -5, AIRSPY_ERROR_BUSY = -6 };
enum airspy_sample_type { AIRSPY_SAMPLE_FLOAT32_IQ = 0 };
struct airspy_device { uint64_t serial; };
typedef struct {
  struct airspy_device *device;
  void *ctx, *samples;
  int sample_count;
  uint64_t dropped_samples;
  enum airspy_sample_type sample_type;
} airspy_transfer;
typedef int (*airspy_sample_block_cb_fn)(airspy_transfer *);
int airspy_list_devices(uint64_t *serials, int count);
int airspy_open_sn(struct airspy_device **d, uint64_t serial);
int airspy_open(struct airspy_device **d);
int airspy_close(struct airspy_device *d);
int airspy_get_samplerates(struct airspy_device *d, uint32_t *buffer, const uint32_t len);
int airspy_set_samplerate(struct airspy_device *d, uint32_t rate);
int airspy_set_sample_type(struct airspy_device *d, enum airspy_sample_type t);
int airspy_start_rx(struct airspy_device *d, airspy_sample_block_cb_fn cb, void *ctx);
int airspy_stop_rx(struct airspy_device *d);
int airspy_is_streaming(struct airspy_device *d);
int airspy_set_freq(struct airspy_device *d, const uint32_t hz);
int airspy_set_linearity_gain(struct airspy_device *d, uint8_t v);
int airspy_set_vga_gain(struct airspy_device *d, uint8_t v);
int airspy_set_lna_agc(struct airspy_device *d, uint8_t v);
int airspy_set_mixer_agc(struct airspy_device *d, uint8_t v);
int airspy_set_rf_bias(struct airspy_device *d, uint8_t v);
const char *airspy_error_name(enum airspy_error e);
#endif
