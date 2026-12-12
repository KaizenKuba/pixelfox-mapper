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
  float* x = nullptr;   // 0..1 across the sign, NAN = not on the map
  float* y = nullptr;   // 0..aspect, same scale as x
  int16_t* shape = nullptr;  // part number per LED, -1 = not on the map
  float* along = nullptr;    // 0..1 position along its part (strip order)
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

  bool has(int i) const { return shape[i] >= 0; }

  void clear() {
    free(x); free(y); free(shape); free(along); free(zone);
    free(partX); free(partY); free(partTop); free(partBottom); free(partRank);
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
    shape = (int16_t*)malloc(sizeof(int16_t) * n);
    along = (float*)malloc(sizeof(float) * n);
    zone = (uint8_t*)malloc(n);
    if (!x || !y || !shape || !along || !zone) { clear(); return false; }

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
    int* cnt = (int*)calloc(parts, sizeof(int));
    for (int s = 0; s < parts; s++) { partTop[s] = 1e30f; partBottom[s] = -1e30f; }
    float sx = 0, sy = 0;
    for (int i = 0; i < n; i++) {
      int s = shape[i];
      if (s < 0) continue;
      partX[s] += x[i];
      partY[s] += y[i];
      if (y[i] < partTop[s]) partTop[s] = y[i];
      if (y[i] > partBottom[s]) partBottom[s] = y[i];
      cnt[s]++;
      sx += x[i];
      sy += y[i];
    }
    for (int s = 0; s < parts; s++) { partX[s] /= cnt[s]; partY[s] /= cnt[s]; }
    // Position along the part, in strip order.
    int* seen = (int*)calloc(parts, sizeof(int));
    for (int i = 0; i < n; i++) {
      int s = shape[i];
      if (s < 0) { along[i] = 0; continue; }
      along[i] = cnt[s] > 1 ? (float)seen[s] / (float)(cnt[s]) : 0;
      seen[s]++;
    }
    free(seen);
    free(cnt);
    // Left-to-right order (a little top-to-bottom too).
    for (int s = 0; s < parts; s++) {
      int r = 0;
      float ks = partX[s] + partY[s] * 0.3f;
      for (int o = 0; o < parts; o++) {
        float ko = partX[o] + partY[o] * 0.3f;
        if (ko < ks || (ko == ks && o < s)) r++;
      }
      partRank[s] = r;
    }
    cx = sx / known;
    cy = sy / known;
    radius = 0.05f;
    for (int i = 0; i < n; i++) {
      if (shape[i] < 0) continue;
      float d = hypotf(x[i] - cx, y[i] - cy);
      if (d > radius) radius = d;
    }
    // Zones: fox / picture vs text. Without a split LED, guess: the text
    // is the lower part of the sign.
    float split = cy + aspect * 0.12f;
    for (int i = 0; i < n; i++) {
      if (textFrom > 0) zone[i] = i >= textFrom ? 1 : 0;
      else zone[i] = (!isnan(y[i]) && y[i] > split) ? 1 : 0;
    }
    return true;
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
  FX_COUNT
};

// Names as shown in WLED (prefix keeps them together in the list).
static const char* const FX_NAMES[FX_COUNT] = {
    "PF Auto show", "PF Sweep",    "PF Fire",     "PF Shape chase",
    "PF Ripples",   "PF Neon on",  "PF Trace",    "PF Plasma",
    "PF Radar",     "PF Glitter",  "PF Heartbeat", "PF Shockwave",
    "PF Aurora",    "PF Typewriter", "PF Fox & text", "PF Sound shapes"};

// Sound input (from WLED AudioReactive). bands = 16 FFT bands 0..255.
struct Audio {
  bool valid = false;
  float volume = 0;          // 0..1
  uint8_t bands[16] = {0};
};

