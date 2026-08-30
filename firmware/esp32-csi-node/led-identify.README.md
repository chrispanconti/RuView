# `led-identify.patch` — make each node's onboard LED say which node it is

**Status: BUILT AND FLASHED TO ALL THREE NODES on 2026-08-27.** Each board's boot
banner was read back as proof (`identity blink = N x, 12 s, GPIO 48`). NVS survived
every flash, so `node_id`, SSID, password and `target_ip` are unchanged.

| Node | MAC | Blink | Colour |
|---|---|---|---|
| N1 | `dc:da:0c:7b:dd:04` | 1x | red |
| N2 | `dc:da:0c:77:57:98` | 2x | green |
| N3 | (on USB at flash time) | 3x | blue |

Built with a native ESP-IDF v5.4 at `~/esp/esp-idf` (NOT Docker — this host is an
M1/8GB MacBook, see below). Build tree: `~/esp32-csi-node-build`. Re-flash any board
with `bash ~/esp32-csi-node-build/flash-next-node.sh`.

## Why

Every board has an onboard WS2812 on **GPIO 48**, and the shipped firmware (v0.8.4,
`release-devkitc-2026-08-21`) already drives it: `CONFIG_LED_GAMMA_VIZ` defaults `y`,
giving a 40 Hz gamma flicker whose colour is CSI motion (purple = still, yellow = moving).

That is **identical on all three nodes** — it shows motion, never identity. There is no
downlink that can address a running node's LED either: the node sends UDP one way, and its
only inbound surface is the OTA server (`GET /ota/status`, `POST /ota` on port 8032) which
takes firmware images, not commands.

## What the patch does

At boot, blink the LED **`node_id` times** in a per-node colour, pause ~1.2 s, repeat for
`CONFIG_LED_IDENTIFY_SECONDS` (default 12), then hand the LED to the normal 40 Hz viz.
Power-cycle a node to ask it which one it is.

| Node | Blinks | Colour |
|---|---|---|
| N1 | 1 | red |
| N2 | 2 | green |
| N3 | 3 | blue |

Blink **count** is the signal — countable across a room and safe for colour-blind viewers;
colour is a secondary cue. `node_id` comes from `csi_collector_get_node_id()` (the accessor
the header says to prefer, because `wifi_init_sta()` can clobber `g_nvs_config` — #232/#375/#390).
Two new Kconfig options under "Onboard LED (ADR-183)": `LED_IDENTIFY_BOOT` (default y) and
`LED_IDENTIFY_SECONDS` (default 12). Set `LED_IDENTIFY_BOOT=n` to get exactly today's behaviour.

## How it was verified before hardware

- `git apply --check` against this tree: applies cleanly.
- The blink function compiled on the host under `clang -Wall -Wextra -Werror` and driven at
  its real 25 ms tick: N1 → 1 blink/group, N2 → 2, N3 → 3; 1450 ms between groups; stops at
  exactly 12.00 s leaving the LED dark and starting the viz; with the viz compiled out it
  still stops dark. Harness: `identify_harness.c` in the 2026-08-27 session scratchpad.
- Then compiled for the ESP32-S3 and flashed to all three boards; every write region
  reported `Hash of data verified`, and the rebuilt `partition-table.bin` was `cmp`-identical
  to the shipped one, which is what keeps NVS at `0x9000` untouched.

## Apply, build, flash

```bash
cd "/Volumes/2TB USB-C DRIVE/Dev/projects/rf"
git apply -p1 --directory=firmware/esp32-csi-node firmware/esp32-csi-node/led-identify.patch

# Build (README: Docker is the only reliable method — start Docker Desktop first)
cd firmware/esp32-csi-node
MSYS_NO_PATHCONV=1 docker run --rm -v "$(pwd):/project" -w /project espressif/idf:v5.4 bash -c \
  "rm -rf build sdkconfig && \
   idf.py -DSDKCONFIG_DEFAULTS='sdkconfig.defaults;sdkconfig.defaults.devkitc' set-target esp32s3 && \
   idf.py -DSDKCONFIG_DEFAULTS='sdkconfig.defaults;sdkconfig.defaults.devkitc' build"

# Flash each board over USB (esptool venv already exists at rf/.venv-esptool)
bash release-devkitc-2026-08-21/flash-node.sh /dev/cu.usbmodemXXXX
```

Re-provision after flashing only if NVS was erased — `provision.py` keeps per-port state,
and `node_id` lives in NVS, so a plain `write_flash` of the app preserves it.

**The catch worth knowing:** flashing means plugging each board into USB one at a time, and
at that moment you already know which board is which. The LED's real value is afterwards, as
a permanent label you can read across a room — not for the first identification.

## Doing it without touching firmware (works today)

Power the mesh, open the Room Mapper against the CSI-tier server
(`http://localhost:8106/ui/setup.html`), and watch the **Live nodes** list — it renders
`N1 −58 dBm`, `N2 …`, `N3 …` with a `stale` marker after 8 s without frames. Unplug one
board: its row goes `stale` within 8 s and names the board in your hand. Repeat. Then put a
label on each board — that is the permanent fix, and it takes a minute.
