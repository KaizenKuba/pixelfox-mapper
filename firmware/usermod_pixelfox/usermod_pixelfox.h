// Pixel Fox usermod for WLED (16.0.1; still builds on 0.15): adds the "PF ..." effects that follow
// the real shape of the sign (from the camera scan / ledmap.json).
//
// The LED positions come from WLED's own 2D mapping: grid cell k shows
// physical LED getMappedPixelIndex(k). So after the Pixel Fox app sends
// ledmap.json, these effects know where every LED is. Without a map they
// still run, on a straight line.
//
// Copyright (c) 2026 Quba Laser Lab. EUPL-1.2 (same as WLED).
#pragma once

#include "wled.h"

// WLED 16 effect functions return nothing (0.15: the frame time). Our
// effects keep returning the frame time inside; the wrappers adapt it.
#ifdef REGISTER_USERMOD
#define PF_WLED16 1
#define PF_FX_RET void
#define PF_FX_CALL(x) (void)(x)
#else
#define PF_FX_RET uint16_t
#define PF_FX_CALL(x) return (x)
#endif

#include "pixelfox_show.h"
#include "pixelfox_mic.h"
#include "pixelfox_health.h"

namespace pfwled {

static pixelfox::Layout layout;
static uint16_t* cellOf = nullptr;   // logical (grid) index per physical LED
static uint32_t signature = 0;
static int textFrom = 0;             // first LED of the text (0 = guess)
static bool forceRebuild = true;
static uint16_t layoutW = 1;

static uint32_t currentSignature() {
  uint32_t h = 2166136261u;
  auto mixin = [&](uint32_t v) { h = (h ^ v) * 16777619u; };
  mixin(strip.getLengthTotal());
  mixin(strip.getLengthPhysical());
  mixin(strip.isMatrix);
  mixin(Segment::maxWidth);
  mixin(Segment::maxHeight);
  mixin(currentLedmap);
  mixin(textFrom);
  unsigned total = strip.getLengthTotal();
  for (unsigned k = 0; k < total; k += 7) mixin(strip.getMappedPixelIndex(k));
  return h;
}

static void rebuild() {
  forceRebuild = false;
  signature = currentSignature();
  int n = strip.getLengthPhysical();
  free(cellOf);
  cellOf = nullptr;
  layout.clear();
  if (n <= 0) return;
  float* px = (float*)malloc(sizeof(float) * n);
  float* py = (float*)malloc(sizeof(float) * n);
  cellOf = (uint16_t*)malloc(sizeof(uint16_t) * n);
  if (!px || !py || !cellOf) {
    free(px); free(py); free(cellOf); cellOf = nullptr;
    return;
  }
  for (int i = 0; i < n; i++) { px[i] = py[i] = NAN; cellOf[i] = 0xFFFF; }
  if (strip.isMatrix) {
    unsigned W = Segment::maxWidth, H = Segment::maxHeight;
    layoutW = W;
    for (unsigned k = 0; k < W * H; k++) {
      unsigned p = strip.getMappedPixelIndex(k);
      if (p < (unsigned)n && cellOf[p] == 0xFFFF) {
        px[p] = k % W;
        py[p] = k / W;
        cellOf[p] = k;
      }
    }
  } else {
    layoutW = n;
    for (int i = 0; i < n; i++) { px[i] = i; py[i] = 0; cellOf[i] = i; }
  }
  layout.build(n, px, py, textFrom);
  free(px);
  free(py);
}

// Puts the colour of physical LED i into the running segment.
static void setLed(int i, uint32_t col) {
  const bool twoD = strip.isMatrix && SEGMENT.is2D();
  if (twoD) {
    int x = (int)(cellOf[i] % layoutW) - (int)SEGMENT.start;
    int y = (int)(cellOf[i] / layoutW) - (int)SEGMENT.startY;
    if (x >= 0 && y >= 0 && x < (int)SEGMENT.virtualWidth() && y < (int)SEGMENT.virtualHeight())
      SEGMENT.setPixelColorXY(x, y, col);
  } else {
    int x = (int)cellOf[i] - (int)SEGMENT.start;
    if (x >= 0 && x < (int)SEGLEN) SEGMENT.setPixelColor(x, col);
  }
}

static uint16_t run(uint8_t fx) {
  // Rebuild when the map, the LED count or the settings changed.
  if (forceRebuild || SEGENV.call == 0 || (SEGENV.call % 600) == 0) {
    if (forceRebuild || currentSignature() != signature) rebuild();
  }
  SEGMENT.fill(BLACK);
  if (!layout.n || !cellOf) return FRAMETIME;

  // Effect clock in SEGENV.data, so the Speed slider changes it smoothly.
  if (!SEGENV.allocateData(sizeof(float))) return FRAMETIME;
  float* t = (float*)SEGENV.data;
  if (SEGENV.call == 0) { *t = 0; SEGENV.step = strip.now; }
  float dt = (strip.now - SEGENV.step) / 1000.0f;
  SEGENV.step = strip.now;
  if (dt < 0 || dt > 0.2f) dt = 0.03f;
  *t += dt * (0.1f + SEGMENT.speed / 128.0f);

  pixelfox::Audio audio;
  um_data_t* um = nullptr;
  if (UsermodManager::getUMData(&um, USERMOD_ID_AUDIOREACTIVE) && um) {
    audio.valid = true;
    audio.volume = *(float*)um->u_data[0] / 255.0f;
    memcpy(audio.bands, (uint8_t*)um->u_data[2], 16);
    if (um->u_size > 3 && um->u_data[3]) audio.peak = *(uint8_t*)um->u_data[3] != 0;
  }
  // Same options for every PF effect (sliders and checkboxes in WLED):
  // Custom 1 = colour shift (middle = none), Custom 2 = size (middle = 1x),
  // Custom 3 = zone (left = logo only, middle = all, right = text only),
  // Palette (not Default) = recolour, Check 2 = mirror, Check 3 = reverse.
  pixelfox::Options opt;
  opt.hueShift = (SEGMENT.custom1 - 128) / 256.0f;
  if (opt.hueShift < 0) opt.hueShift += 1;
  opt.zone = SEGMENT.custom3 < 10 ? 1 : SEGMENT.custom3 > 21 ? 2 : 0;
  layout.view(SEGMENT.check2, SEGMENT.check3, powf(2.0f, (SEGMENT.custom2 - 128) / 64.0f));
  // Any palette other than "Default" recolours the effect; the "* Color 1",
  // "* Colors 1&2", "* Color Gradient" palettes use the colours picked in
  // WLED's colour wheel. "Default" keeps the effect's own colours.
  const bool usePalette = SEGMENT.check1 || SEGMENT.palette != 0;

  pixelfox::Frame frame;
  // Real time for beats, the same for every segment in this frame; wrapped
  // so the float keeps millisecond steps however long the sign runs.
  const float now = (strip.now % 1000000UL) / 1000.0f;
  pixelfox::prepare(fx, layout, *t, audio, frame, SEGMENT.intensity / 255.0f, now);

  for (int i = 0; i < layout.n; i++) {
    if (!layout.has(i) || cellOf[i] == 0xFFFF) continue;
    pixelfox::Rgb c = pixelfox::render(fx, layout, i, frame, opt);
    uint32_t col;
    if (usePalette) {
      float h, v;
      pixelfox::hueValue(c, h, v);
      col = SEGMENT.color_from_palette((uint8_t)(h * 255), false, true, 0, pixelfox::toByte(v));
    } else {
      col = RGBW32(pixelfox::toByte(c.r), pixelfox::toByte(c.g), pixelfox::toByte(c.b), 0);
    }
    setLed(i, col);
  }
  return FRAMETIME;
}

// ------------------------------------------------------------ Studio show
// "PF Studio show" plays /pfstudio.bin (made in the Pixel Fox Studio on
// the PC) in a loop: several tracks of PF effects, pictures and colours.
// Small pictures are kept in RAM; big ones are read column by column.

static const char STUDIO_FILE[] = "/pfstudio.bin";
static const uint32_t STUDIO_RAM = 40000;   // bytes of pictures kept in RAM
static pixelfox::ShowPlayer player;
static pixelfox::ShowClip* sClips = nullptr;
static pixelfox::ShowImage sImages[pixelfox::SHOW_MAX_IMAGES];
static uint8_t* sImageRam[pixelfox::SHOW_MAX_IMAGES] = {nullptr};
static uint8_t* sColumn = nullptr;            // one column of a big picture
static int sColImage = -1, sColIndex = -1;
static File sFile;
static pixelfox::Rgb* sOut = nullptr;
static int sOutN = 0;
static bool sLoaded = false;
// Relays switched by the show (bit k = output k) and when the show last ran.
static uint8_t sOutputs = 0;
static uint32_t sShowSeen = 0;
static uint32_t sLoadTry = 0;
// A show that hasn't run for this long is unloaded: it closes /pfstudio.bin
// (the app uploads a new one over it) and gives its pictures' RAM back.
static const uint32_t STUDIO_IDLE_MS = 300;
static const uint32_t STUDIO_RETRY_MS = 1000;

static void unloadStudio() {
  if (sFile) sFile.close();
  free(sClips); sClips = nullptr;
  for (int i = 0; i < pixelfox::SHOW_MAX_IMAGES; i++) { free(sImageRam[i]); sImageRam[i] = nullptr; }
  free(sColumn); sColumn = nullptr;
  sColImage = sColIndex = -1;
  player.clips = nullptr; player.clipCount = 0;
  player.images = sImages; player.imageCount = 0;
  player.length = 0;
  sOutputs = 0;  // no relay stays on from a show that is gone
  sLoaded = false;
}

static const uint8_t* studioColumn(void*, int image, int col) {
  if (image < 0 || image >= player.imageCount) return nullptr;
  const pixelfox::ShowImage& m = sImages[image];
  if (col < 0 || col >= m.w) return nullptr;
  if (sImageRam[image]) return sImageRam[image] + (size_t)col * m.h * 3;
  if (image == sColImage && col == sColIndex) return sColumn;
  if (!sFile || !sColumn) return nullptr;
  if (!sFile.seek(m.offset + (size_t)col * m.h * 3)) return nullptr;
  if (sFile.read(sColumn, (size_t)m.h * 3) != (size_t)m.h * 3) return nullptr;
  sColImage = image;
  sColIndex = col;
  return sColumn;
}

static bool loadStudio() {
  unloadStudio();
  sFile = WLED_FS.open(STUDIO_FILE, "r");
  if (!sFile) return false;
  uint8_t head[pixelfox::SHOW_HEADER];
  int clips, images;
  uint32_t length;
  if (sFile.read(head, sizeof head) != sizeof head ||
      !pixelfox::showHeader(head, sizeof head, clips, images, length) || !length) {
    unloadStudio();
    return false;
  }
  sClips = (pixelfox::ShowClip*)malloc(sizeof(pixelfox::ShowClip) * (clips ? clips : 1));
  if (!sClips) { unloadStudio(); return false; }
  uint8_t buf[pixelfox::SHOW_CLIP];
  for (int i = 0; i < clips; i++) {
    if (sFile.read(buf, pixelfox::SHOW_CLIP) != (size_t)pixelfox::SHOW_CLIP) { unloadStudio(); return false; }
    sClips[i] = pixelfox::ShowClip();
    pixelfox::showClip(buf, sClips[i]);
  }
  uint16_t tallest = 1;
  for (int i = 0; i < images; i++) {
    if (sFile.read(buf, pixelfox::SHOW_IMAGE) != (size_t)pixelfox::SHOW_IMAGE) { unloadStudio(); return false; }
    pixelfox::showImage(buf, sImages[i]);
    if (sImages[i].h > tallest) tallest = sImages[i].h;
  }
  // A file cut short (upload stopped half way) is not played: every
  // picture must be there in full.
  for (int i = 0; i < images; i++) {
    if ((uint64_t)sImages[i].offset + (uint64_t)sImages[i].w * sImages[i].h * 3 > sFile.size()) {
      unloadStudio();
      return false;
    }
  }
  // Keep small pictures in RAM (pictures over the sign need many columns
  // per frame), the rest is read from the file when needed.
  uint32_t used = 0;
  for (int i = 0; i < images; i++) {
    uint32_t size = (uint32_t)sImages[i].w * sImages[i].h * 3;
    if (!size || used + size > STUDIO_RAM) continue;
    uint8_t* p = (uint8_t*)malloc(size);
    if (!p) continue;
    if (!sFile.seek(sImages[i].offset) || sFile.read(p, size) != size) { free(p); continue; }
    sImageRam[i] = p;
    used += size;
  }
  sColumn = (uint8_t*)malloc((size_t)tallest * 3);
  player.clips = sClips;
  player.clipCount = clips;
  player.images = sImages;
  player.imageCount = images;
  player.length = length;
  player.column = studioColumn;
  player.showChanged();
  sLoaded = true;
  sShowSeen = millis();
  return true;
}

static uint16_t runStudio() {
  if (forceRebuild || SEGENV.call == 0 || (SEGENV.call % 600) == 0) {
    if (forceRebuild || currentSignature() != signature) {
      rebuild();
      player.freeRanks();  // ranks and LED groups are made again for the new map
    }
  }
  SEGMENT.fill(BLACK);
  if (!layout.n || !cellOf) return FRAMETIME;
  if (!SEGENV.allocateData(sizeof(float))) return FRAMETIME;
  float* t = (float*)SEGENV.data;
  // A new show file is read when the effect starts (the studio selects it
  // again after sending).
  if (SEGENV.call == 0) { *t = 0; SEGENV.step = strip.now; loadStudio(); sLoadTry = millis(); }
  // The show is unloaded while it doesn't run (live data from the app, or
  // another effect): read it again when it comes back.
  if (!sLoaded && millis() - sLoadTry > STUDIO_RETRY_MS) { loadStudio(); sLoadTry = millis(); }
  if (!sLoaded || !player.length) return FRAMETIME;
  if (sOutN != layout.n) {
    free(sOut);
    sOut = (pixelfox::Rgb*)malloc(sizeof(pixelfox::Rgb) * layout.n);
    sOutN = sOut ? layout.n : 0;
    player.prepareLayout(layout);
  }
  if (!sOut) return FRAMETIME;
  float dt = (strip.now - SEGENV.step);
  SEGENV.step = strip.now;
  if (dt < 0 || dt > 200) dt = 30;
  *t += dt * (SEGMENT.speed / 128.0f);  // Speed slider: 128 = real time
  if (*t >= player.length) *t = fmodf(*t, (float)player.length);

  pixelfox::Audio audio;
  um_data_t* um = nullptr;
  if (UsermodManager::getUMData(&um, USERMOD_ID_AUDIOREACTIVE) && um) {
    audio.valid = true;
    audio.volume = *(float*)um->u_data[0] / 255.0f;
    memcpy(audio.bands, (uint8_t*)um->u_data[2], 16);
    if (um->u_size > 3 && um->u_data[3]) audio.peak = *(uint8_t*)um->u_data[3] != 0;
  }
  player.render(layout, (uint32_t)*t, audio, sOut);
  sOutputs = player.outputs;
  sShowSeen = millis();
  for (int i = 0; i < layout.n; i++) {
    if (!layout.has(i) || cellOf[i] == 0xFFFF) continue;
    const pixelfox::Rgb& c = sOut[i];
    setLed(i, RGBW32(pixelfox::toByte(c.r), pixelfox::toByte(c.g), pixelfox::toByte(c.b), 0));
  }
  return FRAMETIME;
}
static PF_FX_RET mode_pf_studio() { PF_FX_CALL(runStudio()); }

#define PF_MODE(n) static PF_FX_RET mode_pf_##n() { PF_FX_CALL(run(n)); }
PF_MODE(0) PF_MODE(1) PF_MODE(2) PF_MODE(3) PF_MODE(4) PF_MODE(5) PF_MODE(6) PF_MODE(7)
PF_MODE(8) PF_MODE(9) PF_MODE(10) PF_MODE(11) PF_MODE(12) PF_MODE(13) PF_MODE(14) PF_MODE(15)
PF_MODE(16) PF_MODE(17) PF_MODE(18) PF_MODE(19) PF_MODE(20) PF_MODE(21) PF_MODE(22) PF_MODE(23)
PF_MODE(24) PF_MODE(25) PF_MODE(26) PF_MODE(27) PF_MODE(28) PF_MODE(29) PF_MODE(30) PF_MODE(31)
PF_MODE(32)
#undef PF_MODE

// WLED effect metadata: name@sliders;colours;palette;flags (1 = 1D, 2 = 2D,
// v = sound). Every PF effect gets the same options (see run()), so the
// installer can change size, mirror, direction, colours and zone of each.
#define PF_OPTS(ix) "@!," ix ",Color shift,Size,Zone logo - all - text,,Mirror,Reverse;!,!,!;!;"
static const char d0[] PROGMEM = "PF Auto show" PF_OPTS("!") "12";
static const char d1[] PROGMEM = "PF Sweep" PF_OPTS("!") "12";
static const char d2[] PROGMEM = "PF Fire" PF_OPTS("!") "12";
static const char d3[] PROGMEM = "PF Shape chase" PF_OPTS("!") "12";
static const char d4[] PROGMEM = "PF Ripples" PF_OPTS("!") "12";
static const char d5[] PROGMEM = "PF Neon on" PF_OPTS("!") "12";
static const char d6[] PROGMEM = "PF Trace" PF_OPTS("!") "12";
static const char d7[] PROGMEM = "PF Plasma" PF_OPTS("!") "12";
static const char d8[] PROGMEM = "PF Radar" PF_OPTS("!") "12";
static const char d9[] PROGMEM = "PF Glitter" PF_OPTS("!") "12";
static const char d10[] PROGMEM = "PF Heartbeat" PF_OPTS("!") "12";
static const char d11[] PROGMEM = "PF Shockwave" PF_OPTS("!") "12";
static const char d12[] PROGMEM = "PF Aurora" PF_OPTS("!") "12";
static const char d13[] PROGMEM = "PF Typewriter" PF_OPTS("!") "12";
static const char d14[] PROGMEM = "PF Logo & text" PF_OPTS("!") "12";
static const char d15[] PROGMEM = "PF Sound shapes" PF_OPTS("Sensitivity") "12v";
static const char d16[] PROGMEM = "PF Logo wink" PF_OPTS("!") "12";
static const char d17[] PROGMEM = "PF Spell" PF_OPTS("!") "12";
static const char d18[] PROGMEM = "PF Rain" PF_OPTS("Amount") "12";
static const char d19[] PROGMEM = "PF Snow" PF_OPTS("Amount") "12";
static const char d20[] PROGMEM = "PF Fireworks" PF_OPTS("Amount") "12";
static const char d21[] PROGMEM = "PF Lightning" PF_OPTS("How often") "12";
static const char d22[] PROGMEM = "PF Outline scan" PF_OPTS("!") "12";
static const char d23[] PROGMEM = "PF Rainbow parts" PF_OPTS("Colors") "12";
static const char d24[] PROGMEM = "PF Music heart" PF_OPTS("Sensitivity") "12v";
static const char d25[] PROGMEM = "PF Glitch" PF_OPTS("How often") "12";
static const char d26[] PROGMEM = "PF Chile" PF_OPTS("!") "12";
static const char d27[] PROGMEM = "PF Neon classic" PF_OPTS("Flicker") "12";
static const char d28[] PROGMEM = "PF Neon breathe" PF_OPTS("Wave") "12";
static const char d29[] PROGMEM = "PF Sound pulse" PF_OPTS("Sensitivity") "12v";
static const char d30[] PROGMEM = "PF Beat flash" PF_OPTS("Sensitivity") "12v";
static const char d31[] PROGMEM = "PF Sound meter" PF_OPTS("Sensitivity") "12v";
static const char d32[] PROGMEM = "PF Beat ripples" PF_OPTS("Sensitivity") "12v";
// The studio show: Speed = play speed (middle = real time).
static const char dStudio[] PROGMEM = "PF Studio show@Play speed;;;12v";
#undef PF_OPTS

}  // namespace pfwled

