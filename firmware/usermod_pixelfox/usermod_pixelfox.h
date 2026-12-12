// Pixel Fox usermod for WLED 0.15: adds the "PF ..." effects that follow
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
#include "pixelfox_fx.h"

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
  }
  pixelfox::Frame frame;
  pixelfox::prepare(fx, layout, *t, audio, frame);

  const bool twoD = strip.isMatrix && SEGMENT.is2D();
  const int segW = twoD ? SEGMENT.virtualWidth() : SEGLEN;
  const int segH = twoD ? SEGMENT.virtualHeight() : 1;
  for (int i = 0; i < layout.n; i++) {
    if (!layout.has(i) || cellOf[i] == 0xFFFF) continue;
    pixelfox::Rgb c = pixelfox::pixel(fx, layout, i, frame);
    uint32_t col = RGBW32(pixelfox::toByte(c.r), pixelfox::toByte(c.g), pixelfox::toByte(c.b), 0);
    if (twoD) {
      int x = (int)(cellOf[i] % layoutW) - (int)SEGMENT.start;
      int y = (int)(cellOf[i] / layoutW) - (int)SEGMENT.startY;
      if (x >= 0 && y >= 0 && x < segW && y < segH) SEGMENT.setPixelColorXY(x, y, col);
    } else {
      int x = (int)cellOf[i] - (int)SEGMENT.start;
      if (x >= 0 && x < segW) SEGMENT.setPixelColor(x, col);
    }
  }
  return FRAMETIME;
}

#define PF_MODE(n) static uint16_t mode_pf_##n() { return run(n); }
PF_MODE(0) PF_MODE(1) PF_MODE(2) PF_MODE(3) PF_MODE(4) PF_MODE(5) PF_MODE(6) PF_MODE(7)
PF_MODE(8) PF_MODE(9) PF_MODE(10) PF_MODE(11) PF_MODE(12) PF_MODE(13) PF_MODE(14) PF_MODE(15)
#undef PF_MODE

// WLED effect metadata: name@sliders;colours;palette;flags (1 = 1D, 2 = 2D, v = sound).
static const char d0[] PROGMEM = "PF Auto show@!;;;12";
static const char d1[] PROGMEM = "PF Sweep@!;;;12";
static const char d2[] PROGMEM = "PF Fire@!;;;12";
static const char d3[] PROGMEM = "PF Shape chase@!;;;12";
static const char d4[] PROGMEM = "PF Ripples@!;;;12";
static const char d5[] PROGMEM = "PF Neon on@!;;;12";
static const char d6[] PROGMEM = "PF Trace@!;;;12";
static const char d7[] PROGMEM = "PF Plasma@!;;;12";
static const char d8[] PROGMEM = "PF Radar@!;;;12";
static const char d9[] PROGMEM = "PF Glitter@!;;;12";
static const char d10[] PROGMEM = "PF Heartbeat@!;;;12";
static const char d11[] PROGMEM = "PF Shockwave@!;;;12";
static const char d12[] PROGMEM = "PF Aurora@!;;;12";
static const char d13[] PROGMEM = "PF Typewriter@!;;;12";
static const char d14[] PROGMEM = "PF Fox & text@!;;;12";
static const char d15[] PROGMEM = "PF Sound shapes@!;;;12v";

}  // namespace pfwled

class PixelFoxUsermod : public Usermod {
 public:
  void setup() override {
    using namespace pfwled;
    uint16_t (*fns[])() = {mode_pf_0, mode_pf_1, mode_pf_2, mode_pf_3, mode_pf_4, mode_pf_5,
                           mode_pf_6, mode_pf_7, mode_pf_8, mode_pf_9, mode_pf_10, mode_pf_11,
                           mode_pf_12, mode_pf_13, mode_pf_14, mode_pf_15};
    const char* data[] = {d0, d1, d2, d3, d4, d5, d6, d7, d8, d9, d10, d11, d12, d13, d14, d15};
    for (int i = 0; i < pixelfox::FX_COUNT; i++) {
      firstId_ = strip.addEffect(255, fns[i], data[i]);
      if (i == 0) autoShowId_ = firstId_;
    }
  }

  // After a new map the 2D grid can be bigger than the old segment, so part
  // of the sign (e.g. the text at the bottom) stays frozen in every effect.
  // With a single segment, keep it covering the whole grid.
  void loop() override {
    if (millis() - lastCheck_ < 3000 || realtimeMode) return;
    lastCheck_ = millis();
    ensureMicOn();
    if (!strip.isMatrix || strip.getSegmentsNum() != 1) return;
    Segment& seg = strip.getSegment(0);
    unsigned W = Segment::maxWidth, H = Segment::maxHeight;
    if (seg.start != 0 || seg.startY != 0 || seg.stop != W || seg.stopY != H) {
      strip.setSegment(0, 0, W, seg.grouping, seg.spacing, UINT16_MAX, 0, H);
      pfwled::forceRebuild = true;
      stateChanged = true;
    }
  }

  void addToJsonInfo(JsonObject& root) override {
    JsonObject user = root["u"];
    if (user.isNull()) user = root.createNestedObject("u");
    JsonArray a = user.createNestedArray(F("Pixel Fox"));
    a.add(pfwled::layout.n ? String(pfwled::layout.parts) + F(" parts") : String(F("ready")));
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
      m.add(F("% (clap: it should jump)"));
    }
  }

  void addToConfig(JsonObject& root) override {
    JsonObject top = root.createNestedObject(F("PixelFox"));
    top[F("textFrom")] = pfwled::textFrom;
    top[F("micOn")] = micOn_;
    top[F("autoShowFx")] = autoShowId_;  // read-only info for the app
  }

  bool readFromConfig(JsonObject& root) override {
    JsonObject top = root[F("PixelFox")];
    bool complete = !top.isNull();
    complete &= getJsonValue(top[F("textFrom")], pfwled::textFrom, 0);
    complete &= getJsonValue(top[F("micOn")], micOn_, true);
    micChecked_ = false;
    pfwled::forceRebuild = true;
    return complete;
  }

  void appendConfigData(Print& s) override {
    s.print(F("addInfo('PixelFox:textFrom',1,'first LED of the text (0 = auto)');"));
    s.print(F("addInfo('PixelFox:micOn',1,'keep the microphone (AudioReactive) on');"));
  }

  uint16_t getId() override { return USERMOD_ID_UNSPECIFIED; }

 private:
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
    doSerializeConfig = true;
  }

  uint32_t lastCheck_ = 0;
  bool micOn_ = true;
  bool micChecked_ = false;
  uint8_t firstId_ = 255;
  uint8_t autoShowId_ = 255;
};
