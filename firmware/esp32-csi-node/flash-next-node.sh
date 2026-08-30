#!/usr/bin/env bash
# Flash the LED-identity firmware to whichever CSI node is plugged in right now.
#
#   bash ~/esp32-csi-node-build/flash-next-node.sh
#
# Reads the board's node_id out of NVS first (so it tells you which board is on
# the cable BEFORE touching it), flashes, reboots it, and reads the boot banner
# back to prove the identity blink is live. NVS lives at 0x9000 and no write
# range touches it, so node_id / SSID / password / target_ip all survive.
set -euo pipefail

BUILD="$HOME/esp32-csi-node-build"
PY="$HOME/.espressif/python_env/idf5.4_py3.14_env/bin/python"
READ_SERIAL="$HOME/esp32-csi-node-build/read_serial.py"

PORT="${1:-}"
if [ -z "$PORT" ]; then
  for p in /dev/cu.usbmodem* /dev/cu.usbserial* /dev/cu.wchusbserial*; do
    [ -e "$p" ] && { PORT="$p"; break; }
  done
fi
[ -n "$PORT" ] || { echo "No board on USB. Plug one in with a DATA cable and retry."; exit 1; }
echo "Port: $PORT"

echo
echo "== Which board is this? (reading NVS, read-only) =="
TMP_NVS="$(mktemp -t nvs).bin"
"$PY" -m esptool --chip esp32s3 -p "$PORT" --after no_reset read_flash 0x9000 0x6000 "$TMP_NVS" >/dev/null 2>&1
NODE_ID="$("$PY" - "$TMP_NVS" <<'EOF'
import sys
d = open(sys.argv[1], 'rb').read()
for i in range(0, len(d), 32):
    e = d[i:i+32]
    if e[8:24].rstrip(b'\x00') == b'node_id':
        print(e[24]); break
else:
    print('?')
EOF
)"
rm -f "$TMP_NVS"
echo "   -> this board is N${NODE_ID}  (it will blink ${NODE_ID}x after flashing)"

echo
echo "== Flashing =="
cd "$BUILD"
# shellcheck disable=SC1091
. "$HOME/esp/esp-idf/export.sh" >/dev/null 2>&1
python -m esptool --chip esp32s3 -p "$PORT" -b 460800 \
  --before default_reset --after hard_reset \
  write_flash --flash_mode dio --flash_size 8MB --flash_freq 80m \
  0x0    build/bootloader/bootloader.bin \
  0x8000 build/partition_table/partition-table.bin \
  0xf000 build/ota_data_initial.bin \
  0x20000 build/esp32-csi-node.bin 2>&1 | grep -E "Hash of data verified|Wrote |Hard resetting|error|Error" || true

echo
echo "== Verifying (rebooting and reading the banner) =="
sleep 2
NEWPORT=""
for _ in $(seq 1 10); do
  for p in /dev/cu.usbmodem*; do [ -e "$p" ] && { NEWPORT="$p"; break; }; done
  [ -n "$NEWPORT" ] && break
  sleep 1
done
"$PY" "$READ_SERIAL" "${NEWPORT:-$PORT}" 8 --reset 2>/dev/null \
  | grep -E "Node ID:|identity blink|SPI_FAST_FLASH_BOOT|rst:0x" || echo "(no banner captured — power-cycle the board and watch the LED instead)"

echo
echo "Done. Unplug this board, label it N${NODE_ID}, and plug in the next one."