class PixelFoxUsermod : public Usermod {
 public:
  void setup() override {
    using namespace pfwled;
    PF_FX_RET (*fns[])() = {mode_pf_0, mode_pf_1, mode_pf_2, mode_pf_3, mode_pf_4, mode_pf_5,
                           mode_pf_6, mode_pf_7, mode_pf_8, mode_pf_9, mode_pf_10, mode_pf_11,
                           mode_pf_12, mode_pf_13, mode_pf_14, mode_pf_15, mode_pf_16, mode_pf_17,
                           mode_pf_18, mode_pf_19, mode_pf_20, mode_pf_21, mode_pf_22, mode_pf_23,
                           mode_pf_24, mode_pf_25, mode_pf_26, mode_pf_27, mode_pf_28, mode_pf_29,
                           mode_pf_30, mode_pf_31, mode_pf_32};
    const char* data[] = {d0,  d1,  d2,  d3,  d4,  d5,  d6,  d7,  d8,  d9,  d10, d11, d12, d13,
                          d14, d15, d16, d17, d18, d19, d20, d21, d22, d23, d24, d25, d26, d27, d28,
                          d29, d30, d31, d32};
    static_assert(sizeof(data) / sizeof(data[0]) == pixelfox::FX_COUNT, "one entry per PF effect");
    static_assert(sizeof(fns) / sizeof(fns[0]) == pixelfox::FX_COUNT, "one mode per PF effect");
    // WLED numbers effects in the order they are added and presets keep
    // those numbers, so the studio show stays right after the first 27
    // effects (as in 0.9-0.21) and newer effects come after it.
    for (int i = 0; i < pixelfox::FX_COUNT; i++) {
      if (i == pixelfox::FX_NEONTUBE) studioId_ = strip.addEffect(255, mode_pf_studio, dStudio);
      firstId_ = strip.addEffect(255, fns[i], data[i]);
      if (i == 0) autoShowId_ = firstId_;
    }
    pfhealth::begin();  // why the board restarted last time
    pfmic::begin();  // live microphone page /pfmic
    setupOutputs();
  }

