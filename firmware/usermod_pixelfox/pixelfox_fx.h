// Pixel Fox effects: light effects that follow the real shape of a sign.
//
// Pure C++ (no WLED, no Arduino), so the same code runs in the ESP32
// firmware (usermod_pixelfox.h) and in the PC preview tool
// (firmware/preview/preview.cpp).
//
// The sign is a list of LEDs in strip order, each with an (x, y) spot
// from the camera scan. The strip jumps (a wire) between letters and fox
// polygons, so "parts" are found where the gap to the next LED is large.
// Every effect is a pure function of (LED, time), which keeps RAM use low
// and lets Auto show cross-fade two effects without frame buffers.
//
// Copyright (c) 2026 Quba Laser Lab. Licensed under the EUPL-1.2 (same as
// WLED, which this code is built into).
#pragma once

#include <math.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

namespace pixelfox {

static const float PF_PI = 3.14159265f;

struct Rgb {
  float r, g, b;
};

// ---------------------------------------------------------------- layout

struct Layout {
  int n = 0;            // LEDs on the strip
  float* x = nullptr;   // 0..1 across the sign, NAN = not on the map (view)
  float* y = nullptr;   // 0..aspect, same scale as x (view)
  int16_t* shape = nullptr;  // part number per LED, -1 = not on the map
  float* along = nullptr;    // 0..1 position along its part (strip order, view)
  uint8_t* zone = nullptr;   // 0 = fox / picture, 1 = text
  float aspect = 1;          // height / width
  float cx = 0.5f, cy = 0.5f;  // centre of the sign
  float radius = 0.7f;         // centre to the farthest LED

  int parts = 0;
  float* partX = nullptr;    // centre of each part
  float* partY = nullptr;
  float* partTop = nullptr;
  float* partBottom = nullptr;
  uint16_t* partRank = nullptr;  // order left to right (0 = leftmost)
  uint8_t* partZone = nullptr;   // zone of each part
  int16_t* textRank = nullptr;   // letter number left to right, -1 = not text
  int textParts = 0;             // parts in the text zone

  // Bounds of the fox (zone 0) and the text (zone 1).
  float zoneTop[2] = {0, 0}, zoneBottom[2] = {1, 1};
  float zoneLeft[2] = {0, 0}, zoneRight[2] = {1, 1};
  float zoneCx[2] = {0.5f, 0.5f}, zoneCy[2] = {0.5f, 0.5f};

  // Scan positions before the view options (mirror, order, size).
  float* bx = nullptr;
  float* by = nullptr;
  float* bAlong = nullptr;
  bool vMirror = false, vReverse = false;
  float vZoom = 1;

  bool has(int i) const { return shape[i] >= 0; }

  void clear() {
    free(x); free(y); free(shape); free(along); free(zone);
    free(partX); free(partY); free(partTop); free(partBottom); free(partRank);
    free(partZone); free(textRank); free(bx); free(by); free(bAlong);
    *this = Layout();
  }

  // px/py: position of every LED in any unit (grid cells, photo pixels),
  // NAN when unknown. textFrom: first LED of the text (0 = guess from the
  // shape: the lower part of the sign).
  bool build(int count, const float* px, const float* py, int textFrom = 0,
             float jumpFactor = 2.5f) {
    clear();
    if (count <= 0) return false;
    n = count;
    x = (float*)malloc(sizeof(float) * n);
    y = (float*)malloc(sizeof(float) * n);
    bx = (float*)malloc(sizeof(float) * n);
    by = (float*)malloc(sizeof(float) * n);
    shape = (int16_t*)malloc(sizeof(int16_t) * n);
    along = (float*)malloc(sizeof(float) * n);
    bAlong = (float*)malloc(sizeof(float) * n);
    zone = (uint8_t*)malloc(n);
    if (!x || !y || !bx || !by || !shape || !along || !bAlong || !zone) { clear(); return false; }

    float minX = 1e30f, minY = 1e30f, maxX = -1e30f, maxY = -1e30f;
    int known = 0;
    for (int i = 0; i < n; i++) {
      if (isnan(px[i]) || isnan(py[i])) continue;
      known++;
      if (px[i] < minX) minX = px[i];
      if (px[i] > maxX) maxX = px[i];
      if (py[i] < minY) minY = py[i];
      if (py[i] > maxY) maxY = py[i];
    }
    if (!known) { clear(); return false; }
    float w = maxX - minX;
    if (w < 1e-6f) w = (maxY - minY) > 1e-6f ? (maxY - minY) : 1;
    aspect = (maxY - minY) / w;
    for (int i = 0; i < n; i++) {
      if (isnan(px[i]) || isnan(py[i])) { x[i] = y[i] = NAN; continue; }
      x[i] = (px[i] - minX) / w;
      y[i] = (py[i] - minY) / w;
    }

    // Typical step between strip neighbours (median).
    float* steps = (float*)malloc(sizeof(float) * n);
    int ns = 0, prev = -1;
    for (int i = 0; i < n; i++) {
      if (isnan(x[i])) continue;
      if (prev >= 0) steps[ns++] = hypotf(x[i] - x[prev], y[i] - y[prev]);
      prev = i;
    }
    float typical = 0.01f;
    if (ns) {
      qsort(steps, ns, sizeof(float), [](const void* a, const void* b) {
        float d = *(const float*)a - *(const float*)b;
        return d < 0 ? -1 : d > 0 ? 1 : 0;
      });
      typical = steps[ns / 2] > 1e-6f ? steps[ns / 2] : 1e-6f;
    }
    free(steps);

    // Parts: new part where the strip jumps.
    int part = -1;
    prev = -1;
    for (int i = 0; i < n; i++) {
      shape[i] = -1;
      if (isnan(x[i])) continue;
      if (prev < 0 || hypotf(x[i] - x[prev], y[i] - y[prev]) > typical * jumpFactor) part++;
      shape[i] = part;
      prev = i;
    }
    parts = part + 1;
    // Tiny pieces (1-2 LEDs) join the part before them.
    int* size = (int*)calloc(parts > 0 ? parts : 1, sizeof(int));
    for (int i = 0; i < n; i++) if (shape[i] >= 0) size[shape[i]]++;
    int16_t* remap = (int16_t*)malloc(sizeof(int16_t) * (parts > 0 ? parts : 1));
    int kept = 0;
    for (int s = 0; s < parts; s++) {
      if (size[s] >= 3 || kept == 0) remap[s] = kept++;
      else remap[s] = kept - 1;
    }
    for (int i = 0; i < n; i++) if (shape[i] >= 0) shape[i] = remap[shape[i]];
    free(size);
    free(remap);
    parts = kept;

    partX = (float*)calloc(parts, sizeof(float));
    partY = (float*)calloc(parts, sizeof(float));
    partTop = (float*)malloc(sizeof(float) * parts);
    partBottom = (float*)malloc(sizeof(float) * parts);
    partRank = (uint16_t*)malloc(sizeof(uint16_t) * parts);
    partZone = (uint8_t*)calloc(parts, 1);
    textRank = (int16_t*)malloc(sizeof(int16_t) * parts);
    if (!partX || !partY || !partTop || !partBottom || !partRank || !partZone || !textRank) {
      clear();
      return false;
    }
    // Position along the part, in strip order.
    int* cnt = (int*)calloc(parts, sizeof(int));
    int* seen = (int*)calloc(parts, sizeof(int));
    for (int i = 0; i < n; i++) if (shape[i] >= 0) cnt[shape[i]]++;
    for (int i = 0; i < n; i++) {
      int s = shape[i];
      if (s < 0) { bAlong[i] = 0; continue; }
      bAlong[i] = cnt[s] > 1 ? (float)seen[s] / (float)(cnt[s]) : 0;
      seen[s]++;
    }
    free(seen);
    free(cnt);
    // Zones: fox / picture vs text. Without a split LED, guess: the text
    // is the lower part of the sign.
    float sy = 0;
    for (int i = 0; i < n; i++) if (shape[i] >= 0) sy += y[i];
    float split = sy / known + aspect * 0.12f;
    for (int i = 0; i < n; i++) {
      if (textFrom > 0) zone[i] = i >= textFrom ? 1 : 0;
      else zone[i] = (!isnan(y[i]) && y[i] > split) ? 1 : 0;
    }
    for (int i = n - 1; i >= 0; i--) if (shape[i] >= 0) partZone[shape[i]] = zone[i];
    memcpy(bx, x, sizeof(float) * n);
    memcpy(by, y, sizeof(float) * n);
    vMirror = vReverse = false;
    vZoom = 1;
    applyView();
    return true;
  }

