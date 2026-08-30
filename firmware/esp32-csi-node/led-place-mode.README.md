# Onboard LED — what it tells you (firmware v0.8.5, 2026-08-30)

The ESP32-S3 node's single WS2812 (GPIO 48) speaks three languages, one after the other.
**The pattern says which mode you are looking at; the colour says the value.**

| When | Pattern | Meaning |
|---|---|---|
| 0–12 s after power-on | **counted blinks** in a fixed colour | **Identity**: 1 blink = N1 (red), 2 = N2 (green), 3 = N3 (blue) — which board is this? |
| next 60 s | **slow breathing** (1 Hz, never dark) | **PLACE**: is this node placed well relative to the transmitter? (table below) |
| afterwards | **40 Hz flicker**, colour purple → yellow | **SENSE**: the node's own motion reading (phase variance over its last 20 CSI frames) |
| any time | **fast amber blink** (4 Hz) | **No Wi-Fi association** — the node cannot see its network (hotspot off, wrong SSID, out of range). It keeps retrying by itself. |

## PLACE colours (breathing)

| Colour | Grade | What the node measured | What to do |
|---|---|---|---|
| **green** | GOOD | link RSSI −62…−45 dBm **and** ≥ 10 CSI packets/s | leave it there |
| **cyan** | MARGINAL | RSSI −70…−63 dBm, or 5–9 packets/s | move it a little closer to the transmitter, or clear the line of sight |
| **blue** | TOO_CLOSE | RSSI stronger than −45 dBm | move it away from the transmitter — a body cannot get between them at this distance |
| **red** | POOR | RSSI below −70 dBm, or fewer than 5 packets/s | no usable CSI: check that the transmitter's BSSID still matches the node's `filter_mac` (re-provision if the hotspot/router changed), then distance |
| **amber, fast blink** | UNASSOCIATED | no AP | check the network first, not the placement |

The RSSI is the node's own link to the access point it is associated with (`esp_wifi_sta_get_ap_info`);
the packets/s figure is the post-`filter_mac` CSI yield (`csi_collector_get_pkt_yield_per_sec`). Both are
sampled every 500 ms. Thresholds are Kconfig (`LED_PLACE_RSSI_TOO_CLOSE_DBM`, `LED_PLACE_RSSI_GOOD_MIN_DBM`,
`LED_PLACE_RSSI_WEAK_DBM`, `LED_PLACE_PPS_MIN`, `LED_PLACE_PPS_POOR`) and the duration is `LED_PLACE_SECONDS`.
Every 5 s the serial log prints the same verdict: `PLACE: GOOD rssi=-52 pps=13`.

## SENSE colour (40 Hz flicker) — read it honestly

The colour is the node's **own** `motion_energy` — the variance of the CSI phase over its last 20 frames —
mapped purple (steady) → teal → green → yellow (saturated) at a full scale of `LED_MOTION_FULLSCALE_MILLI`
(250 = 0.25). It is a **link-coherence** indicator as much as a motion indicator: a link whose phase
jumps between packets sits at yellow with nobody in the room (bright yellow reads as white). Purple =
coherent link. It does not mean "a person is moving" unless it changes when they do. The full scale was
NOT re-measured on 2026-08-30 (Task 0 Step 4 skipped); it is the floor value until the travel-router session.

## Reconnect behaviour (changed in v0.8.5)

Before v0.8.5 the node stopped trying to associate after 10 failed attempts (~25 s) — a hotspot blip
longer than that left it dead until a power cycle. Now the boot still proceeds without Wi-Fi after the
budget, but the node keeps reconnecting in the background at the driver's pace (~2.4 s), and the LED
blinks amber the whole time. Serial: `WiFi: retry budget spent — will keep reconnecting in the background`.

## Files

`main/led_place.c` / `.h` (pure grade + colour logic, host-tested by `tests/host/test_led_place.c`, 28
checks), `main/main.c` (link sampler, PLACE timer, handover identity → PLACE → viz, amber branch in the
viz, reconnect-forever), `main/Kconfig.projbuild` (menu "Onboard LED (ADR-183)"). Flashing never touches
NVS: `node_id`, SSID, password, `target_ip`, `filter_mac` survive.