  // After a new map the 2D grid can be bigger than the old segment, so part
  // of the sign (e.g. the text at the bottom) stays frozen in every effect.
  // With a single segment, keep it covering the whole grid.
  void loop() override {
    pfhealth::loop();
    pfmic::loop();
    updateOutputs();
    // Never keep the show file open while the show is not playing: an upload
    // of a new /pfstudio.bin rewrote the file under the open reader.
    if (pfwled::sLoaded && millis() - pfwled::sShowSeen > pfwled::STUDIO_IDLE_MS) pfwled::unloadStudio();
    if (millis() - lastCheck_ < 3000 || realtimeMode) return;
    lastCheck_ = millis();
    ensureMicOn();
    if (!strip.isMatrix || strip.getSegmentsNum() != 1) return;
    Segment& seg = strip.getSegment(0);
    unsigned W = Segment::maxWidth, H = Segment::maxHeight;
    if (seg.start != 0 || seg.startY != 0 || seg.stop != W || seg.stopY != H) {
#ifdef PF_WLED16
      seg.setGeometry(0, W, seg.grouping, seg.spacing, UINT16_MAX, 0, H, seg.map1D2D);
#else
      strip.setSegment(0, 0, W, seg.grouping, seg.spacing, UINT16_MAX, 0, H);
#endif
      pfwled::forceRebuild = true;
      stateChanged = true;
    }
  }