// Sound levels for the sound effects, per band (and the volume):
// - "floor" follows the background noise (drops fast, rises slowly), so a
//   quiet room, a fan or the mic's own hiss stays dark;
// - "peak" follows the loudest recent sound and slowly forgets it, so quiet
//   and loud music both use the whole brightness range, and the treble
//   bands (the letters on the right) react as much as the bass.
// Only sound clearly above the noise floor lights the sign.
struct SoundLevel {
  float floor = 0.05f, peak = 0.3f;
  float step(float x, float dt) {
    if (x < floor) floor += (x - floor) * fminf(1.0f, dt / 0.3f);   // fall in ~0.3 s
    else floor += (x - floor) * fminf(1.0f, dt / 10.0f);            // rise in ~10 s
    peak = fmaxf(x, peak * expf(-dt / 6.0f));
    float range = fmaxf(peak - floor, 0.10f);                         // never blow up noise
    return clamp01((x - floor - 0.03f) / range);
  }
};
struct AutoGain {
  SoundLevel band[16], vol;
  float lastT = 0;
};
static AutoGain autoGain;

static void applyAutoGain(Audio& a, float t) {
  float dt = t - autoGain.lastT;
  autoGain.lastT = t;
  if (dt < 0 || dt > 0.5f) dt = 0.03f;
  a.volume = autoGain.vol.step(a.volume, dt);
  for (int b = 0; b < 16; b++) a.bands[b] = (uint8_t)(255 * autoGain.band[b].step(a.bands[b] / 255.0f, dt));
}

// Per-frame values shared by all LEDs.
struct Frame {
  float t = 0;
  // ripple
  int rk = 0;
  float rLocal = 0, rAx = 0, rAy = 0, rBx = 0, rBy = 0;
  // chase / neon / typewriter cycle
  float cyc = 0;
  int round = 0;
  // sound
  Audio audio;
};

static const float RIPPLE_PERIOD = 1.6f;

static void prepare(uint8_t fx, const Layout& L, float t, const Audio& a, Frame& f) {
  f.t = t;
  f.audio = a;
  if (fx == FX_RIPPLE || fx == FX_SHOW) {
    int n = L.parts > 0 ? L.parts : 1;
    f.rk = (int)floorf(t / RIPPLE_PERIOD);
    f.rLocal = t - f.rk * RIPPLE_PERIOD;
    int sa = ((f.rk * 7) % n + n) % n, sb = (((f.rk - 1) * 7) % n + n) % n;
    f.rAx = L.partX[sa]; f.rAy = L.partY[sa];
    f.rBx = L.partX[sb]; f.rBy = L.partY[sb];
  }
  if (fx == FX_SOUND && a.valid) applyAutoGain(f.audio, t);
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

// Each part is tied to one sound band (left = bass, right = treble).
static Rgb fxSound(const Layout& L, int i, const Frame& f) {
  if (!f.audio.valid) {
    // Microphone off (AudioReactive disabled): slow, dim blue breathing, so it
    // is clear the sign is NOT hearing anything (no fake beat any more).
    float b = 0.08f + 0.12f * (0.5f + 0.5f * sinf(f.t * 1.2f));
    return Rgb{0.1f * b, 0.3f * b, b};
  }
  int s = L.shape[i];
  int k = L.partRank[s];
  int band = L.parts > 1 ? (k * 15) / (L.parts - 1) : 0;
  float lvl = f.audio.bands[band] / 255.0f;
  float v = 0.05f + 0.95f * clamp01(lvl * (0.6f + f.audio.volume));
  return hsv(band / 16.0f * 0.8f + f.t * 0.02f, 0.9f - 0.5f * clamp01(lvl - 0.8f), v);
}

static const uint8_t SHOW_LIST[] = {FX_SWEEP, FX_NEON, FX_CHASE, FX_PLASMA, FX_FIRE, FX_TRACE,
                                    FX_RIPPLE, FX_AURORA, FX_SHOCK, FX_TYPE, FX_GLITTER, FX_RADAR,
                                    FX_DUO, FX_HEART};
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

// Gamma 2.2: 0..1 -> 0..255 (LEDs look more natural).
static inline uint8_t toByte(float v) {
  v = clamp01(v);
  return (uint8_t)(powf(v, 2.2f) * 255.0f + 0.5f);
}

}  // namespace pixelfox
