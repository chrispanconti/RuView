/* Host unit test for led_place — the PLACE-mode grade and colour logic.
 * Pure C: no ESP-IDF. Build + run: make -C tests/host test_led_place && ./test_led_place */
#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <string.h>
#include "led_place.h"

static int g_pass = 0, g_fail = 0;
#define CHECK(cond, msg) do { if (cond) g_pass++; else { g_fail++; printf("  FAIL: %s (line %d)\n", msg, __LINE__); } } while (0)

static led_place_thresholds_t th(void) {
    led_place_thresholds_t t = { .rssi_too_close_dbm = -45, .rssi_good_min_dbm = -62, .rssi_weak_dbm = -70, .pps_min = 10, .pps_poor = 5 };
    return t;
}
static led_place_thresholds_t g_th;
/* Grade one input — a local so the struct is an lvalue (C forbids &f()). */
static led_place_grade_t G(bool assoc, int rssi, unsigned pps) {
    led_place_input_t i = { .associated = assoc, .rssi_dbm = (int8_t)rssi, .pkt_per_sec = (uint16_t)pps };
    return led_place_grade(&i, &g_th);
}

int main(void) {
    led_place_thresholds_t t = th();
    g_th = t;
    printf("led_place grade:\n");
    CHECK(led_place_grade(&(led_place_input_t){0}, &t) == LED_PLACE_UNASSOCIATED, "not associated wins over everything");
    CHECK(G(false, -50, 20) == LED_PLACE_UNASSOCIATED, "not associated even with a good-looking rssi/pps");
    CHECK(G(true, -55, 13) == LED_PLACE_GOOD, "tonight's N2: -55 dBm, 13 pps = GOOD");
    CHECK(G(true, -62, 10) == LED_PLACE_GOOD, "GOOD edges are inclusive: -62 dBm, 10 pps");
    CHECK(G(true, -45, 13) == LED_PLACE_GOOD, "-45 dBm is still GOOD (too-close is strictly above)");
    CHECK(G(true, -44, 13) == LED_PLACE_TOO_CLOSE, "-44 dBm = TOO_CLOSE");
    CHECK(G(true, -30, 50) == LED_PLACE_TOO_CLOSE, "phone on the desk next to the node = TOO_CLOSE");
    CHECK(G(true, -63, 13) == LED_PLACE_MARGINAL, "-63 dBm = MARGINAL (below good_min, above weak)");
    CHECK(G(true, -70, 13) == LED_PLACE_MARGINAL, "-70 dBm is the last MARGINAL value");
    CHECK(G(true, -71, 13) == LED_PLACE_POOR, "-71 dBm = POOR");
    CHECK(G(true, -55, 7) == LED_PLACE_MARGINAL, "good rssi but 7 pps = MARGINAL");
    CHECK(G(true, -55, 4) == LED_PLACE_POOR, "4 pps = POOR (filter_mac mismatch looks like this)");
    CHECK(G(true, -55, 0) == LED_PLACE_POOR, "0 pps = POOR even at a perfect rssi");
    CHECK(G(true, -30, 0) == LED_PLACE_POOR, "POOR (no CSI) outranks TOO_CLOSE");

    printf("led_place rgb:\n");
    uint8_t c[3];
    led_place_rgb(LED_PLACE_GOOD, 1.0f, true, c);
    CHECK(c[0] == 0 && c[1] == 170 && c[2] == 0, "GOOD at full brightness is the identity green");
    led_place_rgb(LED_PLACE_GOOD, 0.5f, true, c);
    CHECK(c[0] == 0 && c[1] == 85 && c[2] == 0, "brightness scales linearly");
    led_place_rgb(LED_PLACE_TOO_CLOSE, 1.0f, true, c);
    CHECK(c[0] == 0 && c[1] == 70 && c[2] == 230, "TOO_CLOSE is blue");
    led_place_rgb(LED_PLACE_POOR, 1.0f, true, c);
    CHECK(c[0] == 200 && c[1] == 0 && c[2] == 0, "POOR is red");
    led_place_rgb(LED_PLACE_MARGINAL, 1.0f, true, c);
    CHECK(c[0] == 0 && c[1] == 160 && c[2] == 170, "MARGINAL is cyan");
    led_place_rgb(LED_PLACE_UNASSOCIATED, 1.0f, true, c);
    CHECK(c[0] == 210 && c[1] == 110 && c[2] == 0, "UNASSOCIATED on-phase is amber, ignores breathing");
    led_place_rgb(LED_PLACE_UNASSOCIATED, 1.0f, false, c);
    CHECK(c[0] == 0 && c[1] == 0 && c[2] == 0, "UNASSOCIATED off-phase is dark");
    led_place_rgb(LED_PLACE_GOOD, 2.0f, true, c);
    CHECK(c[1] == 170, "brightness above 1 is clamped");
    led_place_rgb(LED_PLACE_GOOD, -1.0f, true, c);
    CHECK(c[1] == 0, "brightness below 0 is clamped");

    printf("led_place breath:\n");
    CHECK(fabsf(led_place_breath(0) - 0.675f) < 0.01f, "t=0: mid brightness (sin 0)");
    CHECK(fabsf(led_place_breath(250) - 1.0f) < 0.01f, "t=250 ms: peak");
    CHECK(fabsf(led_place_breath(750) - 0.35f) < 0.01f, "t=750 ms: floor (never dark — steady, not a blink)");
    CHECK(fabsf(led_place_breath(1000) - led_place_breath(0)) < 0.001f, "1 Hz period");
    CHECK(strcmp(led_place_grade_name(LED_PLACE_GOOD), "GOOD") == 0 && strcmp(led_place_grade_name(LED_PLACE_UNASSOCIATED), "UNASSOCIATED") == 0, "grade names for the log");

    printf("\nled_place: %d passed, %d failed\n", g_pass, g_fail);
    return g_fail ? 1 : 0;
}