  void addToJsonInfo(JsonObject& root) override {
    JsonObject user = root["u"];
    if (user.isNull()) user = root.createNestedObject("u");
    JsonArray a = user.createNestedArray(F("Pixel Fox"));
    a.add(pfwled::layout.n ? String(pfwled::layout.parts) + F(" parts") : String(F("ready")));
    pfhealth::addInfo(user);
    // Live microphone check, so the installer sees at once if the mic hears.
    JsonArray m = user.createNestedArray(F("Pixel Fox mic"));
    um_data_t* um = nullptr;
    if (!UsermodManager::lookup(USERMOD_ID_AUDIOREACTIVE)) {
      m.add(F("no AudioReactive in this firmware"));
    } else if (!UsermodManager::getUMData(&um, USERMOD_ID_AUDIOREACTIVE) || !um) {
      m.add(F("OFF - turn on AudioReactive"));
    } else {
      m.add(F("level "));
      m.add((int)(*(float*)um->u_data[0] * 100.0f / 255.0f + 0.5f));
      m.add(F("% - live graph: open /pfmic"));
      // What the PF sound effects make of it, so a "sign stays dark with
      // music" report shows at once whether the sound gets through.
      JsonArray e = user.createNestedArray(F("Pixel Fox sound in effects"));
      e.add((int)(pixelfox::autoGain.out * 100.0f + 0.5f));
      e.add(String(F("% light, beats ")) + String(pixelfox::autoGain.beats));
    }
    // Relays: which pins, and which are on now.
    String r;
    for (int k = 0; k < pixelfox::SHOW_OUTPUTS; k++) {
      if (outPins_[k] < 0) continue;
      if (r.length()) r += F(", ");
      r += String(k + 1) + F(" (GPIO") + String(outPins_[k]) + (outOk_[k] ? F(")") : F(" busy!)")) +
           ((applied_ >> k) & 1 ? F(" ON") : F(" off"));
    }
    JsonArray o = user.createNestedArray(F("Pixel Fox relays"));
    o.add(r.length() ? r : String(F("none - set pins in Usermods > PixelFox")));
  }

