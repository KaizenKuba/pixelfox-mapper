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
5. Points go on a grid (step = 0.75 x typical LED spacing, max 1800 cells and 128 per side, because stock WLED reads ledmap.json into a 32 KB JSON buffer)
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

## Pixel Fox effects (v0.3)

`core/lib/src/effects.dart` draws effects on the real shape of the sign.
The layout is cut into parts (each letter, each fox polygon) where the
strip jumps between them. Effects: Sweep, Fire, Shape chase, Ripples and
Auto show (all of them with cross-fades). The app shows a live preview
and streams the frames to WLED over DDP (~30 fps), so they play while
the app is open. Next step: the same effects inside our own WLED build,
so the sign plays them on its own.

## v0.4 fixes (first real-sign test, 190 LEDs, WLED 0.15)

- Live pixels (scan + Pixel Fox effects) now ignore the board's ledmap:
  the app turns off WLED's "Respect LED maps" (`if.live.rlm=false`).
  With it on, DDP pixel N landed on grid cell N, so effects showed
  nothing and a re-scan found only ~10 LEDs.
- Camera stays upright during the scan (portrait), and frames are turned
  by the sensor orientation, so the map is no longer sideways.
- "Delete map from sign": uploads an empty ledmap.json, switches 2D off
  and reboots. No reflash needed.

## Status

- Done: core + tests, simulator, app screens, demo scan in the app,
  WLED effects screen, Pixel Fox effects (preview + live DDP).
- To verify on real hardware: DDP live mode timing (`settle`), camera
  lock on Samsung A34, ledmap + matrix upload on WLED 0.15.
- Next (phase 1): scan in parts for big signs, chain split (fox / text),
  test pattern after upload, WLED flashing over USB.

## Firmware: Pixel Fox effects on the ESP32 (v0.5)

`firmware/` builds stock **WLED 0.15.0 + AudioReactive + the Pixel Fox
usermod** for a classic ESP32. The sign then plays the effects on its own,
without the phone. Install the `.bin` from the release in WLED:
Config > Security & Updates > Manual OTA update (settings and map stay).

- `usermod_pixelfox/pixelfox_fx.h`: the effects in plain C++ (no WLED).
  LED positions come from the 2D map, parts are found where the strip jumps.
- `usermod_pixelfox/usermod_pixelfox.h`: WLED glue. Adds 16 effects named
  `PF ...` to the normal WLED effect list (app, WLED app, presets, playlists).
  Usermod setting `PixelFox:textFrom` = first LED of the text (0 = auto).
- `preview/preview.cpp`: renders any effect to video on a PC.
- `build.sh`: clones WLED v0.15.0, adds the usermod, builds with PlatformIO.

Effects: Auto show, Sweep, Fire, Shape chase, Ripples, Neon on, Trace,
Plasma, Radar, Glitter, Heartbeat, Shockwave, Aurora, Typewriter,
Fox & text, Sound shapes (INMP441 via AudioReactive; fake beat without mic).

### Licences (product is sold)

- WLED: EUPL-1.2. Our firmware is a modified WLED, so its source must stay
  available under EUPL-1.2 to anyone who gets the firmware (this repo is
  public; keep it that way or ship the source). Selling is allowed.
- AudioReactive uses arduinoFFT (GPL-3.0); the same "give the source" rule
  applies to the firmware binary. No extra cost, no restriction on price.
- FastLED (inside WLED): MIT.
- The Flutter app is a separate program talking over the network; these
  licences don't apply to it.
- The Pixel Fox effects are our own code (ideas common in LED art:
  plasma, aurora, radar...), not copied from other projects.

## Show editor (v0.6, timeline)

`app/lib/screens/timeline_screen.dart`, model in `core/lib/src/show.dart`.
A show is a list of steps (effect, time, fade, brightness, speed,
intensity, colour, palette). "Save to sign" stores it on the ESP32 as WLED
presets: step i = preset 201+i, the looping playlist = preset 200 (set as
boot preset), plus the editable copy in `/pfshow.json`. The board then
plays the show alone, also after a power cut. Old steps from a longer show
are deleted (`pdel`).

## v0.7: 11 new PF effects, options for every PF effect, better sound

- New effects (27 PF effects in total): Fox wink, Spell, Rain, Snow, Fireworks,
  Lightning, Outline scan, Rainbow parts, Music heart, Glitch, Chile.
  Preview: [docs/pf-effects-v0.7.mp4](docs/pf-effects-v0.7.mp4).
- Same options on every PF effect (WLED sliders / checkboxes): Intensity
  (amount, sensitivity), Color shift, Size, Zone (fox / all / text), Palette
  colors, Mirror, Reverse. "Expand 1D FX" stays hidden: it is only for 1D
  effects; PF effects already use the real 2D shape.
