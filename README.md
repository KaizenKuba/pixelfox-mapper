# Pixel Fox Mapper

Camera LED mapping for WLED signs. Phase 1: scan the sign with the phone,
build a 2D `ledmap.json`, send it to stock WLED on the ESP32.

One codebase (Flutter / Dart) for Android, iPhone and Windows. The ESP32
runs unmodified WLED 0.14 / 0.15 (C++), so we never fork the firmware.

```
core/   pure Dart: scan plan (Gray code), decoder, ledmap builder, DDP, simulator
app/    Flutter app (ES / EN): connect, scan, result, send map
```

## How the scan works

1. The app connects to WLED (`GET /json/info`, hotspot address `4.3.2.1`).
2. It sends light patterns over DDP (UDP 4048): dark, all on, then for every
   bit of the LED number a pattern and its inverse. 586 LEDs = 22 photos,
   4000 LEDs = 26 photos.
3. The phone camera (exposure and focus locked) grabs one frame per pattern.
   The Y plane of the camera stream is already a brightness image.
4. Every lit pixel reads its own Gray code, so LEDs whose glow touches still
   split cleanly. Same-code spots merge (WS2811 = 3 LEDs per pixel), weak
   copies are dropped as glass reflections.
5. Points go on a grid (step = 0.75 x typical LED spacing, max 16k cells)
   and become `ledmap.json` with `width` / `height`. The app uploads it
   (`POST /upload`), sets a W x H matrix (`POST /json/cfg`) and reboots WLED.

## Run

```
cd core && dart test                     # 13 tests incl. full fake scans
dart run bin/simulate.dart test/data/fox_map.json sim-out --noisy
cd ../app && flutter test && flutter run # phone, Windows, or -d chrome (demo only)
```

Builds: `flutter build apk --release`, `flutter build windows --release`.
`.github/workflows/build.yml` builds both on GitHub once the repo exists.

## Status

- Done: core + tests, simulator, app screens, demo scan in the app.
- To verify on real hardware: DDP live mode timing (`settle`), camera
  lock on Samsung A34, ledmap + matrix upload on WLED 0.15.
- Next (phase 1): scan in parts for big signs, chain split (fox / text),
  test pattern after upload, WLED flashing over USB.