  void addToConfig(JsonObject& root) override {
    JsonObject top = root.createNestedObject(F("PixelFox"));
    top[F("textFrom")] = pfwled::textFrom;
    top[F("micOn")] = micOn_;
    top[F("autoShowFx")] = autoShowId_;  // read-only info for the app
    top[F("studioFx")] = studioId_;      // read-only info for the app
    JsonArray pins = top.createNestedArray(F("relayPins"));
    for (int k = 0; k < pixelfox::SHOW_OUTPUTS; k++) pins.add(outPins_[k]);
    top[F("relayActiveLow")] = activeLow_;
  }

  bool readFromConfig(JsonObject& root) override {
    JsonObject top = root[F("PixelFox")];
    bool complete = !top.isNull();
    complete &= getJsonValue(top[F("textFrom")], pfwled::textFrom, 0);
    complete &= getJsonValue(top[F("micOn")], micOn_, true);
    int8_t newPins[pixelfox::SHOW_OUTPUTS];
    for (int k = 0; k < pixelfox::SHOW_OUTPUTS; k++) newPins[k] = -1;
    JsonArray pins = top[F("relayPins")];
    if (pins.isNull()) complete = false;
    else for (int k = 0; k < pixelfox::SHOW_OUTPUTS && k < (int)pins.size(); k++) newPins[k] = pins[k] | -1;
    bool low = activeLow_;
    complete &= getJsonValue(top[F("relayActiveLow")], low, false);
    micChecked_ = false;
    pfwled::forceRebuild = true;
    bool changed = low != activeLow_;
    for (int k = 0; k < pixelfox::SHOW_OUTPUTS; k++) changed |= newPins[k] != outPins_[k];
    if (changed) {
      releaseOutputs();
      memcpy(outPins_, newPins, sizeof outPins_);
      activeLow_ = low;
      if (initDone_) setupOutputs();
    }
    return complete;
  }

