// Pixel Fox designer: effects made from a few settings, like the
// "Properties" panel of pro LED designers. A design = a list of colours,
// how they change (over the sign, over time, per wave, at random), a wave
// shape repeated along the clip's direction (saw, sine, pulse, comet,
// sparkle, twinkle, noise, strobe...), plus breathing and a background.
// The clip adds direction, motion, size, angle, mirror, fades and zone.
//
// Stored in /pfstudio.bin as a tiny "picture" of mode 3 (1 column, 16
// rows = 48 bytes, layout below), so old boards just skip it.
//
//   0 version (1)        1 colours (1..8)     2 colour mode   3 blend (0 soft, 1 hard)
//   4 colour speed       5 wave               6 repeat (tenths of waves over the zone)
//   7 width              8 spacing            9 randomness   10 breathe depth
//  11 breathe rate      12 background (0 black, 1 colour)   13..15 background RGB
//  16..39 colours RGB x 8                    40 sparkle/strobe speed
//  41 reserved ... 47
//
// Copyright (c) 2026 Quba Laser Lab. EUPL-1.2 (same as WLED).
#pragma once

#include "pixelfox_fx.h"

namespace pixelfox {

static const int DESIGN_BYTES = 48;
static const int DESIGN_MAX_COLORS = 8;

enum DesignColorMode : uint8_t {
  DC_LOCATION = 0,  // colours spread over the sign (along the direction)
  DC_TIME = 1,      // the whole zone changes colour over time
  DC_WAVE = 2,      // every wave has the next colour
  DC_RANDOM = 3,    // every wave / LED a colour from the list at random
};

enum DesignWave : uint8_t {
  DW_SOLID = 0,     // full colour
  DW_SAW = 1,       // ramp up, sharp end ("spear")
  DW_SAW_DOWN = 2,  // sharp start, fades out
  DW_TRIANGLE = 3,
  DW_SINE = 4,      // soft waves
  DW_PULSE = 5,     // bars (width = how wide)
  DW_COMET = 6,     // bright head, tail (width = tail length)
  DW_SPARKLE = 7,   // random flashes (width = how many)
  DW_TWINKLE = 8,   // stars fading in and out (width = how many)
  DW_NOISE = 9,     // flowing clouds (fire, plasma, water)
  DW_STROBE = 10,   // whole zone flashes (width = on time)
  DW_COUNT
};

struct Design {
  uint8_t colors = 2;
  Rgb col[DESIGN_MAX_COLORS];
  uint8_t colorMode = DC_LOCATION, blend = 0, colorSpeed = 0;
  uint8_t wave = DW_SOLID, repeat = 10, width = 128, spacing = 0, random = 0;
  uint8_t breathe = 0, breatheRate = 10;
  bool bgOn = false;
  Rgb bg = {0, 0, 0};
  uint8_t flash = 128;  // sparkle / twinkle / noise / strobe speed
};

static inline bool designRead(const uint8_t* p, int len, Design& d) {
  if (!p || len < DESIGN_BYTES || p[0] != 1) return false;
  d.colors = p[1] < 1 ? 1 : p[1] > DESIGN_MAX_COLORS ? DESIGN_MAX_COLORS : p[1];
  d.colorMode = p[2] & 3;
  d.blend = p[3];
  d.colorSpeed = p[4];
  d.wave = p[5] < DW_COUNT ? p[5] : DW_SOLID;
  d.repeat = p[6];
  d.width = p[7];
  d.spacing = p[8];
  d.random = p[9];
  d.breathe = p[10];
  d.breatheRate = p[11];
  d.bgOn = p[12] != 0;
  d.bg = {p[13] / 255.0f, p[14] / 255.0f, p[15] / 255.0f};
  for (int k = 0; k < DESIGN_MAX_COLORS; k++) {
    const uint8_t* c = p + 16 + k * 3;
    d.col[k] = {c[0] / 255.0f, c[1] / 255.0f, c[2] / 255.0f};
  }
  d.flash = p[40];
  return true;
}

// Colour at c (0..1) from the list. wrap = the list runs round (last ->
// first), as needed when the colours move.
static inline Rgb designColor(const Design& d, float c, bool wrap) {
  int n = d.colors;
  if (n == 1) return d.col[0];
  c = wrap ? c - floorf(c) : (c < 0 ? 0 : c > 0.99999f ? 0.99999f : c);
  float x = wrap ? c * n : c * (n - 1);
  int a = (int)floorf(x);
  float m = x - a;
  if (a >= n) a = n - 1;
  int b = wrap ? (a + 1) % n : (a + 1 < n ? a + 1 : n - 1);
  return mix(d.col[a], d.col[b], smooth(m));
}

// Hard colour steps: colour k of the list for c in 0..1.
static inline Rgb designStep(const Design& d, float c, bool wrap = true) {
  c = wrap ? c - floorf(c) : (c < 0 ? 0 : c > 0.99999f ? 0.99999f : c);
  int k = (int)(c * d.colors);
  return d.col[k >= d.colors ? d.colors - 1 : k];
}

// One LED of a design. u = place along the clip's direction (already
// shifted / moved, may be outside 0..1), uc = place for the colours
// (shifted the same way), led = LED number, t = seconds in the clip.
// Returns the colour; light = how lit it is (for "add light" layering).
static inline Rgb designPixel(const Design& d, float u, int led, float t, bool moving) {
  float reps = d.repeat ? d.repeat / 10.0f : 0.1f;
  float x = u * reps;
  float wi = floorf(x);
  int waveIdx = (int)wi;
  float f = x - wi;
  float rnd = d.random / 255.0f;
  float width = d.width / 255.0f;
  float flashHz = 0.5f + d.flash / 255.0f * 14.5f;  // 0.5 .. 15 per second

  // Randomness shifts every wave a bit and makes some dimmer.
  float waveGain = 1;
  if (rnd > 0 && d.wave != DW_SPARKLE && d.wave != DW_TWINKLE && d.wave != DW_NOISE) {
    f += (hash2(waveIdx, 17) - 0.5f) * rnd;
    f -= floorf(f);
    waveGain = 1 - rnd * 0.7f * hash2(waveIdx, 91);
  }
  // Spacing: dark gap after each wave (0 .. 4x the wave).
  float gap = d.spacing / 64.0f;
  float g = f * (1 + gap);
  float v;
  if (g > 1 && d.wave != DW_SOLID && d.wave != DW_SPARKLE && d.wave != DW_TWINKLE &&
      d.wave != DW_NOISE && d.wave != DW_STROBE) {
    v = 0;
  } else {
    if (g > 1) g = 1;
    switch (d.wave) {
      case DW_SAW: v = g * g; break;
      case DW_SAW_DOWN: v = (1 - g) * (1 - g); break;
      case DW_TRIANGLE: v = 1 - fabsf(2 * g - 1); break;
      case DW_SINE: v = 0.5f - 0.5f * cosf(g * 6.2831853f); break;
      case DW_PULSE: {
        float w = 0.05f + width * 0.9f;
        v = g > 0.5f - w / 2 && g < 0.5f + w / 2 ? 1.0f : 0.0f;
        break;
      }
      case DW_COMET: {
        float w = 0.05f + width * 0.95f;
        v = g < 1 - w ? 0 : powf((g - (1 - w)) / w, 2.2f);
        break;
      }
      case DW_SPARKLE: {
        float slot = t * flashHz + hash2(led, 3) * 7;
        int s = (int)floorf(slot);
        float on = hash2(led, s) < 0.03f + width * 0.5f ? 1.0f : 0.0f;
        float age = slot - s;
        v = on * (1 - age) * (1 - age);
        waveIdx = s * 131 + led;
        break;
      }
      case DW_TWINKLE: {
        if (hash2(led, 5) > 0.1f + width * 0.85f) { v = 0; break; }
        float sp = 0.15f + hash2(led, 7) * 0.5f;
        float ph = t * sp * (0.2f + flashHz / 5) + hash2(led, 11);
        float s = sinf(ph * 6.2831853f);
        v = s > 0 ? s * s * s : 0;
        waveIdx = (int)floorf(ph) * 977 + led;
        break;
      }
      case DW_NOISE: {
        float sp = flashHz * 0.12f;
        float n = noise2(u * reps * 3.0f, t * sp) * 0.65f + noise2(u * reps * 7.0f + 13, t * sp * 1.7f) * 0.35f;
        v = clamp01((n - 0.15f) * (1.0f + width * 2.0f));
        break;
      }
      case DW_STROBE: {
        float ph = t * flashHz;
        v = (ph - floorf(ph)) < (0.05f + width * 0.9f) ? 1.0f : 0.0f;
        break;
      }
      default: v = 1; break;
    }
  }
  v *= waveGain;

  // Colour.
  float cs = d.colorSpeed / 255.0f * 2.0f;  // 0 .. 2 colour cycles a second
  float ct = t * cs;
  Rgb c;
  switch (d.colorMode) {
    case DC_TIME:
      c = d.blend ? designStep(d, ct) : designColor(d, ct, true);
      break;
    case DC_WAVE: {
      int k = ((waveIdx % d.colors) + d.colors) % d.colors;
      int step = (int)floorf(ct * d.colors);
      c = d.col[(k + step) % d.colors];
      break;
    }
    case DC_RANDOM: {
      int seed = d.wave == DW_SOLID || d.wave == DW_NOISE ? led : waveIdx;
      int epoch = cs > 0 ? (int)floorf(ct + hash2(seed, 23)) : 0;
      int k = (int)(hash2(seed, epoch * 7 + 1) * d.colors);
      c = d.col[k >= d.colors ? d.colors - 1 : k];
      break;
    }
    default: {
      // Over the sign: the list spreads once over the zone (or once over
      // each wave when the waves are long bars).
      float uc = u + ct;
      bool wrap = moving || cs > 0;
      c = d.blend ? designStep(d, uc, wrap) : designColor(d, uc, wrap);
      break;
    }
  }

  // Breathing.
  if (d.breathe) {
    float b = 0.5f + 0.5f * sinf(t * d.breatheRate / 10.0f * 6.2831853f);
    v *= 1 - d.breathe / 255.0f * (1 - b);
  }
  v = clamp01(v);
  if (d.bgOn) return mix(d.bg, c, v);
  return {c.r * v, c.g * v, c.b * v};
}

}  // namespace pixelfox
