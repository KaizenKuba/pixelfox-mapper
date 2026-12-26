// Pixel Fox Studio shows: a timeline of clips (PF effects, pictures,
// plain colours) on several tracks, played by the ESP32 on its own.
//
// Pure C++ (no WLED, no Arduino), so the same code runs on the ESP32
// (usermod "PF Studio show") and in the PC studio preview (pf_engine,
// through Dart FFI). What the installer sees on the PC is what the sign
// plays.
//
// File /pfstudio.bin (little endian):
//   header 16 bytes: "PFS1", u16 version, u16 clips, u16 images, u16 0,
//                    u32 show length in ms
//   clips:  32 bytes each (ShowClip below), sorted by track
//           byte 29 = direction (low 4 bits) | motion (bits 4-6) |
//                     bit 7 = reacts to sound (v0.33: the clip lights up
//                     with the music, like WLED's GEQ). Needs firmware
//                     0.33: an older board reads it as a motion number.
//           byte 30 = motion rate (tenths of a cycle per second),
//           byte 31 = position (0..255 = 0..1 of the way)
//   images: 12 bytes each: u16 width (columns), u16 height (rows),
//           u8 mode (0 = rows are LEDs / columns are time,
//                    1 = picture over the sign, scrolling left to right,
//                    2 = hand painting: 1 column of 2 x LEDs rows, first
//                        the colour of LED 0..n-1 (strip number), then
//                        how much it covers in the R byte, 0 = not painted),
//           u8 0, u16 0, u32 offset of the pixels in the file
//           3 = design settings (1 column, 16 rows = the 48 bytes of
//               pixelfox_design.h)
//           4 = LED group: 1 column, one bit per LED (LED i = byte i >> 3,
//               bit i & 7); the k-th mode-4 picture is group k
//   zone (clip byte 9): 0 whole sign, 1 logo, 2 text, 3 + k = LED group k
//   pixels: column by column, each column = height x RGB
//   clip kinds: 0 effect, 1 picture, 2 colour, 3 painting (image = its
//   picture, mode 2), 4 output / relay (fx = output 0..7, on during the
//   clip; nothing is drawn), 5 design (image = its settings, mode 3)
//   flags (byte 16): 1 mirror, 2 reverse, 4 tint / gradient, 8 add light,
//           bits 4-5 = how it comes in, bits 6-7 = how it goes out
//           (0 fade, 1 wipe along the direction, 2 from the centre,
//           3 dissolve LED by LED); old boards just fade
//
// Copyright (c) 2026 Quba Laser Lab. EUPL-1.2 (same as WLED).
#pragma once

#include "pixelfox_design.h"

// Bit count that builds on GCC (ESP32) and MSVC (Windows pf_engine.dll).
static inline int pfPopcount(uint32_t v) {
  v = v - ((v >> 1) & 0x55555555u);
  v = (v & 0x33333333u) + ((v >> 2) & 0x33333333u);
  return (int)((((v + (v >> 4)) & 0x0F0F0F0Fu) * 0x01010101u) >> 24);
}

