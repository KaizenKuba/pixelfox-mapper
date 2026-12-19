// pf_engine: the Pixel Fox effects and Studio show player as a small C
// library for the PC studio (Dart FFI). Same code as on the ESP32.
//
//   Windows: built by app/windows/CMakeLists.txt -> pf_engine.dll
//   Linux (tests): g++ -O2 -shared -fPIC -std=c++17 -I firmware/usermod_pixelfox
//     firmware/preview/pf_engine.cpp -o libpf_engine.so
#include <stdlib.h>
#include <string.h>
#include <vector>

#include "pixelfox_show.h"

#if defined(_WIN32)
#define PF_API extern "C" __declspec(dllexport)
#else
#define PF_API extern "C" __attribute__((visibility("default")))
#endif

using namespace pixelfox;

static Layout g_layout;
static ShowPlayer g_player;
static std::vector<uint8_t> g_data;
static std::vector<ShowClip> g_clips;
static std::vector<ShowImage> g_images;
static std::vector<Rgb> g_out;
static Audio g_audio;

static const uint8_t* columnOf(void*, int image, int col) {
  if (image < 0 || image >= (int)g_images.size()) return nullptr;
  const ShowImage& m = g_images[image];
  size_t at = m.offset + (size_t)col * m.h * 3;
  if (col < 0 || col >= m.w || at + (size_t)m.h * 3 > g_data.size()) return nullptr;
  return g_data.data() + at;
}

PF_API int pf_version() { return 1; }

PF_API int pf_effect_count() { return FX_COUNT; }

PF_API const char* pf_effect_name(int fx) { return fx >= 0 && fx < FX_COUNT ? FX_NAMES[fx] : ""; }

// LED positions in strip order (NAN = not on the map). Returns the parts found.
PF_API int pf_layout(int n, const float* xs, const float* ys, int textFrom) {
  g_layout.clear();
  g_player.freeRanks();
  g_out.assign(n > 0 ? n : 0, Rgb{0, 0, 0});
  if (n <= 0 || !g_layout.build(n, xs, ys, textFrom)) return -1;
  g_player.prepareLayout(g_layout);
  return g_layout.parts;
}

// Zone (0 = logo, 1 = text, 255 = not on the map) of every LED.
PF_API void pf_layout_zones(uint8_t* out) {
  for (int i = 0; i < g_layout.n; i++) out[i] = g_layout.has(i) ? g_layout.zone[i] : 255;
}

// Loads a show (the /pfstudio.bin bytes). Returns its length in ms or -1.
PF_API int pf_show_load(const uint8_t* data, int len) {
  int clips, images;
  uint32_t length;
  if (!showHeader(data, len, clips, images, length)) return -1;
  if (len < SHOW_HEADER + clips * SHOW_CLIP + images * SHOW_IMAGE) return -1;
  g_data.assign(data, data + len);
  g_clips.assign(clips, ShowClip());
  g_images.assign(images, ShowImage());
  for (int i = 0; i < clips; i++) showClip(g_data.data() + SHOW_HEADER + i * SHOW_CLIP, g_clips[i]);
  const uint8_t* ip = g_data.data() + SHOW_HEADER + clips * SHOW_CLIP;
  for (int i = 0; i < images; i++) showImage(ip + i * SHOW_IMAGE, g_images[i]);
  g_player.clips = g_clips.data();
  g_player.clipCount = clips;
  g_player.images = g_images.data();
  g_player.imageCount = images;
  g_player.length = length;
  g_player.column = columnOf;
  g_player.ctx = nullptr;
  g_player.showChanged();
  return (int)length;
}

// Sound for the preview (volume 0..1, 16 bands 0..255). valid = 0 turns it off.
PF_API void pf_audio(int valid, float volume, const uint8_t* bands, int peak) {
  g_audio.valid = valid != 0;
  g_audio.volume = volume;
  if (bands) memcpy(g_audio.bands, bands, 16);
  g_audio.peak = peak != 0;
}

// Renders the show at tMs into rgb[n * 3]. ledGamma = 1 gives the bytes the
// LEDs get (gamma 2.2), 0 gives screen colours.
PF_API void pf_show_render(int tMs, uint8_t* rgb, int ledGamma) {
  int n = g_layout.n;
  if (!n) return;
  if ((int)g_out.size() != n) g_out.assign(n, Rgb{0, 0, 0});
  uint32_t t = tMs < 0 ? 0 : (uint32_t)tMs;
  g_player.render(g_layout, t, g_audio, g_out.data());
  for (int i = 0; i < n; i++) {
    const Rgb& c = g_out[i];
    if (ledGamma) {
      rgb[i * 3] = toByte(c.r);
      rgb[i * 3 + 1] = toByte(c.g);
      rgb[i * 3 + 2] = toByte(c.b);
    } else {
      rgb[i * 3] = (uint8_t)(clamp01(c.r) * 255 + 0.5f);
      rgb[i * 3 + 1] = (uint8_t)(clamp01(c.g) * 255 + 0.5f);
      rgb[i * 3 + 2] = (uint8_t)(clamp01(c.b) * 255 + 0.5f);
    }
  }
}

// Outputs (relays) on at the last pf_show_render(): bit k = output k.
PF_API int pf_show_outputs() { return g_player.outputs; }

// Part (letter / shape) number of every LED, -1 = not on the map.
PF_API void pf_layout_parts(int16_t* out) {
  for (int i = 0; i < g_layout.n; i++) out[i] = g_layout.has(i) ? g_layout.shape[i] : -1;
}
