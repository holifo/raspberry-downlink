/* A stand-in for libmirisdr's header with what sdr_rx.c uses, for test_sdr_rx.sh (fake_api.c). */
#ifndef FAKE_MIRISDR_H
#define FAKE_MIRISDR_H
#include <stdint.h>
typedef struct mirisdr_dev mirisdr_dev_t;
typedef void (*mirisdr_read_async_cb_t)(unsigned char *buf, uint32_t len, void *ctx);
uint32_t mirisdr_get_device_count(void);
const char *mirisdr_get_device_name(uint32_t index);
int mirisdr_open(mirisdr_dev_t **p, uint32_t index);
int mirisdr_close(mirisdr_dev_t *p);
int mirisdr_read_async(mirisdr_dev_t *p, mirisdr_read_async_cb_t cb, void *ctx, uint32_t num, uint32_t len);
int mirisdr_cancel_async(mirisdr_dev_t *p);
int mirisdr_set_sample_rate(mirisdr_dev_t *p, uint32_t rate);
int mirisdr_set_center_freq(mirisdr_dev_t *p, uint32_t freq);
int mirisdr_set_if_freq(mirisdr_dev_t *p, uint32_t freq);
int mirisdr_set_bandwidth(mirisdr_dev_t *p, uint32_t bw);
int mirisdr_set_tuner_gain(mirisdr_dev_t *p, int gain);
int mirisdr_get_tuner_gain(mirisdr_dev_t *p);
int mirisdr_set_bias(mirisdr_dev_t *p, int bias);
#endif
