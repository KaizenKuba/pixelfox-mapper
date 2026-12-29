#!/usr/bin/env bash
# Builds WLED 16.0.1 + AudioReactive + Pixel Fox effects.
#
# Outputs in firmware/out/ (one pair per board):
#   pixelfox-wled-<ver>-esp32.bin       update file (WLED: Config > Security &
#                                       Updates > Manual OTA update)
#   pixelfox-wled-<ver>-esp32-usb.bin   whole flash image for an EMPTY board,
#                                       written at 0x0 over USB (Pixel Fox PC app
#                                       "Instalar en una placa nueva", or esptool)
#   ...-esp32s3.bin / ...-esp32s3-usb.bin  the same for ESP32-S3 (8 MB flash, PSRAM)
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
VER="${1:-dev}"
WLED_TAG="v16.0.1"
WORK="$HERE/.build"
rm -rf "$WORK" && mkdir -p "$WORK" "$HERE/out"
git clone -q --depth 1 -b "$WLED_TAG" https://github.com/wled/WLED.git "$WORK/WLED"
cd "$WORK/WLED"
mkdir -p usermods/pixelfox
cp "$HERE"/usermod_pixelfox/*.h "$HERE"/usermod_pixelfox/*.cpp "$HERE"/usermod_pixelfox/library.json usermods/pixelfox/

# The /pfmic page shows AudioReactive's raw microphone values, which are
# file-local in WLED 16. Hand them out with small functions at the end.
python3 - <<'PY'
p = 'usermods/audioreactive/audio_reactive.cpp'
s = open(p).read()
assert 'REGISTER_USERMOD(ar_module);' in s, 'AudioReactive changed: check the Pixel Fox hook'
for name in ('micDataReal', 'sampleAvg', 'multAgc', 'sampleAgc', 'useBandPassFilter'):
    assert f'static float    {name}' in s or f'static bool {name}' in s, name
s += '''
// Pixel Fox: read-only access for the /pfmic diagnostics page.
float pfAr_micDataReal() { return micDataReal; }
float pfAr_sampleAvg() { return sampleAvg; }
float pfAr_multAgc() { return multAgc; }
float pfAr_sampleAgc() { return sampleAgc; }
bool pfAr_bandPass() { return useBandPassFilter; }
'''
open(p, 'w').write(s)
PY

# ABL_MILLIAMPS_DEFAULT=0: a new board starts without the brightness limiter
# (WLED's 850 mA default made it very dim: Mamfred 28.12).
# No WLED watchdog (WLED_WATCHDOG_TIMEOUT stays 0): in WLED 16 a failed web
# OTA re-arms it on the network task and the board then resets, and repeated
# watchdog resets count as a boot loop that can wipe the settings. The
# usermod records crashes and power dips instead (pixelfox_health.h).
PF_FLAGS="-D USERMOD_PIXELFOX -D PF_AR_ACCESS -D UM_AUDIOREACTIVE_ENABLE -D ABL_MILLIAMPS_DEFAULT=0"
cat > platformio_override.ini <<INI
[platformio]
default_envs = pixelfox_esp32, pixelfox_esp32s3

; Classic ESP32 (ESP-WROOM-32 DevKit, 4 MB). Mic INMP441: SD 32, WS 15, SCK 14.
[env:pixelfox_esp32]
extends = env:esp32dev
custom_usermods = audioreactive pixelfox
build_flags = \${env:esp32dev.build_flags} $PF_FLAGS -D I2S_SDPIN=32 -D I2S_WSPIN=15 -D I2S_CKPIN=14

; ESP32-S3 DevKit (N8R8 / N16R8: 8 MB+ flash, octal PSRAM). GPIO 32 does not
; exist on the S3, so the mic defaults to SD 4, WS 5, SCK 6.
[env:pixelfox_esp32s3]
extends = env:esp32s3dev_8MB_opi
custom_usermods = audioreactive pixelfox
build_flags = \${env:esp32s3dev_8MB_opi.build_flags} $PF_FLAGS -D I2S_SDPIN=4 -D I2S_WSPIN=5 -D I2S_CKPIN=6
INI
npm ci --silent
pio run -e pixelfox_esp32 -e pixelfox_esp32s3

pick() {  # env chip bootloader-offset flash-mode flash-size suffix
  local env=$1 chip=$2 boot=$3 mode=$4 size=$5 suffix=$6
  local b=".pio/build/$env"
  grep -c "PF Auto show" "$b/firmware.bin" >/dev/null || { echo "Pixel Fox usermod missing from $env"; exit 1; }
  local app0
  app0=$(find ~/.platformio/packages -path '*tools/partitions/boot_app0.bin' | head -1)
  [ -n "$app0" ] || { echo "boot_app0.bin not found"; exit 1; }
  cp "$b/firmware.bin" "$HERE/out/pixelfox-wled-$VER-$suffix.bin"
  python3 -m esptool --chip "$chip" merge_bin -o "$HERE/out/pixelfox-wled-$VER-$suffix-usb.bin" \
    --flash_mode "$mode" --flash_size "$size" \
    "$boot" "$b/bootloader.bin" 0x8000 "$b/partitions.bin" 0xe000 "$app0" 0x10000 "$b/firmware.bin"
}
pick pixelfox_esp32 esp32 0x1000 keep 4MB esp32
pick pixelfox_esp32s3 esp32s3 0x0 keep 8MB esp32s3
echo "Pixel Fox effects found in both builds"
ls -la "$HERE/out"