  // View options: mirror = left/right swapped, reverse = parts and outlines
  // run the other way, zoom > 1 = bigger effect.
  void view(bool mirror, bool reverse, float zoom) {
    if (!n || (mirror == vMirror && reverse == vReverse && fabsf(zoom - vZoom) < 1e-4f)) return;
    vMirror = mirror;
    vReverse = reverse;
    vZoom = zoom < 0.2f ? 0.2f : zoom;
    applyView();
  }

 private:
  void applyView() {
    float mx = 0.5f, my = aspect * 0.5f;
    for (int i = 0; i < n; i++) {
      if (shape[i] < 0) { x[i] = y[i] = NAN; along[i] = 0; continue; }
      float X = vMirror ? 1 - bx[i] : bx[i];
      x[i] = mx + (X - mx) / vZoom;
      y[i] = my + (by[i] - my) / vZoom;
      along[i] = vReverse ? fmodf(1.0f - bAlong[i], 1.0f) : bAlong[i];
    }
    int* cnt = (int*)calloc(parts, sizeof(int));
    for (int s = 0; s < parts; s++) {
      partX[s] = partY[s] = 0;
      partTop[s] = 1e30f;
      partBottom[s] = -1e30f;
    }
    for (int z = 0; z < 2; z++) {
      zoneTop[z] = zoneLeft[z] = 1e30f;
      zoneBottom[z] = zoneRight[z] = -1e30f;
    }
    float sx = 0, sy = 0, zsx[2] = {0, 0}, zsy[2] = {0, 0};
    int known = 0, zn[2] = {0, 0};
    for (int i = 0; i < n; i++) {
      int s = shape[i];
      if (s < 0) continue;
      partX[s] += x[i];
      partY[s] += y[i];
      if (y[i] < partTop[s]) partTop[s] = y[i];
      if (y[i] > partBottom[s]) partBottom[s] = y[i];
      if (cnt) cnt[s]++;
      sx += x[i];
      sy += y[i];
      known++;
      int z = zone[i] ? 1 : 0;
      zsx[z] += x[i];
      zsy[z] += y[i];
      zn[z]++;
      if (y[i] < zoneTop[z]) zoneTop[z] = y[i];
      if (y[i] > zoneBottom[z]) zoneBottom[z] = y[i];
      if (x[i] < zoneLeft[z]) zoneLeft[z] = x[i];
      if (x[i] > zoneRight[z]) zoneRight[z] = x[i];
    }
    for (int s = 0; s < parts; s++) {
      int c = cnt && cnt[s] ? cnt[s] : 1;
      partX[s] /= c;
      partY[s] /= c;
    }
    free(cnt);
    for (int z = 0; z < 2; z++) {
      if (!zn[z]) {  // no LEDs in this zone: use the whole sign
        zoneTop[z] = 0; zoneBottom[z] = aspect; zoneLeft[z] = 0; zoneRight[z] = 1;
        zoneCx[z] = 0.5f; zoneCy[z] = aspect * 0.5f;
        continue;
      }
      zoneCx[z] = zsx[z] / zn[z];
      zoneCy[z] = zsy[z] / zn[z];
    }
    // Left-to-right order (a little top-to-bottom too).
    textParts = 0;
    for (int s = 0; s < parts; s++) {
      int r = 0, tr = 0;
      float ks = partX[s] + partY[s] * 0.3f;
      for (int o = 0; o < parts; o++) {
        float ko = partX[o] + partY[o] * 0.3f;
        bool before = ko < ks || (ko == ks && o < s);
        if (before) r++;
        if (before && partZone[o] == 1) tr++;
      }
      partRank[s] = vReverse ? parts - 1 - r : r;
      textRank[s] = partZone[s] == 1 ? tr : -1;
      if (partZone[s] == 1) textParts++;
    }
    if (vReverse)
      for (int s = 0; s < parts; s++)
        if (textRank[s] >= 0) textRank[s] = textParts - 1 - textRank[s];
    cx = known ? sx / known : 0.5f;
    cy = known ? sy / known : 0.5f;
    radius = 0.05f;
    for (int i = 0; i < n; i++) {
      if (shape[i] < 0) continue;
      float d = hypotf(x[i] - cx, y[i] - cy);
      if (d > radius) radius = d;
    }
  }
};

// ---------------------------------------------------------------- helpers

static inline float fract(float v) { return v - floorf(v); }
static inline float clamp01(float v) { return v < 0 ? 0 : v > 1 ? 1 : v; }
static inline float smooth(float v) { v = clamp01(v); return v * v * (3 - 2 * v); }

static inline Rgb hsv(float h, float s, float v) {
  h = fract(h);
  float k = h * 6, f = k - floorf(k);
  float p = v * (1 - s), q = v * (1 - s * f), u = v * (1 - s * (1 - f));
  switch ((int)k % 6) {
    case 0: return {v, u, p};
    case 1: return {q, v, p};
    case 2: return {p, v, u};
    case 3: return {p, q, v};
    case 4: return {u, p, v};
    default: return {v, p, q};
  }
}

static inline Rgb mix(const Rgb& a, const Rgb& b, float m) {
  return {a.r + (b.r - a.r) * m, a.g + (b.g - a.g) * m, a.b + (b.b - a.b) * m};
}

static inline float hash2(int32_t a, int32_t b) {
  uint32_t h = (uint32_t)a * 374761393u + (uint32_t)b * 668265263u;
  h = (h ^ (h >> 13)) * 1274126177u;
  h ^= h >> 16;
  return (h & 0xFFFF) / 65535.0f;
}

// Smooth value noise, 0..1.
static inline float noise2(float x, float y) {
  int xi = (int)floorf(x), yi = (int)floorf(y);
  float xf = x - xi, yf = y - yi;
  float u = xf * xf * (3 - 2 * xf), v = yf * yf * (3 - 2 * yf);
  float a = hash2(xi, yi), b = hash2(xi + 1, yi);
  float c = hash2(xi, yi + 1), d = hash2(xi + 1, yi + 1);
  float top = a + (b - a) * u, bot = c + (d - c) * u;
  return top + (bot - top) * v;
}

// ---------------------------------------------------------------- effects

enum Fx : uint8_t {
  FX_SHOW = 0,
  FX_SWEEP,
  FX_FIRE,
  FX_CHASE,
  FX_RIPPLE,
  FX_NEON,
  FX_TRACE,
  FX_PLASMA,
  FX_RADAR,
  FX_GLITTER,
  FX_HEART,
  FX_SHOCK,
  FX_AURORA,
  FX_TYPE,
  FX_DUO,
  FX_SOUND,
  // v0.7 (new ones always go at the end: WLED numbers effects in this order)
  FX_WINK,
  FX_SPELL,
  FX_RAIN,
  FX_SNOW,
  FX_FIREWORKS,
  FX_LIGHTNING,
  FX_OUTLINE,
  FX_RAINBOW,
  FX_MUSICHEART,
  FX_GLITCH,
  FX_CHILE,
  // v0.22
  FX_NEONTUBE,
  FX_NEONBREATHE,
  // v0.37: more effects that dance to the music
  FX_PULSE,
  FX_BEATFLASH,
  FX_METER,
  FX_BEATRIPPLE,
  FX_COUNT
};

// Names as shown in WLED (prefix keeps them together in the list).
static const char* const FX_NAMES[FX_COUNT] = {
    "PF Auto show", "PF Sweep",    "PF Fire",     "PF Shape chase",
    "PF Ripples",   "PF Neon on",  "PF Trace",    "PF Plasma",
    "PF Radar",     "PF Glitter",  "PF Heartbeat", "PF Shockwave",
    "PF Aurora",    "PF Typewriter", "PF Logo & text", "PF Sound shapes",
    "PF Logo wink",  "PF Spell",    "PF Rain",     "PF Snow",
    "PF Fireworks", "PF Lightning", "PF Outline scan", "PF Rainbow parts",
    "PF Music heart", "PF Glitch", "PF Chile", "PF Neon classic", "PF Neon breathe",
    "PF Sound pulse", "PF Beat flash", "PF Sound meter", "PF Beat ripples"};

static inline bool usesSound(uint8_t fx) {
  return fx == FX_SOUND || fx == FX_MUSICHEART || fx == FX_PULSE || fx == FX_BEATFLASH || fx == FX_METER ||
         fx == FX_BEATRIPPLE;
}

// Sound input (from WLED AudioReactive). bands = 16 FFT bands 0..255.
struct Audio {
  bool valid = false;
  float volume = 0;          // 0..1
  uint8_t bands[16] = {0};
  bool peak = false;         // AudioReactive's own beat flag
};

// Sound levels for the sound effects (v0.9.5): the same numbers WLED's own
// GEQ effect uses, straight from AudioReactive (its AGC / Gain / Squelch
// already level the microphone). The Sensitivity slider only scales them:
// left = 0.5x, middle = 1x, right = 2x.
// Before v0.9.5 every band was stretched to its own loudest level, so with
// a working mic and loud music every part sat near full light (Info showed
// "100% light") and the sign looked the same for every frequency.
static inline float sensGain(float sens) { return powf(4.0f, sens - 0.5f); }
struct AutoGain {
  // Real time (seconds) of the last update: two segments or two Studio
  // clips in the same frame share one update (v0.37; before, each effect's
  // own clock fed it, so two sound effects broke each other's beats).
  float lastNow = -1;
  // GEQ-like bars of the microphone levels: a louder sound shows at once, a
  // quieter one fades in ~0.6 s (like GEQ's falling bars), so the sign does
  // not flicker. Each effect's Sensitivity scales them afterwards.
  float bar[16] = {0};
  // Beat finder: low, middle and high bands each jump clearly above their
  // recent average (avg) and reach a good part of their own loudest level
  // (top, falls slowly). Bass goes first; a mic that hears little bass
  // still gets beats from the middle or the highs (Mamfred 26.12: "the
  // bass is not detected, only mids and highs").
  float avg[3] = {0, 0, 0}, top[3] = {0, 0, 0};
  float lastBeat = -10;
  // Loudest recent level of the bars: quiet mics still light the sign fully
  // ("the brightness is very weak"). Rises at once, falls 0.1 a second, so a
  // loud song is remembered for about 8 s.
  float peak = 0;
  // For the Info page: average light of the bars (0..1) and beats so far.
  float out = 0;
  uint32_t beats = 0;
};
static AutoGain autoGain;
// How fast the remembered loudest level falls (per second) and its floor,
// so near-silence is not blown up to full light.
static const float SOUND_PEAK_FALL = 0.1f, SOUND_PEAK_MIN = 0.12f;

// Updates the shared levels and beats once per real frame ([now] seconds).
static void updateSound(const Audio& a, float now) {
  if (now == autoGain.lastNow) return;   // already done in this frame
  float dt = now - autoGain.lastNow;
  autoGain.lastNow = now;
  if (dt < 0 || dt > 0.5f) dt = 0.03f;
  if (now < autoGain.lastBeat) autoGain.lastBeat = -10;  // clock restarted
  float sum = 0;
  for (int b = 0; b < 16; b++) {
    float v = a.bands[b] / 255.0f;
    float& bar = autoGain.bar[b];
    bar = v > bar ? v : fmaxf(v, bar - dt * 1.6f);       // fall ~0.6 s full height
    sum += bar;
  }
  autoGain.out = sum / 16;
  autoGain.peak = fmaxf(autoGain.out, autoGain.peak - dt * SOUND_PEAK_FALL);
  // Beats on the band groups as the microphone hears them, so loud
  // compressed music still has its kicks.
  static const int from[3] = {0, 4, 10}, to[3] = {4, 10, 16};
  bool hit = a.peak && a.volume > 0.25f;
  for (int g = 0; g < 3; g++) {
    float e = 0;
    for (int b = from[g]; b < to[g]; b++) e += a.bands[b];
    e /= (to[g] - from[g]) * 255.0f;
    float& av = autoGain.avg[g];
    float& tp = autoGain.top[g];
    tp = fmaxf(e, tp - dt * 0.05f);
    // A group that hears almost nothing never makes beats (noise).
    if (tp > 0.08f && e > av * 1.18f + 0.01f && e > tp * 0.55f) hit = true;
    av += (e - av) * fminf(1.0f, dt / 0.6f);
  }
  if (hit && now - autoGain.lastBeat > 0.28f) {
    autoGain.lastBeat = now;
    autoGain.beats++;
  }
}

// Per-frame values shared by all LEDs.
struct Frame {
  float t = 0;
  float amount = 0.5f;   // Intensity slider, 0..1 (density, sensitivity...)
  // ripple
  int rk = 0;
  float rLocal = 0, rAx = 0, rAy = 0, rBx = 0, rBy = 0;
  // chase / neon / typewriter cycle
  float cyc = 0;
  int round = 0;
  // sound
  Audio audio;
  float beatAge = 10;    // seconds since the last beat
  uint32_t beatNo = 0;   // beats so far (a new number = a new beat)
  float level = 0;       // how loud now, 0..1 (average of the GEQ-like bars)
  float bar[16] = {0};   // GEQ-like bars, this effect's Sensitivity applied
  float flash = 0;       // beat flash, 1 on the beat fading in 0.28 s
  float rippleFade = 0;  // beat ripple, fading in 0.7 s
};

static const float RIPPLE_PERIOD = 1.6f;

// [now] = real seconds, the same for every effect drawn in one frame (beats
// and the steady beat without a microphone follow it, not the Speed
// slider). Left out, the effect clock [t] is used (preview tools).
static void prepare(uint8_t fx, const Layout& L, float t, const Audio& a, Frame& f,
                    float amount = 0.5f, float now = -1) {
  if (now < 0) now = t;
  f.t = t;
  f.amount = amount;
  f.audio = a;
  if (fx == FX_RIPPLE || fx == FX_SHOW) {
    int n = L.parts > 0 ? L.parts : 1;
    f.rk = (int)floorf(t / RIPPLE_PERIOD);
    f.rLocal = t - f.rk * RIPPLE_PERIOD;
    int sa = ((f.rk * 7) % n + n) % n, sb = (((f.rk - 1) * 7) % n + n) % n;
    f.rAx = L.partX[sa]; f.rAy = L.partY[sa];
    f.rBx = L.partX[sb]; f.rBy = L.partY[sb];
  }
  if (usesSound(fx) && a.valid) {
    updateSound(a, now);
    // Sensitivity (Intensity slider) only scales what this effect gets.
    const float g = sensGain(amount);
    f.audio.volume = clamp01(a.volume * g);
    for (int b = 0; b < 16; b++) f.audio.bands[b] = (uint8_t)(255 * clamp01(a.bands[b] / 255.0f * g));
    for (int b = 0; b < 16; b++) f.bar[b] = clamp01(autoGain.bar[b] * g);
    f.beatAge = now - autoGain.lastBeat;
    f.beatNo = autoGain.beats;
    // Normalised to the loudest recent level, so the loud parts of the song
    // light the sign fully whatever the mic's gain.
    f.level = clamp01(autoGain.out / fmaxf(autoGain.peak, SOUND_PEAK_MIN) * 0.9f * g);
  } else if (usesSound(fx)) {
    // No microphone: an own steady beat (120 per minute), like Music heart.
    const float period = 0.5f;
    f.beatNo = (uint32_t)floorf(now / period);
    f.beatAge = now - f.beatNo * period;
    f.level = clamp01(0.2f + 0.4f * (0.5f + 0.5f * sinf(now * 0.9f)) + 0.35f * expf(-f.beatAge / 0.18f));
    for (int b = 0; b < 16; b++) f.bar[b] = f.level;
  }
  // Same for every LED: worked out once here instead of per LED.
  f.flash = expf(-f.beatAge / 0.28f);
  f.rippleFade = expf(-f.beatAge / 0.7f);
}

static Rgb pixel(uint8_t fx, const Layout& L, int i, const Frame& f);

static Rgb fxSweep(const Layout& L, int i, float t) {
  float ang = t * 0.15f, ca = cosf(ang), sa = sinf(ang);
  float reach = 1 + L.aspect;
  float p = (fmodf(t * 0.35f, 1.6f) - 0.3f) * reach;
  float proj = (L.x[i] - 0.5f) * ca + (L.y[i] - L.aspect / 2) * sa + reach / 2;
  float d = proj - p;
  float head = expf(-(d * d) / 0.004f);
  float tail = d < 0 ? expf(d / 0.35f) * 0.6f : 0;
  float v = fminf(1, head + tail + 0.16f);
  return hsv(L.x[i] * 0.5f + L.y[i] * 0.3f + t * 0.05f, 1 - head * 0.8f, v);
}

static Rgb fxFire(const Layout& L, int i, float t) {
  int s = L.shape[i];
  float top = L.partTop[s], bottom = L.partBottom[s];
  float local = (L.y[i] - top) / fmaxf(1e-6f, bottom - top);
  float up = local * 0.7f + L.y[i] / fmaxf(1e-6f, L.aspect) * 0.3f;
  float nz = noise2(L.x[i] * 6, L.y[i] * 5 + t * 2.2f) * 0.65f +
             noise2(L.x[i] * 13, L.y[i] * 11 + t * 4.1f) * 0.35f;
  float heat = clamp01(up * 1.15f + nz * 0.9f - 0.55f);
  return {fminf(1, heat * 2.2f), clamp01((heat - 0.35f) * 1.6f), fmaxf(0, (heat - 0.8f) * 2.5f)};
}

static Rgb fxChase(const Layout& L, int i, float t) {
  const float step = 0.18f;
  int n = L.parts;
  float cycle = n * step + 1.5f;
  float tc = fmodf(t, cycle);
  int round = (int)floorf(t / cycle);
  int k = L.partRank[L.shape[i]];
  float on = tc - k * step, v;
  if (on < 0) v = 0.08f;
  else if (on < 0.12f) v = on / 0.12f;
  else v = fmaxf(0.35f, expf(-(on - 0.12f) * 0.9f));
  if (tc > cycle - 1) v *= clamp01(cycle - tc);
  return hsv(round * 0.21f + (float)k / n * 0.6f, (on >= 0 && on < 0.2f) ? 0.3f : 0.85f, v);
}

static Rgb fxRipple(const Layout& L, int i, const Frame& f) {
  auto ring = [&](float cx, float cy, float age) {
    float r = age * 0.55f;
    float d = hypotf(L.x[i] - cx, L.y[i] - cy) - r;
    return expf(-(d * d) / 0.010f) * fmaxf(0, 1 - age / 3.2f);
  };
  float a = ring(f.rAx, f.rAy, f.rLocal), b = ring(f.rBx, f.rBy, f.rLocal + RIPPLE_PERIOD);
  float v = fminf(1, a + b * 0.8f + 0.14f);
  return hsv((a >= b ? f.rk : f.rk - 1) * 0.13f + L.x[i] * 0.1f, 0.8f, v);
}

// Like a neon sign switching on: each part flickers, then glows steady.
static Rgb fxNeon(const Layout& L, int i, float t) {
  const float step = 0.28f, flick = 0.7f;
  int n = L.parts;
  float cycle = n * step + flick + 5.0f;
  float tc = fmodf(t, cycle);
  int round = (int)floorf(t / cycle);
  int s = L.shape[i];
  int k = L.partRank[s];
  float on = tc - k * step, v;
  if (on < 0) v = 0.02f;
  else if (on < flick) {
    // Random flashes, more often the longer it has been on.
    float r = hash2(s * 31 + round, (int)(t * 22));
    v = r < 0.25f + 0.7f * (on / flick) ? 1.0f : 0.06f;
  } else {
    // Steady, with a faint hum.
    v = 0.9f + 0.1f * sinf(t * 50 + s);
  }
  if (tc > cycle - 0.8f) v *= clamp01((cycle - tc) / 0.8f);
  // Classic neon colours: pink, cyan, warm white, lime... per part.
  static const float hues[] = {0.92f, 0.52f, 0.08f, 0.28f, 0.78f, 0.0f};
  float h = hues[(s + round) % 6];
  float sat = (s + round) % 6 == 2 ? 0.45f : 0.9f;
  return hsv(h, sat, v);
}

// Comets run along every part's outline at the same time.
static Rgb fxTrace(const Layout& L, int i, float t) {
  int s = L.shape[i];
  float head = fract(t * 0.45f + s * 0.137f);
  float d = fract(head - L.along[i]);
  float v = expf(-d * 9) + (d > 0.97f ? (d - 0.97f) * 20 : 0);
  return hsv((float)s / L.parts + t * 0.06f, 0.75f - 0.6f * expf(-d * 40), 0.05f + 0.95f * clamp01(v));
}

// Classic demoscene plasma over the whole sign.
static Rgb fxPlasma(const Layout& L, int i, float t) {
  float x = L.x[i] * 6, y = L.y[i] * 6;
  float v = sinf(x + t);
  v += sinf((x * sinf(t * 0.5f) + y * cosf(t * 0.33f)) + t);
  float px = x + 3 * sinf(t * 0.2f), py = y + 3 * cosf(t * 0.33f);
  v += sinf(sqrtf(px * px + py * py + 1) + t);
  v += sinf(y * 0.8f - t * 0.7f);
  float h = v * 0.125f + t * 0.03f;
  float lv = 0.55f + 0.45f * sinf(v * PF_PI);
  return hsv(h, 0.9f, lv);
}

// A radar beam turns around the centre of the sign.
static Rgb fxRadar(const Layout& L, int i, float t) {
  float a = atan2f(L.y[i] - L.cy, L.x[i] - L.cx) / (2 * PF_PI) + 0.5f;
  float d = fract(t * 0.35f - a);
  float v = expf(-d * 7);
  float blip = hash2(i, (int)(t * 0.35f)) > 0.93f && d < 0.5f ? 1 - d * 2 : 0;
  Rgb c = hsv(0.36f + t * 0.01f, 0.85f, 0.04f + 0.96f * v);
  if (blip > 0) c = mix(c, {1, 1, 1}, blip);
  return c;
}

// Soft rainbow with sparkles, like glitter.
static Rgb fxGlitter(const Layout& L, int i, float t) {
  Rgb c = hsv(L.x[i] * 0.6f + L.y[i] * 0.2f + t * 0.08f, 0.85f, 0.32f);
  float r = hash2(i * 7 + 1, (int)(t * 14));
  if (r > 0.965f) {
    float age = fract(t * 14);
    c = mix(c, {1, 1, 1}, 1 - age);
  }
  return c;
}

// The sign beats like a heart (lub-dub), strongest in the middle.
static Rgb fxHeart(const Layout& L, int i, float t) {
  float tp = fmodf(t, 1.1f);
  float b = expf(-powf((tp - 0.05f) / 0.06f, 2)) + 0.6f * expf(-powf((tp - 0.28f) / 0.07f, 2));
  float dist = hypotf(L.x[i] - L.cx, L.y[i] - L.cy) / L.radius;
  float delay = dist * 0.08f;
  float tp2 = fmodf(t - delay + 1.1f, 1.1f);
  b = expf(-powf((tp2 - 0.05f) / 0.06f, 2)) + 0.6f * expf(-powf((tp2 - 0.28f) / 0.07f, 2));
  float v = 0.1f + 0.9f * clamp01(b) * (1 - 0.35f * dist);
  return hsv(0.985f, 0.95f - 0.4f * clamp01(b - 0.8f), v);
}

// Rings shoot out from the centre, each in a new colour.
static Rgb fxShock(const Layout& L, int i, float t) {
  float dist = hypotf(L.x[i] - L.cx, L.y[i] - L.cy) / L.radius;
  const float period = 1.3f;
  Rgb out = {0, 0, 0};
  int k0 = (int)floorf(t / period);
  for (int k = k0 - 1; k <= k0; k++) {
    float age = t - k * period;
    float r = age * 0.75f;
    float d = dist - r;
    float v = expf(-(d * d) / 0.006f) * clamp01(1 - age / 2.2f);
    Rgb c = hsv(k * 0.17f, 0.85f, v);
    out.r = fmaxf(out.r, c.r); out.g = fmaxf(out.g, c.g); out.b = fmaxf(out.b, c.b);
  }
  out.r += 0.02f; out.g += 0.01f; out.b += 0.04f;
  return out;
}

// Northern lights: slow green / purple curtains.
static Rgb fxAurora(const Layout& L, int i, float t) {
  float c = noise2(L.x[i] * 3.0f + t * 0.12f, t * 0.25f);
  float curtain = noise2(L.x[i] * 5 + c * 2, L.y[i] * 1.2f - t * 0.35f);
  float v = 0.08f + 0.92f * powf(curtain, 1.8f);
  float h = 0.36f + 0.42f * noise2(L.x[i] * 1.5f + 10, t * 0.08f);
  return hsv(h, 0.85f, v);
}

// Parts light up one by one in strip order, hold, blink twice, then off.
static Rgb fxType(const Layout& L, int i, float t) {
  const float step = 0.22f;
  int n = L.parts;
  float cycle = n * step + 2.0f + 1.0f + 0.8f;
  float tc = fmodf(t, cycle);
  int round = (int)floorf(t / cycle);
  int s = L.shape[i];
  float on = tc - s * step;
  float v = on < 0 ? 0.03f : on < 0.08f ? 1.0f : 0.85f;  // small flash when it appears
  float end = n * step + 2.0f;
  if (tc > end && tc < end + 1.0f) v = fmodf(tc - end, 0.5f) < 0.25f ? 1.0f : 0.05f;
  if (tc >= end + 1.0f) v = 0.03f;
  return hsv(0.07f + round * 0.31f, round % 3 == 0 ? 0.25f : 0.8f, v);
}

// Fox glows warm and breathes; the text gets a white shine passing over.
static Rgb fxDuo(const Layout& L, int i, float t) {
  if (L.zone[i] == 0) {
    float breathe = 0.55f + 0.35f * sinf(t * 1.3f);
    float sh = noise2(L.x[i] * 8, L.y[i] * 8 + t * 0.8f);
    return hsv(0.05f + 0.04f * sh, 0.95f, clamp01(breathe + 0.25f * sh));
  }
  float p = fmodf(t * 0.5f, 1.8f) - 0.4f;
  float d = L.x[i] + L.y[i] * 0.3f - p;
  float shine = expf(-(d * d) / 0.003f);
  return Rgb{0.55f + 0.45f * shine, 0.55f + 0.45f * shine, 0.5f + 0.5f * shine};
}

// WLED's GEQ drawn with the sign's own shapes: the sign is split into 16
// columns (left = bass, right = treble, rainbow / palette colours from left
// to right); in each column the bar rises from the bottom of the sign as
// high as that band is loud, and every part the bar reaches lights up whole.
// Same sound numbers as GEQ (no own levelling, no white flashes).
static Rgb fxSound(const Layout& L, int i, const Frame& f) {
  if (!f.audio.valid) {
    // Microphone off (AudioReactive disabled): slow, dim blue breathing, so it
    // is clear the sign is NOT hearing anything (no fake beat any more).
    float b = 0.08f + 0.12f * (0.5f + 0.5f * sinf(f.t * 1.2f));
    return Rgb{0.1f * b, 0.3f * b, b};
  }
  int s = L.shape[i];
  int band = (int)(clamp01(L.partX[s]) * 16);
  if (band > 15) band = 15;
  // Height of the part's centre: 0 = bottom of the sign, 1 = top.
  float h = L.aspect > 1e-4f ? 1 - L.partY[s] / L.aspect : 0.5f;
  float bar = f.bar[band];
  float v = bar < 0.03f ? 0 : clamp01((bar - h) / 0.12f + 0.5f);
  return hsv(band / 16.0f * 0.8f, 1.0f, v);
}

// ---------------------------------------------------------------- v0.7 effects

// The fox glows warm and blinks its eyes now and then (a lid sweeps down
// and up over the fox); sometimes a double blink, sometimes a wink (one
// side only). The text stays soft white.
static Rgb fxWink(const Layout& L, int i, float t) {
  if (L.zone[i] == 1) {
    float s = 0.6f + 0.1f * sinf(t * 0.8f + L.x[i] * 4);
    return {s, s * 0.95f, s * 0.85f};
  }
  const float period = 3.2f, dur = 0.32f;
  int k = (int)floorf(t / period);
  float tp = t - k * period;
  auto lidAt = [&](float start) {
    float d = tp - start;
    return (d < 0 || d > dur) ? 0.0f : sinf(d / dur * PF_PI);
  };
  float lid = lidAt(0.2f);
  if (k % 3 == 1) lid = fmaxf(lid, lidAt(0.2f + dur + 0.08f));
  float top = L.zoneTop[0], bottom = L.zoneBottom[0];
  float rel = (L.y[i] - top) / fmaxf(1e-4f, bottom - top);
  float closed = smooth((lid * 1.08f - rel) / 0.08f);
  if (k % 4 == 3) {  // wink: only one side
    bool left = L.x[i] < L.zoneCx[0];
    if (left == ((k / 4) % 2 == 0)) closed = 0;
  }
  float sh = noise2(L.x[i] * 6, L.y[i] * 6 + t * 0.5f);
  return hsv(0.055f + 0.03f * sh, 0.95f, 0.9f * (1 - 0.93f * closed));
}

// The letters light up one by one (spelling the word), each with a white
// pop; then the fox lights up and everything blinks twice.
static Rgb fxSpell(const Layout& L, int i, float t) {
  int s = L.shape[i];
  bool hasText = L.textParts > 0;
  int letters = hasText ? L.textParts : L.parts;
  int idx = hasText ? L.textRank[s] : L.partRank[s];
  const float step = 0.5f;
  float spelled = letters * step;
  float cycle = spelled + 3.2f;
  float tc = fmodf(t, cycle);
  int round = (int)floorf(t / cycle);
  float v, sat = 0.85f, h = 0.08f + round * 0.27f;
  if (idx < 0) {  // the fox: dim glow, bright when the word is complete
    v = tc < spelled ? 0.12f : 0.12f + 0.78f * smooth((tc - spelled) / 0.4f);
    h = 0.06f;
  } else {
    float on = tc - idx * step;
    if (on < 0) v = 0.03f;
    else if (on < 0.15f) { v = 1; sat = 0.05f; }
    else v = 0.9f;
    h += idx * 0.07f;
  }
  float b = tc - spelled - 1.2f;
  if (b > 0 && b < 1.0f) v = fmodf(b, 0.5f) < 0.25f ? 1.0f : 0.06f;
  if (tc > cycle - 0.6f) v *= clamp01((cycle - tc) / 0.6f);
  return hsv(h, sat, v);
}

// Rain: blue drops fall down the sign. Intensity = how much rain.
static Rgb fxRain(const Layout& L, int i, const Frame& f) {
  const int COLS = 30;
  float H = L.aspect + 0.3f;
  int c = (int)floorf(L.x[i] * COLS);
  Rgb out = {0.0f, 0.015f, 0.05f};
  for (int layer = 0; layer < 3; layer++) {
    if (hash2(c * 3 + layer, 7) > 0.25f + 0.75f * f.amount) continue;
    float sp = 0.55f + hash2(c, layer * 17 + 1) * 0.5f;
    float ph = hash2(c + 50, layer * 31 + 2);
    float yd = fract(f.t * sp / H + ph) * H - 0.15f;
    float d = yd - L.y[i];  // > 0: LED above the drop = its tail
    float v = d >= 0 ? expf(-d / 0.07f) : expf(d / 0.012f);
    out.r += 0.25f * v; out.g += 0.5f * v; out.b += 1.0f * v;
  }
  return {clamp01(out.r), clamp01(out.g), clamp01(out.b)};
}

// Snow: white flakes float down and sway. Intensity = how much snow.
static Rgb fxSnow(const Layout& L, int i, const Frame& f) {
  const int COLS = 22;
  float H = L.aspect + 0.2f;
  float xs = L.x[i] + 0.025f * sinf(f.t * 0.7f + L.y[i] * 4);
  int c = (int)floorf(xs * COLS);
  float dx = fract(xs * COLS) - 0.5f;
  float side = expf(-dx * dx / 0.08f);
  Rgb out = {0.03f, 0.04f, 0.09f};
  for (int layer = 0; layer < 2; layer++) {
    if (hash2(c * 5 + layer, 3) > 0.3f + 0.7f * f.amount) continue;
    float sp = 0.07f + hash2(c, layer * 13 + 5) * 0.08f;
    float ph = hash2(c + 90, layer * 29 + 9);
    float yd = fract(f.t * sp / H * 2 + ph) * H - 0.1f;
    float d = L.y[i] - yd;
    float v = expf(-d * d / 0.0012f) * side;
    out.r += v; out.g += v; out.b += v;
  }
  return {clamp01(out.r), clamp01(out.g), clamp01(out.b)};
}

// Fireworks: rockets shoot up from the fox and burst into coloured rings
// of sparks that fall a little. Intensity = how many.
static Rgb fxFireworks(const Layout& L, int i, const Frame& f) {
  float period = 1.5f - 0.9f * f.amount;
  const float rise = 0.6f, life = 1.7f;
  int k0 = (int)floorf(f.t / period);
  Rgb out = {0.01f, 0.01f, 0.02f};
  float sx = L.zoneCx[0], sy = L.zoneBottom[0];
  for (int k = k0 - 2; k <= k0; k++) {
    float start = k * period;
    float age = f.t - start - rise;  // < 0 while the rocket flies
    float bx = 0.12f + 0.76f * hash2(k, 11);
    float byy = L.aspect * (0.08f + 0.5f * hash2(k, 23));
    float h = hash2(k, 37);
    if (age < 0) {
      float p = (age + rise) / rise;
      if (p < 0) continue;
      float rx = sx + (bx - sx) * p, ry = sy + (byy - sy) * p;
      float d2 = (L.x[i] - rx) * (L.x[i] - rx) + (L.y[i] - ry) * (L.y[i] - ry);
      float v = expf(-d2 / 0.0015f);
      out.r += v; out.g += 0.75f * v; out.b += 0.4f * v;
      continue;
    }
    if (age > life) continue;
    float cyy = byy + age * age * 0.05f;  // gravity
    float dist = hypotf(L.x[i] - bx, L.y[i] - cyy);
    float r = 0.45f * (1 - expf(-age * 2.5f));
    float d = dist - r;
    float spark = hash2(i, (int)(f.t * 18) + k * 7) > 0.35f ? 1.0f : 0.35f;
    float fade = clamp01(1 - age / life);
    float v = 1.3f * expf(-d * d / 0.009f) * fade * spark;
    v += age < 0.12f ? expf(-dist * dist / 0.01f) * (1 - age / 0.12f) : 0;  // flash
    Rgb c = hsv(h, age < 0.15f ? 0.2f : 0.85f, clamp01(v));
    out.r += c.r; out.g += c.g; out.b += c.b;
  }
  return {clamp01(out.r), clamp01(out.g), clamp01(out.b)};
}

// Lightning: a dark stormy sign, then a bolt with a few strobe flashes.
// Intensity = how often.
static Rgb fxLightning(const Layout& L, int i, const Frame& f) {
  float cloud = noise2(L.x[i] * 3 + f.t * 0.1f, L.y[i] * 3);
  Rgb out = {0.02f + 0.03f * cloud, 0.02f + 0.04f * cloud, 0.06f + 0.1f * cloud};
  float period = 3.5f - 2.5f * f.amount;
  int k = (int)floorf(f.t / period);
  float age = f.t - k * period - hash2(k, 5) * period * 0.4f;
  if (age < 0 || age > 0.7f) return out;
  float flash = 0;
  if (age < 0.06f) flash = 1;
  else if (age > 0.12f && age < 0.17f) flash = 0.7f;
  else if (age > 0.28f && age < 0.36f) flash = 1;
  else if (age > 0.36f) flash = 0.5f * expf(-(age - 0.36f) / 0.1f);
  float x0 = 0.15f + 0.7f * hash2(k, 9);
  float xb = x0 + (noise2(L.y[i] * 9, k * 3.1f) - 0.5f) * 0.18f + (L.y[i] / fmaxf(0.1f, L.aspect)) * (hash2(k, 4) - 0.5f) * 0.2f;
  float bolt = expf(-(L.x[i] - xb) * (L.x[i] - xb) / 0.0008f);
  float v = flash * (0.25f + 0.75f * bolt);
  out.r += 0.8f * v; out.g += 0.85f * v; out.b += 1.0f * v;
  return {clamp01(out.r), clamp01(out.g), clamp01(out.b)};
}

// Outline scan: a white "pen" draws the outline of each part, one part
// after another (left to right), the drawn line stays in colour; then the
// whole sign shines and fades.
static Rgb fxOutline(const Layout& L, int i, float t) {
  int n = L.parts;
  float step = fminf(0.6f, 10.0f / fmaxf(1, n));
  float drawn = n * step;
  float cycle = drawn + 3.0f;
  float tc = fmodf(t, cycle);
  int round = (int)floorf(t / cycle);
  int k = L.partRank[L.shape[i]];
  float p = (tc - k * step) / step;  // 0..1 while this part is drawn
  float a = L.along[i];
  Rgb col = hsv(round * 0.19f + (float)k / fmaxf(1, n) * 0.35f, 0.85f, 0.8f);
  Rgb out;
  if (p < 0) out = {0.01f, 0.01f, 0.02f};
  else if (p < 1 && a > p) out = {0.01f, 0.01f, 0.02f};
  else out = col;
  if (p >= 0 && p < 1.15f) {
    float d = p - a;
    if (d >= 0) out = mix(out, Rgb{1, 1, 1}, expf(-d / 0.05f));
  }
  float shine = tc - drawn;
  if (shine > 0 && shine < 1.0f) out = mix(out, Rgb{1, 1, 1}, 0.6f * (1 - shine));
  if (tc > cycle - 0.8f) {
    float m = clamp01((cycle - tc) / 0.8f);
    out = {out.r * m, out.g * m, out.b * m};
  }
  return out;
}

// Rainbow by parts: every part one solid colour, the colours roll through
// the parts. Intensity = how many colours at once.
static Rgb fxRainbow(const Layout& L, int i, const Frame& f) {
  int k = L.partRank[L.shape[i]];
  float spread = 0.15f + 0.85f * f.amount;
  float h = (float)k / fmaxf(1, L.parts) * spread - f.t * 0.12f;
  return hsv(h, 0.92f, 0.9f);
}

// Heart that beats with the music (each beat = lub-dub from the centre).
// Without a microphone it beats on its own.
static Rgb fxMusicHeart(const Layout& L, int i, const Frame& f) {
  float dist = hypotf(L.x[i] - L.cx, L.y[i] - L.cy) / L.radius;
  float age;
  if (f.audio.valid) age = f.beatAge;
  else age = fmodf(f.t, 0.9f);
  age -= dist * 0.08f;
  float b = 0;
  if (age >= 0) b = expf(-age / 0.16f) + 0.5f * expf(-powf((age - 0.22f) / 0.06f, 2));
  float glow = f.audio.valid ? 0.06f + 0.25f * f.audio.volume : 0.1f;
  float v = clamp01(glow + 0.9f * clamp01(b) * (1 - 0.3f * dist));
  return hsv(0.975f + 0.02f * dist, 0.95f - 0.45f * clamp01(b - 0.85f), v);
}

// Glitch: calm cyan / magenta sign that breaks up now and then (parts
// drop out, swap colour, flash white, stripes). Intensity = how often.
static Rgb fxGlitch(const Layout& L, int i, const Frame& f) {
  int s = L.shape[i];
  Rgb base = L.zone[i] ? hsv(0.83f, 0.8f, 0.75f) : hsv(0.5f, 0.85f, 0.75f);
  int slot = (int)floorf(f.t * 9);
  bool glitch = hash2(slot, 3) < 0.08f + 0.4f * f.amount;
  if (!glitch) return base;
  float r = hash2(s * 13 + slot, 17);
  if (r < 0.25f) return {0, 0, 0};
  if (r < 0.4f) return hsv(hash2(s, slot), 0.9f, 0.9f);
  if (r < 0.48f) return {1, 1, 1};
  int band = (int)floorf(L.y[i] * 14 + hash2(slot, 9) * 5);
  if (hash2(band, slot) < 0.5f) return {base.b, base.r * 0.3f, base.g};
  if (hash2(slot, 21) < 0.1f) return {1 - base.r, 1 - base.g, 1 - base.b};
  return base;
}

// Chile: the flag (blue square with a white star, white, red) waving over
// the sign.
static Rgb fxChile(const Layout& L, int i, float t) {
  float wave = sinf(L.x[i] * 7 - t * 2.5f);
  float yy = L.y[i] / fmaxf(0.05f, L.aspect) + 0.05f * wave;
  float shade = 0.78f + 0.22f * sinf(L.x[i] * 7 - t * 2.5f + 1.2f);
  Rgb c;
  if (yy < 0.5f) {
    if (L.x[i] < 0.34f) {
      float sx = L.x[i] - 0.17f, sy = (yy - 0.25f) * fmaxf(0.05f, L.aspect);
      float d = hypotf(sx, sy);
      float ang = atan2f(sy, sx);
      float star = 0.035f + 0.025f * cosf(5 * (ang + PF_PI / 2));
      c = d < star ? Rgb{1, 1, 1} : Rgb{0.0f, 0.18f, 0.7f};
    } else {
      c = {1, 1, 1};
    }
  } else {
    c = {0.9f, 0.0f, 0.06f};
  }
  float tw = hash2(i, (int)(t * 6)) > 0.985f ? 0.3f : 0;
  return {clamp01(c.r * shade + tw), clamp01(c.g * shade + tw), clamp01(c.b * shade + tw)};
}

// Classic neon tube colours (hue, saturation): pink for the logo, cyan for
// the text, like most two-colour neon signs. Palette and Color shift in
// WLED change them.
static const float NEON_HUE[] = {0.92f, 0.52f};
static const float NEON_SAT[] = {0.85f, 0.85f};

static inline Rgb neonColour(const Layout& L, int part, float v) {
  int k = L.partZone[part] ? 1 : 0;
  // A lit tube looks whiter in the middle: less colour when bright.
  return hsv(NEON_HUE[k], NEON_SAT[k] * (1 - 0.15f * v), v);
}

// A real neon sign at night: every part steady in its own tube colour with
// a faint hum, one "broken" letter that sputters now and then, and a rare
// dip when the transformer struggles. Intensity = how often it sputters.
static Rgb fxNeonTube(const Layout& L, int i, const Frame& f) {
  const float window = 6.0f;
  int s = L.shape[i];
  int n = L.parts > 0 ? L.parts : 1;
  float t = f.t;
  int w = (int)floorf(t / window);
  float v = 0.9f + 0.06f * sinf(t * 47 + s * 1.7f) + 0.04f * (hash2(s, (int)(t * 30)) - 0.5f);
  int broken = (int)(hash2(w, 77) * n) % n;
  if (s == broken && hash2(w, 13) < 0.25f + 0.75f * f.amount) {
    // Bursts of flicker inside the window, dark or dim between flashes.
    float in = t - w * window;
    bool burst = in > 1.0f && in < 1.0f + 2.5f * hash2(w, 21) + 0.4f;
    if (burst && hash2(w * 131 + s, (int)(t * 18)) < 0.45f) v = 0.04f;
  }
  // Rare short dip of the whole sign.
  int d = (int)floorf(t / 2.2f);
  float dt = t - d * 2.2f;
  if (hash2(d, 41) < 0.08f * f.amount && dt < 0.12f) v *= 0.35f;
  return neonColour(L, s, clamp01(v));
}

// Slow breathing glow in neon colours. Intensity = how much the breath
// travels across the sign (0 = all parts together).
static Rgb fxNeonBreathe(const Layout& L, int i, const Frame& f) {
  const float period = 4.2f;
  int s = L.shape[i];
  float n = L.parts > 1 ? (float)(L.parts - 1) : 1.0f;
  float phase = f.amount * (float)L.partRank[s] / n;
  float b = 0.5f - 0.5f * cosf(2 * PF_PI * (f.t / period - phase));
  float v = 0.15f + 0.85f * b * b;
  return neonColour(L, s, v);
}

// ---------------------------------------------------------------- v0.37 sound

// Height of LED i: 0 = bottom of the sign, 1 = top. A flat sign (one row,
// or a strip without a map) uses left -> right instead.
static inline float heightOf(const Layout& L, int i) {
  return L.aspect > 0.05f ? clamp01(1 - L.y[i] / L.aspect) : clamp01(L.x[i]);
}

// The whole sign breathes with the music: louder = brighter, the light
// starts in the centre; every beat moves the colour a step on.
// Intensity = sensitivity.
static Rgb fxPulse(const Layout& L, int i, const Frame& f) {
  float dist = hypotf(L.x[i] - L.cx, L.y[i] - L.cy) / fmaxf(1e-4f, L.radius);
  float v = clamp01(0.05f + 1.15f * f.level - 0.45f * dist * (1 - f.level));
  float hue = f.beatNo * 0.09f + f.t * 0.02f + dist * 0.08f;
  return hsv(hue, 0.95f, v);
}

// Every beat gives each part a new colour and a bright flash that fades.
// Intensity = sensitivity.
static Rgb fxBeatFlash(const Layout& L, int i, const Frame& f) {
  int s = L.shape[i];
  const float flash = f.flash;
  float hue = hash2(s * 7 + 3, (int32_t)f.beatNo);
  return hsv(hue, 0.9f - 0.4f * flash * flash, clamp01(0.25f + 0.25f * f.level + 0.75f * flash));
}

// Volume meter over the whole sign: the light rises from the bottom as
// high as the music is loud, green -> yellow -> red, with a white line
// at the top. Intensity = sensitivity.
static Rgb fxMeter(const Layout& L, int i, const Frame& f) {
  float h = heightOf(L, i);
  float lit = f.level > 0.03f ? smooth((f.level - h) / 0.06f + 0.5f) : 0.0f;  // dark in silence
  float top = expf(-powf((h - f.level) / 0.025f, 2)) * (f.level > 0.03f ? 1 : 0);
  Rgb c = hsv(0.33f - 0.33f * h, 1.0f, 0.06f + 0.94f * lit);
  return mix(c, Rgb{1, 1, 1}, clamp01(top * 0.8f));
}

// Each beat throws a ring of colour out from one part of the sign.
// Intensity = sensitivity.
static Rgb fxBeatRipple(const Layout& L, int i, const Frame& f) {
  int n = L.parts > 0 ? L.parts : 1;
  int from = (int)(hash2((int32_t)f.beatNo, 91) * n) % n;
  float d = hypotf(L.x[i] - L.partX[from], L.y[i] - L.partY[from]);
  float r = f.beatAge * 1.1f;
  // Wide ring with a soft glow behind it: readable on a sign of a few
  // LEDs per row as well as on a dense one.
  float ring = expf(-powf((d - r) / 0.12f, 2)) * f.rippleFade;
  float inside = d < r ? 0.35f * f.rippleFade : 0.0f;
  float hue = hash2((int32_t)f.beatNo, 5);
  return hsv(hue + d * 0.2f, 0.9f, clamp01(0.15f + 0.35f * f.level + inside + ring));
}

static const uint8_t SHOW_LIST[] = {FX_SWEEP, FX_NEON, FX_CHASE, FX_PLASMA, FX_FIRE, FX_TRACE,
                                    FX_RIPPLE, FX_AURORA, FX_SHOCK, FX_TYPE, FX_GLITTER, FX_RADAR,
                                    FX_DUO, FX_HEART, FX_WINK, FX_FIREWORKS, FX_OUTLINE, FX_SPELL,
                                    FX_RAINBOW, FX_SNOW, FX_LIGHTNING, FX_GLITCH, FX_NEONTUBE,
                                    FX_NEONBREATHE};
static const float SHOW_HOLD = 9.0f, SHOW_FADE = 1.5f;

static Rgb pixel(uint8_t fx, const Layout& L, int i, const Frame& f) {
  if (!L.has(i)) return {0, 0, 0};
  float t = f.t;
  switch (fx) {
    case FX_SWEEP: return fxSweep(L, i, t);
    case FX_FIRE: return fxFire(L, i, t);
    case FX_CHASE: return fxChase(L, i, t);
    case FX_RIPPLE: return fxRipple(L, i, f);
    case FX_NEON: return fxNeon(L, i, t);
    case FX_TRACE: return fxTrace(L, i, t);
    case FX_PLASMA: return fxPlasma(L, i, t);
    case FX_RADAR: return fxRadar(L, i, t);
    case FX_GLITTER: return fxGlitter(L, i, t);
    case FX_HEART: return fxHeart(L, i, t);
    case FX_SHOCK: return fxShock(L, i, t);
    case FX_AURORA: return fxAurora(L, i, t);
    case FX_TYPE: return fxType(L, i, t);
    case FX_DUO: return fxDuo(L, i, t);
    case FX_SOUND: return fxSound(L, i, f);
    case FX_WINK: return fxWink(L, i, t);
    case FX_SPELL: return fxSpell(L, i, t);
    case FX_RAIN: return fxRain(L, i, f);
    case FX_SNOW: return fxSnow(L, i, f);
    case FX_FIREWORKS: return fxFireworks(L, i, f);
    case FX_LIGHTNING: return fxLightning(L, i, f);
    case FX_OUTLINE: return fxOutline(L, i, t);
    case FX_RAINBOW: return fxRainbow(L, i, f);
    case FX_MUSICHEART: return fxMusicHeart(L, i, f);
    case FX_GLITCH: return fxGlitch(L, i, f);
    case FX_CHILE: return fxChile(L, i, t);
    case FX_NEONTUBE: return fxNeonTube(L, i, f);
    case FX_NEONBREATHE: return fxNeonBreathe(L, i, f);
    case FX_PULSE: return fxPulse(L, i, f);
    case FX_BEATFLASH: return fxBeatFlash(L, i, f);
    case FX_METER: return fxMeter(L, i, f);
    case FX_BEATRIPPLE: return fxBeatRipple(L, i, f);
    case FX_SHOW: {
      const int count = sizeof(SHOW_LIST);
      const float slot = SHOW_HOLD + SHOW_FADE;
      int k = (int)floorf(t / slot);
      float in = t - k * slot;
      // Each effect starts its own clock when it comes on.
      Frame g = f;
      g.t = in;
      Rgb a = pixel(SHOW_LIST[k % count], L, i, g);
      if (in < SHOW_HOLD) return a;
      Frame h = f;
      h.t = in - SHOW_HOLD;
      Rgb b = pixel(SHOW_LIST[(k + 1) % count], L, i, h);
      return mix(a, b, smooth((in - SHOW_HOLD) / SHOW_FADE));
    }
    default: return {0, 0, 0};
  }
}

// Options from WLED's sliders and checkboxes, the same for every PF effect.
struct Options {
  float hueShift = 0;  // 0..1, turns every colour around the colour wheel
  uint8_t zone = 0;    // 0 = whole sign, 1 = logo (picture) only, 2 = text only
};

static inline Rgb shiftHue(const Rgb& c, float shift) {
  if (shift <= 0.001f || shift >= 0.999f) return c;
  float mx = fmaxf(c.r, fmaxf(c.g, c.b)), mn = fminf(c.r, fminf(c.g, c.b));
  float d = mx - mn;
  if (d < 1e-5f) return c;
  float h;
  if (mx == c.r) h = (c.g - c.b) / d / 6;
  else if (mx == c.g) h = ((c.b - c.r) / d + 2) / 6;
  else h = ((c.r - c.g) / d + 4) / 6;
  return hsv(h + shift, d / mx, mx);
}

// Colour of c as a palette position (hue 0..1) and brightness (0..1).
static inline void hueValue(const Rgb& c, float& h, float& v) {
  float mx = fmaxf(c.r, fmaxf(c.g, c.b)), mn = fminf(c.r, fminf(c.g, c.b));
  float d = mx - mn;
  v = mx;
  if (d < 1e-5f) { h = 0; return; }
  if (mx == c.r) h = fract((c.g - c.b) / d / 6);
  else if (mx == c.g) h = ((c.b - c.r) / d + 2) / 6;
  else h = ((c.r - c.g) / d + 4) / 6;
}

// One LED with the options applied.
static inline Rgb render(uint8_t fx, const Layout& L, int i, const Frame& f, const Options& o) {
  if (!L.has(i)) return {0, 0, 0};
  if (o.zone == 1 && L.zone[i] != 0) return {0, 0, 0};
  if (o.zone == 2 && L.zone[i] != 1) return {0, 0, 0};
  return shiftHue(pixel(fx, L, i, f), o.hueShift);
}

// Gamma 2.2: 0..1 -> 0..255 (LEDs look more natural).
static inline uint8_t toByte(float v) {
  v = clamp01(v);
  return (uint8_t)(powf(v, 2.2f) * 255.0f + 0.5f);
}

}  // namespace pixelfox
