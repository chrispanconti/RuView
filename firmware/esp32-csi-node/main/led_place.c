#include "led_place.h"
#include <math.h>

#ifndef M_PI
#define M_PI 3.14159265358979323846
#endif

led_place_grade_t led_place_grade(const led_place_input_t *in, const led_place_thresholds_t *th)
{
    if (!in->associated) return LED_PLACE_UNASSOCIATED;
    if (in->pkt_per_sec < th->pps_poor || in->rssi_dbm < th->rssi_weak_dbm) return LED_PLACE_POOR;
    if (in->rssi_dbm > th->rssi_too_close_dbm) return LED_PLACE_TOO_CLOSE;
    if (in->rssi_dbm >= th->rssi_good_min_dbm && in->pkt_per_sec >= th->pps_min) return LED_PLACE_GOOD;
    return LED_PLACE_MARGINAL;
}

/* Same values as the identity palette (main.c IDENTIFY_RGB) so the eye learns one
 * set of colours; the PATTERN tells the mode apart (count blink / breathing / flicker). */
static const uint8_t PLACE_RGB[5][3] = {
    {210, 110,   0},   /* UNASSOCIATED amber */
    {200,   0,   0},   /* POOR red */
    {  0,  70, 230},   /* TOO_CLOSE blue */
    {  0, 160, 170},   /* MARGINAL cyan */
    {  0, 170,   0},   /* GOOD green */
};

void led_place_rgb(led_place_grade_t g, float brightness, bool blink_on, uint8_t rgb[3])
{
    if (g == LED_PLACE_UNASSOCIATED) {
        for (int i = 0; i < 3; i++) rgb[i] = blink_on ? PLACE_RGB[0][i] : 0;
        return;
    }
    if (g < 0 || g > LED_PLACE_GOOD) g = LED_PLACE_POOR;   /* unknown grade: show the alarm colour */
    if (brightness < 0.0f) brightness = 0.0f;
    if (brightness > 1.0f) brightness = 1.0f;
    for (int i = 0; i < 3; i++) rgb[i] = (uint8_t)((float)PLACE_RGB[g][i] * brightness + 0.5f);
}

float led_place_breath(uint32_t t_ms)
{
    const float phase = (float)(t_ms % 1000u) / 1000.0f;
    return 0.35f + 0.65f * (0.5f + 0.5f * sinf(2.0f * (float)M_PI * phase));
}

const char *led_place_grade_name(led_place_grade_t g)
{
    static const char *const names[5] = { "UNASSOCIATED", "POOR", "TOO_CLOSE", "MARGINAL", "GOOD" };
    return (g >= 0 && g <= LED_PLACE_GOOD) ? names[g] : "?";
}
