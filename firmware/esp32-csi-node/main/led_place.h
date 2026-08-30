/* led_place — PLACE-mode LED logic: grade a node's link to its transmitter and
 * pick the colour. Pure C (no ESP-IDF) so tests/host/test_led_place.c can run it.
 *
 * Why: the 40 Hz viz shows sensed motion, the boot blink shows identity; neither
 * tells the operator whether the node is PLACED well. For LED_PLACE_SECONDS after
 * the identity blink the LED breathes at 1 Hz in a placement colour:
 *   green  GOOD          rssi in [good_min, too_close] and pps >= pps_min
 *   cyan   MARGINAL      weaker rssi (down to rssi_weak) or pps in [pps_poor, pps_min)
 *   blue   TOO_CLOSE     rssi above too_close — nothing can get between node and transmitter
 *   red    POOR          rssi below rssi_weak, or pps below pps_poor (link poor, or
 *                        filter_mac no longer matches the transmitter)
 *   amber  UNASSOCIATED  4 Hz blink — no AP (also shown in SENSE mode)
 * Thresholds are passed in (Kconfig lives in main.c), never read here. */
#pragma once
#include <stdbool.h>
#include <stdint.h>

typedef struct {
    bool     associated;     /* esp_wifi_sta_get_ap_info() == ESP_OK */
    int8_t   rssi_dbm;       /* ap.rssi when associated; ignored otherwise */
    uint16_t pkt_per_sec;    /* csi_collector_get_pkt_yield_per_sec() */
} led_place_input_t;

typedef struct {
    int8_t   rssi_too_close_dbm;  /* above this = TOO_CLOSE  (default -45) */
    int8_t   rssi_good_min_dbm;   /* at/above this (and <= too_close) = GOOD  (default -62) */
    int8_t   rssi_weak_dbm;       /* below this = POOR  (default -70) */
    uint16_t pps_min;             /* at/above = full yield  (default 10) */
    uint16_t pps_poor;            /* below = POOR  (default 5) */
} led_place_thresholds_t;

typedef enum {
    LED_PLACE_UNASSOCIATED = 0,   /* amber, 4 Hz blink */
    LED_PLACE_POOR,               /* red */
    LED_PLACE_TOO_CLOSE,          /* blue */
    LED_PLACE_MARGINAL,           /* cyan */
    LED_PLACE_GOOD,               /* green */
} led_place_grade_t;

led_place_grade_t led_place_grade(const led_place_input_t *in, const led_place_thresholds_t *th);

/* rgb for a grade at brightness 0..1 (breathing); blink_on selects the ON half for UNASSOCIATED. */
void led_place_rgb(led_place_grade_t g, float brightness, bool blink_on, uint8_t rgb[3]);

/* 1 Hz breathing brightness for a time in ms: 0.35 + 0.65 * (0.5 + 0.5*sin(2π t)). Never dark. */
float led_place_breath(uint32_t t_ms);

const char *led_place_grade_name(led_place_grade_t g);
