#!/usr/bin/env bash
# Builds WLED 0.15.0 + AudioReactive + Pixel Fox effects for a classic
# ESP32 (ESP-WROOM-32). Output: firmware/out/pixelfox-wled-<ver>-esp32.bin
# (OTA update file for WLED: Config > Security & Updates > Manual OTA).
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
VER="${1:-dev}"
WLED_TAG="v0.15.0"
WORK="$HERE/.build"
rm -rf "$WORK" && mkdir -p "$WORK" "$HERE/out"
git clone -q --depth 1 -b "$WLED_TAG" https://github.com/wled/WLED.git "$WORK/WLED"
cd "$WORK/WLED"
mkdir -p usermods/pixelfox
cp "$HERE"/usermod_pixelfox/*.h usermods/pixelfox/
# Register the usermod (WLED 0.15 lists usermods in usermods_list.cpp).
python3 - <<'PY'
p = 'wled00/usermods_list.cpp'
s = open(p).read()
s = s.replace('void registerUsermods()',
  '#ifdef USERMOD_PIXELFOX\n#include "../usermods/pixelfox/usermod_pixelfox.h"\n#endif\n\nvoid registerUsermods()', 1)
i = s.rindex('}')
s = s[:i] + '  #ifdef USERMOD_PIXELFOX\n  UsermodManager::add(new PixelFoxUsermod());\n  #endif\n' + s[i:]
open(p, 'w').write(s)
PY
cat > platformio_override.ini <<INI
[platformio]
default_envs = pixelfox_esp32

[env:pixelfox_esp32]
extends = env:esp32dev
build_flags = \${env:esp32dev.build_flags} -D USERMOD_PIXELFOX -D UM_AUDIOREACTIVE_ENABLE -D I2S_SDPIN=32 -D I2S_WSPIN=25 -D I2S_CKPIN=33
INI
npm ci --silent
pio run -e pixelfox_esp32
# Make sure our effects really are inside.
grep -c "PF Auto show" .pio/build/pixelfox_esp32/firmware.bin >/dev/null || { echo "Pixel Fox usermod missing from the build"; exit 1; }
echo "Pixel Fox effects found in firmware.bin"
cp .pio/build/pixelfox_esp32/firmware.bin "$HERE/out/pixelfox-wled-$VER-esp32.bin"
ls -la "$HERE/out"