- Sound: noise floor rises in ~45 s and never above 40 % of the recent peak,
  so long loud music stays bright; whole sign glows with volume and flashes on
  beats (bass onset + AudioReactive's peak flag).
- App: "Ready-made shows" in the show editor (Fiestas Patrias, Christmas, New
  Year, Halloween, Valentine's, Party with music).

### v0.7.1: effects for any sign
Effects are not tied to the fox: they use the scanned map of any sign. A sign has
a picture / logo zone and a text zone (Config > Usermods > PixelFox > textFrom =
first LED of the text; 0 = guess: lower part is text). Renamed "PF Fox & text" ->
"PF Logo & text" and "PF Fox wink" -> "PF Logo wink" (the app maps old show steps
to the new names).

## v0.8: colours, mic robustness, manual
- PF effects: any palette other than Default recolours them; WLED's colour
  pickers are shown, so "* Color 1" / "* Colors 1&2" / "* Color Gradient" use
  the picked colours. The app switches a PF step to "* Color 1" when a colour
  is tapped with the Default palette.
- Sound: median-of-3 removes single mic glitches; background level rises in
  ~4 s but stays under 45 % of the recent peak; gate and range scale with the
  background, so a weak but squelched mic still drives the sign.
- App: removed the old phone-streamed "Pixel Fox effects" screen (effects run
  on the ESP32 now); "Effects (PF + WLED)" is the main effects button.
- Spanish user manual: [docs/MANUAL-ES.md](docs/MANUAL-ES.md).

## v0.9: Estudio Pixel Fox (PC show designer)
- Windows app → **Estudio Pixel Fox**: side palette of all PF effects drawn as
  colour strips, plain colours/gradients and the installer's own pictures
  (PNG/BMP/JPG/GIF), dragged onto a multi-track timeline (default tracks:
  Text, Logo, Whole sign; upper tracks are drawn on top). Move clips (also to
  another track), stretch their edges, snap to edges/playhead, fades, speed,
  amount, size, colour shift, mirror/reverse, own colours A→B, "add light"
  (see-through) layers, undo/redo, projects saved as `.pfstudio` files.
- Live preview uses the **same C++ code as the ESP32** (`firmware/preview/pf_engine.cpp`
  → `pf_engine.dll`, Dart FFI in `core/lib/engine.dart`), on the scan photo
  of the sign when there is one, with simulated test music; optional live
  view on the real sign (DDP).
- Pictures: each row = one LED in strip order, each column = a moment
  (resized automatically), or "picture over the sign" (scrolls left to right).
- "Send to sign" uploads `/pfstudio.bin` (format in
  `firmware/usermod_pixelfox/pixelfox_show.h`), stores preset 199 as boot
  preset, and the new effect **PF Studio show** plays it on its own.
- The phone app now also stores the scan photo (`/pfphoto.jpg` + `/pfphoto.json`)
  when it sends the map, for the studio preview.

## v0.13: tracks for any sign, scan by groups
- Studio: a new show starts with only two tracks, **Salidas** (relays) on
  top and **Todos los LED**. No fixed "logo" / "text" tracks any more: the
  designer adds tracks and picks the LED group each one lights. Old
  projects open unchanged.
- Phone: "Escanear por grupos" asks the number of groups first (− / +),
  can share the LEDs equally, keeps the total right when groups are removed,
  and the join screen has "Repetir este grupo" to scan one group again
  without starting over.
- Manual updated (sections 4b, 5, 7b, groups).

## v0.19: planner on the phone
- Below 700 px the planner packs its toolbar into a ⋮ menu and shows the
  client total first; tab 6 lists the night view and its controls in one
  scrolling list.
- On Android/iOS the PDFs and the `.pfplan` go to the share sheet
  (`share_plus`) instead of a save dialog.

## v0.18: show video export
- `core/lib/src/video_export.dart`: `ShowVideo` draws LED glow frames on the
  darkened scan photo or black; `gif()` (always) and `png()` frames.
- Studio → File → **Exportar video (GIF / MP4)**: frames from the studio
  player, encoded in a background isolate; MP4 via `ffmpeg` (H.264) when it
  is on the PATH.

## v0.17: client mode (PIN)
- `core/lib/src/client_mode.dart`: `ClientSetup` (name, salted SHA-256 PIN,
  max brightness, buttons = WLED presets) stored on the sign as `/pfclient.json`.
- On connect the app opens `ClientRemoteScreen` (on/off, brightness capped,
  big preset buttons; leaving needs the PIN). Installer setup:
  `ClientSetupScreen` ("Modo cliente (PIN)" on the home screen).

## v0.16: documents for the client and starting templates
- `pdf_drawing.dart`: `signDrawingPdf` draws the sign in the PDF (night look
  or strip route with start dot, arrow, LED numbers, dashed jumps).
- Quote PDF shows the night-view PNG ("Usar esta vista en la cotización")
  or, without it, the drawing; assembly guide adds the "Ruta de la cinta" page.
- `templates.dart`: `planTemplates` (lit letters, light box, neon logo, 12 mm
  pixel screen, shop front outline) offered by **Nuevo**; only default ids.

## v0.15: map without scanning, night view, cut files
- `PlanGroup.shape` keeps the SVG drawing (mm, simplified to 0.3 mm) in the
  `.pfplan`; `SignLayout` (`core/lib/src/planner/layout.dart`) places every
  pixel with the plan's numbering: outline = evenly along the drawn lines,
  fill = zig-zag rows every `spacingCm`, modules = grid inside the shape;
  copies share spots. Gives the WLED `ledmap.json`, `/pfgroups.json` and a
  studio photo (`/pfphoto.jpg` + `.json`), like a camera scan.
- `sign_backup.dart`: one-file `.pfbackup` (JSON, base64 files) of the board's
  files; `wsec.json` and the web UI are never included; restore uploads
  `cfg.json` last, then reboots.
- `install_check.dart` + `install_pdf.dart`: install test steps and frames
  (white 30 %, R/G/B 50 %, each group with first LED green / last red),
  handover report PDF and the 10 × 7 cm sign sticker with Wi-Fi and control QR.
- `schedule.dart`: smart schedule in WLED's own timers (slot 0 fixed on, slot 1
  off via API preset 250, slot 9 sunset ± 59 min), place for the sunset
  (`if.ntp.lt/ln`, tz 0 + phone offset) and the NOAA sunset WLED uses. The app
  sends the phone time at every connection (`{"time": epoch}`).
- `sign_health.dart`: plain-words checks from `/json/info` (firmware pf version,
  clock year, uptime, Wi-Fi signal, ABL current vs limit, fps, free heap, fs use)
  with OK / info / warn / bad and a text report.
- `live_text.dart`: live text with WLED's Scrolling Text (looked up by name),
  `signText` keeps what the board can draw (accents -> plain letters, 64 chars),
  optional save as a named preset (client-mode button).
- `sign_book.dart`: "Mis letreros", the signs this device connected to (one per
  address, newest first, max 200), stored with shared_preferences
  (`app/lib/signs/sign_book_store.dart`); the panel polls info + power.
- `sign_sync.dart`: several signs together with WLED's UDP sync, Pixel Fox group
  0x80 (leader sends, `recv.grp` 0; followers `recv.grp` 0x80; alone = defaults).
- `screen_sample.dart`: "Pantalla al letrero" (live screen to sign): the sign is
  fitted into a shrunk screen picture and each LED averages the pixels under it;
  the Windows grab is GDI via dart:ffi (`app/lib/capture/screen_grab.dart`),
  streamed over DDP.
- `dxf_read.dart`: ASCII DXF import (LINE, ARC, CIRCLE, ELLIPSE, LWPOLYLINE with
  bulges, POLYLINE, SPLINE) into the same `SvgDesign` as the SVG import;
  touching loose lines are chained into outlines, `$INSUNITS` sets the scale.
- `cut_files.dart`: SVG and DXF (R12) 1:1 in mm with layers CORTE, AGUJEROS
  (pixel holes), RUTA (strip path and jumps), TEXTO.
- Planner tab **6 · Mapa y vista de noche**: facade photo, drag/scale the
  sign, live Pixel Fox effect glow, PNG for the client, cut files, send map.
- `dart run tool/svg_plan_demo.dart logo.svg <width mm> <out dir>`.

## v0.14: hardware planner (A to Z: from idea to shopping list, quote and assembly)
- Windows → **Planificador**: groups of the sign in data order (outline metres,
  backlit fill area + row spacing, or modules; copies), or **SVG import**
  (Illustrator / Aspire / Inkscape; real width; join touching parts) that
  measures every letter.
- Sizing engine `core/lib/src/planner/calc.dart`: pixels/LEDs/watts per group,
  data outputs (max pixels per output, one voltage per output, WLED numbering
  across outputs), cheapest controller set (mic, level shifter, relays, 5 V
  converter counted), power feeds every `maxRunM` along each chain, supplies
  bin-packed at 80 % load, power cable for 3 % drop and its fuse rating, fuse
  1.25 × I, shopping list with whole rolls/packs, labour hours, margin, IVA,
  energy per month, warnings.
- **Component library** (`components.dart`, defaults in `default_components.dart`,
  user file `%APPDATA%\PixelFox\Componentes.json`): categories, roles,
  editable specs, CSV for Excel (`;`, decimal comma), user items survive
  updates of the defaults.
- PDFs (`pdf_docs.dart`, Inter font in `app/assets/fonts`, OFL): client quote
  with logo, shopping list by supplier, assembly guide with diagram and tables.
- Phone: open a `.pfplan` → **Escanear este plan** starts scan by groups with
  the plan's groups and LED counts.
- `dart run tool/plan_demo.dart [plan.pfplan]` prints a plan in the terminal.