  void appendConfigData(Print& s) override {
    s.print(F("addInfo('PixelFox:textFrom',1,'first LED of the text (0 = auto)');"));
    s.print(F("addInfo('PixelFox:micOn',1,'keep the microphone (AudioReactive) on');"));
    for (int k = 0; k < pixelfox::SHOW_OUTPUTS; k++) {
      char b[96];
      snprintf_P(b, sizeof b, PSTR("addInfo('PixelFox:relayPins[]',%d,'','relay %d GPIO (-1 = none)');"), k, k + 1);
      s.print(b);
    }
    s.print(F("addInfo('PixelFox:relayActiveLow',1,'tick for relay modules that switch ON with LOW (most blue relay boards)');"));
  }

  uint16_t getId() override { return USERMOD_ID_UNSPECIFIED; }

 private:
  // ---------------------------------------------------------------- relays
  // Relays follow the Output clips of the Studio show while it plays; when
  // another effect runs or the light is off, they all switch off.
  void setupOutputs() {
    initDone_ = true;
    for (int k = 0; k < pixelfox::SHOW_OUTPUTS; k++) {
      outOk_[k] = false;
      int8_t pin = outPins_[k];
      if (pin < 0) continue;
      if (!PinManager::allocatePin(pin, true, PinOwner::UM_Unspecified)) continue;
      outOk_[k] = true;
      pinMode(pin, OUTPUT);
      digitalWrite(pin, activeLow_ ? HIGH : LOW);
    }
    applied_ = 0;
  }