namespace pixelfox {

static const int SHOW_HEADER = 16, SHOW_CLIP = 32, SHOW_IMAGE = 12;
static const int SHOW_MAX_CLIPS = 400, SHOW_MAX_IMAGES = 64;
static const int SHOW_MAX_GROUPS = 24;  // LED groups a show can use
static const uint8_t IMAGE_GROUP = 4;   // picture mode of a group

enum ClipKind : uint8_t {
  CLIP_EFFECT = 0, CLIP_IMAGE = 1, CLIP_COLOR = 2, CLIP_PAINT = 3, CLIP_OUTPUT = 4, CLIP_DESIGN = 5
};

// How a clip comes in / goes out (flags bits 4-5 / 6-7).
enum ClipTransition : uint8_t { TR_FADE = 0, TR_WIPE = 1, TR_CENTRE = 2, TR_DISSOLVE = 3 };

static const int SHOW_OUTPUTS = 8;  // relays the show can switch

// How a picture (rows = LEDs) or a colour gradient is laid over the sign,
// like "Direction" in pro LED designers.
enum ClipDir : uint8_t {
  DIR_AUTO = 0,        // pictures: strip order, gradients: left -> right
  DIR_SEQUENTIAL = 1,  // LED order along the strip
  DIR_X = 2,           // left -> right
  DIR_Y = 3,           // top -> bottom
  DIR_CIRCULAR = 4,    // from the centre outwards
  DIR_ANGULAR = 5,     // around the centre, like a clock hand
};

// How the position moves during the clip.
enum ClipMotion : uint8_t {
  MOVE_NONE = 0,
  MOVE_SAW = 1,        // runs one way and starts again
  MOVE_TRIANGLE = 2,   // there and back
  MOVE_SINE = 3,       // there and back, soft (wave)
  MOVE_WIGGLE = 4,     // restless, never quite the same
};

enum ClipFlag : uint8_t {
  CF_MIRROR = 1,
  CF_REVERSE = 2,
  CF_TINT = 4,    // recolour the effect with colour A -> B
  CF_ADD = 8,     // light up on top of the tracks below (black = see-through)
};

struct ShowClip {
  uint32_t start = 0, dur = 1000;  // ms
  uint8_t track = 0;               // higher tracks are drawn on top
  uint8_t zone = 0;                // 0 whole sign, 1 logo, 2 text, 3+k group k
  uint8_t kind = CLIP_EFFECT;
  uint8_t fx = 0;                  // PF effect number (kind effect)
  uint8_t speed = 128, amount = 128, hue = 0, size = 128;
  uint8_t flags = 0;
  uint8_t fadeIn = 0, fadeOut = 0; // tenths of a second
  uint8_t bright = 255;
  uint8_t colA[3] = {255, 255, 255}, colB[3] = {0, 0, 0};
  uint16_t image = 0;
  uint8_t repeat = 1;              // picture: times it runs during the clip
  uint8_t dir = DIR_AUTO, motion = MOVE_NONE;
  uint8_t rate = 10;               // tenths of a cycle per second
  uint8_t pos = 0;                 // 0..255 = shifted 0..1 of the way
  bool sound = false;              // lights up with the music
};

struct ShowImage {
  uint16_t w = 0, h = 0;
  uint8_t mode = 0;
  uint32_t offset = 0;
};

static inline uint16_t rd16(const uint8_t* p) { return p[0] | (p[1] << 8); }
static inline uint32_t rd32(const uint8_t* p) {
  return p[0] | (p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}

// Reads the header (16 bytes); false when it is not a show file.
static inline bool showHeader(const uint8_t* p, int len, int& clips, int& images, uint32_t& lengthMs) {
  if (len < SHOW_HEADER || memcmp(p, "PFS1", 4) != 0 || rd16(p + 4) != 1) return false;
  clips = rd16(p + 6);
  images = rd16(p + 8);
  lengthMs = rd32(p + 12);
  return clips <= SHOW_MAX_CLIPS && images <= SHOW_MAX_IMAGES;
}

static inline void showClip(const uint8_t* p, ShowClip& c) {
  c.start = rd32(p);
  c.dur = rd32(p + 4);
  c.track = p[8];
  c.zone = p[9];
  c.kind = p[10];
  c.fx = p[11];
  c.speed = p[12];
  c.amount = p[13];
  c.hue = p[14];
  c.size = p[15];
  c.flags = p[16];
  c.fadeIn = p[17];
  c.fadeOut = p[18];
  c.bright = p[19];
  memcpy(c.colA, p + 20, 3);
  memcpy(c.colB, p + 23, 3);
  c.image = rd16(p + 26);
  c.repeat = p[28] ? p[28] : 1;
  c.dir = p[29] & 15;
  c.motion = (p[29] >> 4) & 7;
  c.sound = (p[29] & 0x80) != 0;
  c.rate = p[30];
  c.pos = p[31];
}

static inline void showImage(const uint8_t* p, ShowImage& m) {
  m.w = rd16(p);
  m.h = rd16(p + 2);
  m.mode = p[4];
  m.offset = rd32(p + 8);
}

// Gives the pixels of one column of a picture (h x RGB), or nullptr.
typedef const uint8_t* (*ImageColumnFn)(void* ctx, int image, int column);

// Plays a show on a layout. Owns small per-LED helper arrays.
struct ShowPlayer {
  const ShowClip* clips = nullptr;
  int clipCount = 0;
  const ShowImage* images = nullptr;
  int imageCount = 0;
  uint32_t length = 0;
  ImageColumnFn column = nullptr;
  void* ctx = nullptr;

  // Outputs (relays) that are on at the time of the last render(), bit k =
  // output k.
  uint8_t outputs = 0;

  // Sound level for clips that react to sound (0..1): the GEQ bands
  // straight from AudioReactive, jumps up at once and falls in ~0.4 s.
  float sound = 0;
  uint32_t soundMs = 0;

  // LED number inside its zone (strip order), for pictures as "rows = LEDs".
  int n = 0;
  int16_t* rankAll = nullptr;
  int16_t* rankZone = nullptr;
  int zoneCount[3] = {0, 0, 0};  // all, logo, text

  // LED groups (zone 3 + k): which LEDs (bits, only LEDs on the map), LEDs
  // before each 32-LED word (for the rank), how many, and their bounds.
  int groups = 0;
  bool groupsDirty = true;
  uint32_t* gBits[SHOW_MAX_GROUPS] = {nullptr};
  uint16_t* gBefore[SHOW_MAX_GROUPS] = {nullptr};
  int gCount[SHOW_MAX_GROUPS] = {0};
  float gLeft[SHOW_MAX_GROUPS], gRight[SHOW_MAX_GROUPS], gTop[SHOW_MAX_GROUPS], gBottom[SHOW_MAX_GROUPS];

  ~ShowPlayer() { freeRanks(); freeGroups(); }

  void freeRanks() {
    free(rankAll); free(rankZone);
    rankAll = rankZone = nullptr;
    n = 0;
    groupsDirty = true;
  }

  void freeGroups() {
    for (int g = 0; g < SHOW_MAX_GROUPS; g++) {
      free(gBits[g]); free(gBefore[g]);
      gBits[g] = nullptr; gBefore[g] = nullptr;
      gCount[g] = 0;
    }
    groups = 0;
  }

  // Call after loading a new show (the groups come with it).
  void showChanged() { groupsDirty = true; }

  void prepareLayout(const Layout& L) {
    freeRanks();
    if (!L.n) return;
    rankAll = (int16_t*)malloc(sizeof(int16_t) * L.n);
    rankZone = (int16_t*)malloc(sizeof(int16_t) * L.n);
    if (!rankAll || !rankZone) { freeRanks(); return; }
    n = L.n;
    zoneCount[0] = zoneCount[1] = zoneCount[2] = 0;
    for (int i = 0; i < n; i++) {
      if (!L.has(i)) { rankAll[i] = rankZone[i] = -1; continue; }
      rankAll[i] = zoneCount[0]++;
      int z = L.zone[i] ? 2 : 1;
      rankZone[i] = zoneCount[z]++;
    }
    groupsDirty = true;
  }

  // Reads the show's group pictures for this layout.
  void prepareGroups(const Layout& L) {
    freeGroups();
    groupsDirty = false;
    if (!L.n || !column) return;
    int words = (L.n + 31) / 32;
    for (int im = 0; im < imageCount && groups < SHOW_MAX_GROUPS; im++) {
      const ShowImage& m = images[im];
      if (m.mode != IMAGE_GROUP) continue;
      int g = groups++;
      gBits[g] = (uint32_t*)calloc(words, sizeof(uint32_t));
      gBefore[g] = (uint16_t*)calloc(words, sizeof(uint16_t));
      gLeft[g] = gTop[g] = 0;
      gRight[g] = 1;
      gBottom[g] = L.aspect;
      const uint8_t* px = m.w ? column(ctx, im, 0) : nullptr;
      if (!gBits[g] || !gBefore[g] || !px) continue;
      int bytes = m.h * 3;
      float l = 1e9f, r = -1e9f, t = 1e9f, b = -1e9f;
      for (int i = 0; i < L.n && (i >> 3) < bytes; i++) {
        if (!((px[i >> 3] >> (i & 7)) & 1) || !L.has(i)) continue;
        gBits[g][i >> 5] |= 1u << (i & 31);
        gCount[g]++;
        l = fminf(l, L.bx[i]); r = fmaxf(r, L.bx[i]);
        t = fminf(t, L.by[i]); b = fmaxf(b, L.by[i]);
      }
      uint16_t before = 0;
      for (int w = 0; w < words; w++) {
        gBefore[g][w] = before;
        before += pfPopcount(gBits[g][w]);
      }
      if (gCount[g]) {
        // A little margin, so a single row or column of LEDs still has a size.
        float pad = 0.02f;
        gLeft[g] = l - pad; gRight[g] = r + pad; gTop[g] = t - pad; gBottom[g] = b + pad;
      }
    }
  }

  bool inZone(const Layout& L, int i, uint8_t zone) const {
    if (!L.has(i)) return false;
    if (zone == 1) return L.zone[i] == 0;
    if (zone == 2) return L.zone[i] == 1;
    if (zone >= 3) {
      int g = zone - 3;
      return g < groups && gBits[g] && ((gBits[g][i >> 5] >> (i & 31)) & 1);
    }
    return true;
  }

  // LEDs of a zone on the map.
  int countOf(uint8_t zone) const {
    if (zone < 3) return zoneCount[zone];
    int g = zone - 3;
    return g < groups ? gCount[g] : 0;
  }

  // Number of LED i inside its zone (strip order).
  int rankOf(int i, uint8_t zone) const {
    if (zone == 0) return rankAll[i];
    if (zone < 3) return rankZone[i];
    int g = zone - 3;
    if (g >= groups || !gBits[g]) return 0;
    uint32_t below = gBits[g][i >> 5] & ((1u << (i & 31)) - 1);
    return gBefore[g][i >> 5] + pfPopcount(below);
  }

  // Bounds of a zone (in the layout's base coordinates).
  void bounds(const Layout& L, uint8_t zone, float& left, float& right, float& top, float& bottom) const {
    if (zone == 0) { left = 0; right = 1; top = 0; bottom = L.aspect; return; }
    if (zone < 3) {
      int zi = zone == 2 ? 1 : 0;
      left = L.zoneLeft[zi]; right = L.zoneRight[zi]; top = L.zoneTop[zi]; bottom = L.zoneBottom[zi];
      return;
    }
    int g = zone - 3;
    if (g >= groups) { left = 0; right = 1; top = 0; bottom = L.aspect; return; }
    left = gLeft[g]; right = gRight[g]; top = gTop[g]; bottom = gBottom[g];
  }

  static Rgb tint(const Rgb& c, const ShowClip& k) {
    float h, v;
    hueValue(c, h, v);
    float m = h < 0.5f ? h * 2 : 2 - h * 2;  // A -> B -> A around the wheel
    Rgb a = {k.colA[0] / 255.0f, k.colA[1] / 255.0f, k.colA[2] / 255.0f};
    Rgb b = {k.colB[0] / 255.0f, k.colB[1] / 255.0f, k.colB[2] / 255.0f};
    Rgb t = mix(a, b, m);
    return {t.r * v, t.g * v, t.b * v};
  }

  // Where LED i sits along the clip's direction, 0..1 (before the shift).
  float place(const Layout& L, int i, const ShowClip& k, uint8_t dir) const {
    float left, right, top, bottom;
    bounds(L, k.zone, left, right, top, bottom);
    float wid = fmaxf(right - left, 1e-3f), hgt = fmaxf(bottom - top, 1e-3f);
    switch (dir) {
      case DIR_SEQUENTIAL: {
        int r = rankOf(i, k.zone);
        int count = countOf(k.zone);
        return count > 1 ? (float)r / count : 0;
      }
      case DIR_Y: return clamp01((L.by[i] - top) / hgt);
      case DIR_CIRCULAR: {
        float cx = (left + right) / 2, cy = (top + bottom) / 2;
        float dx = L.bx[i] - cx, dy = L.by[i] - cy;
        float rmax = sqrtf(wid * wid + hgt * hgt) / 2;
        return clamp01(sqrtf(dx * dx + dy * dy) / fmaxf(rmax, 1e-3f));
      }
      case DIR_ANGULAR: {
        float cx = (left + right) / 2, cy = (top + bottom) / 2;
        float a = atan2f(L.bx[i] - cx, cy - L.by[i]) / 6.2831853f;  // 0 = up, clockwise
        return a < 0 ? a + 1 : a;
      }
      default: return clamp01((L.bx[i] - left) / wid);  // DIR_X
    }
  }

  // place() with the clip's angle (Amount: 128 = 0 degrees, X and Y only),
  // size (Size: 128 = 1x, bigger = the picture / gradient spreads more)
  // and mirror. May leave 0..1: callers wrap.
  float placeFull(const Layout& L, int i, const ShowClip& k, uint8_t dir) const {
    float u;
    if ((dir == DIR_X || dir == DIR_Y) && k.amount != 128) {
      float left, right, top, bottom;
      bounds(L, k.zone, left, right, top, bottom);
      float a = (k.amount - 128) / 256.0f * 6.2831853f + (dir == DIR_Y ? 1.5707963f : 0);
      float ca = cosf(a), sa = sinf(a);
      float cx = (left + right) / 2, cy = (top + bottom) / 2;
      // Half the zone's extent along the direction, so u stays 0..1.
      float half = (fabsf(ca) * (right - left) + fabsf(sa) * (bottom - top)) / 2;
      u = 0.5f + ((L.bx[i] - cx) * ca + (L.by[i] - cy) * sa) / (2 * fmaxf(half, 1e-3f));
    } else {
      u = place(L, i, k, dir);
    }
    if (k.flags & CF_MIRROR) u = u < 0.5f ? u * 2 : 2 - u * 2;
    if (k.size != 128) u = (u - 0.5f) / powf(2.0f, (k.size - 128) / 64.0f) + 0.5f;
    return u;
  }

  // Shift of the position at a time inside the clip, 0..1.
  static float shift(const ShowClip& k, uint32_t local) {
    float p = k.pos / 256.0f;
    if (k.motion == MOVE_NONE) return p;
    float c = local / 1000.0f * (k.rate / 10.0f);
    c -= floorf(c);
    float m = c;
    if (k.motion == MOVE_WIGGLE) {
      float x = local / 1000.0f * (k.rate / 10.0f) * 6.2831853f;
      return p + 0.5f + 0.22f * sinf(x) + 0.13f * sinf(x * 2.7f + 1.3f) + 0.08f * sinf(x * 5.3f + 2.1f);
    }
    if (k.motion == MOVE_TRIANGLE) m = c < 0.5f ? c * 2 : 2 - c * 2;
    else if (k.motion == MOVE_SINE) m = 0.5f - 0.5f * cosf(c * 6.2831853f);
    return p + m;
  }

  // Transition of the clip being drawn (set in render()).
  uint8_t trIn = 0, trOut = 0;
  float pIn = 1, pOut = 1;
  bool perLed = false;

  // How much of LED i shows during a wipe / centre / dissolve transition.
  float reveal(const Layout& L, int i, const ShowClip& k) const {
    if (!perLed) return 1;
    float a = 1;
    const float e = 0.12f;
    for (int side = 0; side < 2; side++) {
      uint8_t ty = side ? trOut : trIn;
      float p = side ? pOut : pIn;
      if (!ty || p >= 1) continue;
      float key;
      if (ty == TR_DISSOLVE) key = hash2(i, 41);
      else if (ty == TR_CENTRE) key = place(L, i, k, DIR_CIRCULAR);
      else key = place(L, i, k, k.dir == DIR_AUTO ? (uint8_t)DIR_X : k.dir);
      if (side) key = 1 - key;  // goes out from the start to the end
      a *= clamp01((p * (1 + e) - key) / e);
    }
    return a;
  }

  // Strength of a clip at a time inside it (fades).
  static float fade(const ShowClip& k, uint32_t local) {
    float a = 1;
    float in = k.fadeIn * 100.0f, out = k.fadeOut * 100.0f;
    if (in > 0 && local < in) a = fminf(a, local / in);
    if (out > 0 && local + out > k.dur) a = fminf(a, (k.dur - local) / out);
    return clamp01(a);
  }

  // Renders time tMs (already inside 0..length) into out[n] (0..1 colours).
  void render(Layout& L, uint32_t tMs, const Audio& audio, Rgb* out) {
    if (n != L.n) prepareLayout(L);
    if (groupsDirty) prepareGroups(L);
    for (int i = 0; i < L.n; i++) out[i] = {0, 0, 0};
    stepSound(tMs, audio);
    outputs = 0;
    for (int c = 0; c < clipCount; c++) {
      const ShowClip& k = clips[c];
      if (k.kind != CLIP_OUTPUT || k.fx >= SHOW_OUTPUTS) continue;
      if (tMs >= k.start && tMs < k.start + k.dur) outputs |= 1 << k.fx;
    }
    if (!n) return;
    for (int c = 0; c < clipCount; c++) {
      const ShowClip& k = clips[c];
      if (k.kind == CLIP_OUTPUT) continue;
      if (tMs < k.start || tMs >= k.start + k.dur) continue;
      uint32_t local = tMs - k.start;
      trIn = (k.flags >> 4) & 3;
      trOut = (k.flags >> 6) & 3;
      pIn = k.fadeIn ? clamp01(local / (k.fadeIn * 100.0f)) : 1;
      pOut = k.fadeOut ? clamp01((k.dur - local) / (k.fadeOut * 100.0f)) : 1;
      perLed = (trIn && pIn < 1) || (trOut && pOut < 1);
      float alpha = (trIn ? 1 : pIn) * (trOut ? 1 : pOut) * (k.bright / 255.0f);
      if (k.sound) alpha *= sound;
      if (alpha <= 0.002f) continue;
      const bool add = k.flags & CF_ADD;
      if (k.kind == CLIP_EFFECT) {
        if (k.fx >= FX_COUNT) continue;
        L.view(k.flags & CF_MIRROR, k.flags & CF_REVERSE, powf(2.0f, (k.size - 128) / 64.0f));
        float t = local / 1000.0f * (0.1f + k.speed / 128.0f);
        Frame f;
        prepare(k.fx, L, t, audio, f, k.amount / 255.0f, tMs / 1000.0f);  // beats on show time
        float shift = k.hue / 256.0f;
        for (int i = 0; i < L.n; i++) {
          if (!inZone(L, i, k.zone)) continue;
          Rgb p = shiftHue(pixel(k.fx, L, i, f), shift);
          if (k.flags & CF_TINT) p = tint(p, k);
          put(out[i], p, alpha * reveal(L, i, k), add);
        }
      } else if (k.kind == CLIP_COLOR) {
        Rgb a = {k.colA[0] / 255.0f, k.colA[1] / 255.0f, k.colA[2] / 255.0f};
        Rgb b = {k.colB[0] / 255.0f, k.colB[1] / 255.0f, k.colB[2] / 255.0f};
        bool grad = (k.flags & CF_TINT) != 0;  // gradient A -> B
        uint8_t dir = k.dir == DIR_AUTO ? (uint8_t)DIR_X : k.dir;
        float sh = shift(k, local);
        // A moving or shifted gradient wraps round, so it runs A -> B -> A.
        bool wrap = k.motion != MOVE_NONE || k.pos || dir == DIR_ANGULAR || k.size != 128;
        for (int i = 0; i < L.n; i++) {
          if (!inZone(L, i, k.zone)) continue;
          Rgb p = a;
          if (grad) {
            float u = placeFull(L, i, k, dir);
            if (k.flags & CF_REVERSE) u = 1 - u;
            if (wrap) {
              u += sh;
              u -= floorf(u);
              u = u < 0.5f ? u * 2 : 2 - u * 2;
            }
            p = mix(a, b, clamp01(u));
          }
          put(out[i], p, alpha * reveal(L, i, k), add);
        }
      } else if (k.kind == CLIP_DESIGN) {
        // Designer effect: settings in a tiny mode-3 picture.
        if (k.image >= imageCount || !column) continue;
        const ShowImage& m = images[k.image];
        if (m.mode != 3 || m.w < 1 || m.h * 3 < DESIGN_BYTES) continue;
        Design d;
        if (!designRead(column(ctx, k.image, 0), m.h * 3, d)) continue;
        uint8_t dir = k.dir == DIR_AUTO ? (uint8_t)DIR_X : k.dir;
        float sh = shift(k, local);
        bool moving = k.motion != MOVE_NONE || k.pos;
        // Speed: 128 = normal, 0 = 4x slower, 255 = 4x faster.
        float t = local / 1000.0f * powf(2.0f, (k.speed - 128) / 64.0f);
        for (int i = 0; i < L.n; i++) {
          if (!inZone(L, i, k.zone)) continue;
          float u = placeFull(L, i, k, dir);
          if (k.flags & CF_REVERSE) u = 1 - u;
          Rgb p = designPixel(d, u - sh, i, t, moving);
          if (k.hue) p = shiftHue(p, k.hue / 256.0f);
          put(out[i], p, alpha * reveal(L, i, k), add);
        }
      } else if (k.kind == CLIP_PAINT) {
        // Hand painting: every LED keeps the colour painted on it; LEDs
        // not painted let the tracks below show through.
        if (k.image >= imageCount || !column) continue;
        const ShowImage& m = images[k.image];
        if (m.mode != 2 || m.w < 1 || m.h < 2) continue;
        const uint8_t* px = column(ctx, k.image, 0);
        if (!px) continue;
        int leds = m.h / 2;
        for (int i = 0; i < L.n && i < leds; i++) {
          if (!inZone(L, i, k.zone)) continue;
          const uint8_t* q = px + i * 3;
          float cover = px[(leds + i) * 3] / 255.0f;
          if (cover <= 0) continue;
          put(out[i], look({q[0] / 255.0f, q[1] / 255.0f, q[2] / 255.0f}, k), alpha * cover * reveal(L, i, k), add);
        }
      } else if (k.kind == CLIP_IMAGE) {
        if (k.image >= imageCount || !column) continue;
        const ShowImage& m = images[k.image];
        if (!m.w || !m.h) continue;
        // Speed: 128 = as drawn, 0 = 4x slower, 255 = 4x faster.
        float prog = (float)local / k.dur * k.repeat * powf(2.0f, (k.speed - 128) / 64.0f);
        prog -= floorf(prog);
        if (k.flags & CF_REVERSE) prog = 1 - prog;
        if (m.mode == 0) {
          int col = (int)(prog * m.w);
          if (col >= m.w) col = m.w - 1;
          const uint8_t* px = column(ctx, k.image, col);
          if (!px) continue;
          int count = countOf(k.zone);
          if (!count) continue;
          uint8_t dir = k.dir == DIR_AUTO ? (uint8_t)DIR_SEQUENTIAL : k.dir;
          float sh = shift(k, local);
          for (int i = 0; i < L.n; i++) {
            if (!inZone(L, i, k.zone)) continue;
            int row;
            bool plain = sh == 0 && k.size == 128 && !(k.flags & CF_MIRROR) && k.amount == 128;
            if (dir == DIR_SEQUENTIAL && plain) {
              int r = rankOf(i, k.zone);
              row = (int)((long)r * m.h / count);
            } else {
              // The picture's rows are laid along the direction (shifted).
              float u = placeFull(L, i, k, dir);
              if (sh != 0 || k.size != 128) {
                u += sh;           // moved or tiled: wrap round
                u -= floorf(u);
              }
              row = (int)(clamp01(u) * m.h);
            }
            if (row >= m.h) row = m.h - 1;
            if (row < 0) row = 0;
            const uint8_t* q = px + row * 3;
            put(out[i], look({q[0] / 255.0f, q[1] / 255.0f, q[2] / 255.0f}, k), alpha * reveal(L, i, k), add);
          }
        } else {
          // Picture over the sign: its height fills the zone, and a wide
          // picture scrolls through it during the clip.
          float left, right, top, bottom;
          bounds(L, k.zone, left, right, top, bottom);
          float hgt = fmaxf(bottom - top, 1e-3f), wid = fmaxf(right - left, 1e-3f);
          float visible = m.h * wid / hgt;  // picture columns that fit
          float off = fmaxf(0.0f, m.w - visible) * prog;
          for (int i = 0; i < L.n; i++) {
            if (!inZone(L, i, k.zone)) continue;
            float u = (L.bx[i] - left) / wid, v = (L.by[i] - top) / hgt;
            int col = (int)(off + u * fminf(visible, (float)m.w));
            int row = (int)(v * m.h);
            col = col < 0 ? 0 : col >= m.w ? m.w - 1 : col;
            row = row < 0 ? 0 : row >= m.h ? m.h - 1 : row;
            const uint8_t* px = column(ctx, k.image, col);
            if (!px) continue;
            const uint8_t* q = px + row * 3;
            put(out[i], look({q[0] / 255.0f, q[1] / 255.0f, q[2] / 255.0f}, k), alpha * reveal(L, i, k), add);
          }
        }
      }
    }
    L.view(false, false, 1);
  }

 private:
  // Sound level of the moment, from the 16 GEQ bands (bass and middle
  // count most). Without a microphone (no AudioReactive data) the clips
  // that react to sound just play at full light.
  void stepSound(uint32_t tMs, const Audio& a) {
    float dt = (tMs >= soundMs && tMs - soundMs < 500) ? (tMs - soundMs) / 1000.0f : 0.03f;
    soundMs = tMs;
    if (!a.valid) {
      sound = 1;
      return;
    }
    float s = 0;
    for (int b = 0; b < 16; b++) s += a.bands[b] * (b < 8 ? 1.5f : 0.5f);
    float x = clamp01(s / (16 * 255.0f) * 1.8f);
    sound = x > sound ? x : fmaxf(x, sound - dt * 2.5f);
  }

  // Picture colours with the clip's colour shift and "my colours".
  static Rgb look(Rgb p, const ShowClip& k) {
    if (k.hue) p = shiftHue(p, k.hue / 256.0f);
    if (k.flags & CF_TINT) p = tint(p, k);
    return p;
  }

  static void put(Rgb& o, const Rgb& p, float alpha, bool add) {
    if (add) {
      o.r = fminf(1.0f, o.r + p.r * alpha);
      o.g = fminf(1.0f, o.g + p.g * alpha);
      o.b = fminf(1.0f, o.b + p.b * alpha);
    } else {
      o = mix(o, p, alpha);
    }
  }
};

}  // namespace pixelfox