  void releaseOutputs() {
    for (int k = 0; k < pixelfox::SHOW_OUTPUTS; k++) {
      if (!outOk_[k]) continue;
      digitalWrite(outPins_[k], activeLow_ ? HIGH : LOW);
      PinManager::deallocatePin(outPins_[k], PinOwner::UM_Unspecified);
      outOk_[k] = false;
    }
    applied_ = 0;
  }

  void updateOutputs() {
    uint8_t want = pfwled::sOutputs;
    // The show did not run lately (other effect, light off, live mode).
    if (millis() - pfwled::sShowSeen > 300 || offMode || !bri) want = 0;
    if (want == applied_) return;
    for (int k = 0; k < pixelfox::SHOW_OUTPUTS; k++) {
      if (!outOk_[k]) continue;
      bool on = (want >> k) & 1;
      if (on == (bool)((applied_ >> k) & 1)) continue;
      digitalWrite(outPins_[k], on != activeLow_ ? HIGH : LOW);
    }
    applied_ = want;
  }

  int8_t outPins_[pixelfox::SHOW_OUTPUTS] = {-1, -1, -1, -1, -1, -1, -1, -1};
  bool outOk_[pixelfox::SHOW_OUTPUTS] = {false};
  bool activeLow_ = false;
  bool initDone_ = false;
  uint8_t applied_ = 0;

  // A config kept from an older WLED can have AudioReactive switched off, and
  // then no effect hears the music. Once after boot (and after a settings
  // save), switch it on and save that, unless micOn is unticked.
  void ensureMicOn() {
    if (micChecked_ || millis() < 5000) return;
    micChecked_ = true;
    if (!micOn_) return;
    Usermod* ar = UsermodManager::lookup(USERMOD_ID_AUDIOREACTIVE);
    um_data_t* um = nullptr;
    if (!ar || UsermodManager::getUMData(&um, USERMOD_ID_AUDIOREACTIVE)) return;
    StaticJsonDocument<128> doc;
    JsonObject obj = doc.to<JsonObject>();
    obj.createNestedObject(F("AudioReactive"))[F("enabled")] = true;
    ar->readFromJsonState(obj);
#ifdef PF_WLED16
    configNeedsWrite = true;
#else
    doSerializeConfig = true;
#endif
  }

  uint32_t lastCheck_ = 0;
  bool micOn_ = true;
  bool micChecked_ = false;
  uint8_t firstId_ = 255;
  uint8_t autoShowId_ = 255;
  uint8_t studioId_ = 255;
};
