// PC preview of the Pixel Fox effects: renders an effect on a sign map
// and writes raw RGB frames to stdout (pipe into ffmpeg).
//
//   g++ -O2 -std=c++17 -I firmware/usermod_pixelfox firmware/preview/preview.cpp -o pf-preview
//   ./pf-preview core/test/data/fox_map.json 7 10 | ffmpeg -f rawvideo -pix_fmt rgb24 -s 480x600 -r 30 -i - out.mp4
//
// Map file: {"leds": [[x, y], ...]} in strip order (the demo format).
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <vector>
#include <string>

#include "pixelfox_fx.h"

using namespace pixelfox;

static std::vector<float> numbers(const std::string& s, size_t from) {
  std::vector<float> out;
  const char* p = s.c_str() + from;
  while (*p) {
    if ((*p >= '0' && *p <= '9') || *p == '-' || *p == '.') {
      char* e;
      out.push_back(strtof(p, &e));
      p = e;
    } else {
      p++;
    }
  }
  return out;
}

int main(int argc, char** argv) {
  if (argc < 4) {
    fprintf(stderr, "usage: %s map.json fx seconds [W H fps textFrom amount]\n", argv[0]);
    for (int i = 0; i < FX_COUNT; i++) fprintf(stderr, "  %d %s\n", i, FX_NAMES[i]);
    return 1;
  }
  FILE* f = fopen(argv[1], "rb");
  if (!f) return 2;
  std::string s;
  char buf[4096];
  size_t r;
  while ((r = fread(buf, 1, sizeof buf, f)) > 0) s.append(buf, r);
  fclose(f);
  size_t at = s.find("\"leds\"");
  std::vector<float> v = numbers(s, at == std::string::npos ? 0 : at);
  int n = v.size() / 2;
  std::vector<float> px(n), py(n);
  for (int i = 0; i < n; i++) { px[i] = v[i * 2]; py[i] = v[i * 2 + 1]; }

  int fx = atoi(argv[2]);
  float secs = atof(argv[3]);
  int W = argc > 4 ? atoi(argv[4]) : 480, H = argc > 5 ? atoi(argv[5]) : 600;
  int fps = argc > 6 ? atoi(argv[6]) : 30;
  int textFrom = argc > 7 ? atoi(argv[7]) : 0;
  float amount = argc > 8 ? atof(argv[8]) : 0.5f;
  Options opt;

  Layout L;
  if (!L.build(n, px.data(), py.data(), textFrom)) return 3;
  fprintf(stderr, "%d LEDs, %d parts, aspect %.2f\n", n, L.parts, L.aspect);

  float margin = 0.06f;
  float scale = fminf((W * (1 - 2 * margin)), (H * (1 - 2 * margin)) / L.aspect);
  float ox = (W - scale) / 2, oy = (H - scale * L.aspect) / 2;
  std::vector<float> acc(W * H * 3);
  std::vector<unsigned char> out(W * H * 3);
  int frames = (int)(secs * fps);
  float rad = scale * 0.004f + 0.8f;
  for (int k = 0; k < frames; k++) {
    float t = (float)k / fps;
    Audio a;
    Frame fr;
    prepare(fx, L, t, a, fr, amount);
    std::fill(acc.begin(), acc.end(), 0.012f);
    for (int i = 0; i < n; i++) {
      if (!L.has(i)) continue;
      Rgb c = render(fx, L, i, fr, opt);
      float cx = ox + L.x[i] * scale, cy = oy + L.y[i] * scale;
      int R = (int)(rad * 4);
      for (int yy = (int)cy - R; yy <= (int)cy + R; yy++) {
        if (yy < 0 || yy >= H) continue;
        for (int xx = (int)cx - R; xx <= (int)cx + R; xx++) {
          if (xx < 0 || xx >= W) continue;
          float d2 = ((xx - cx) * (xx - cx) + (yy - cy) * (yy - cy)) / (rad * rad);
          float g = 0.85f * expf(-d2 * 0.6f) + 0.07f * expf(-d2 * 0.05f);
          float* p = &acc[(yy * W + xx) * 3];
          p[0] += c.r * g; p[1] += c.g * g; p[2] += c.b * g;
        }
      }
    }
    for (int j = 0; j < W * H * 3; j++) out[j] = (unsigned char)(fminf(1, acc[j]) * 255);
    fwrite(out.data(), 1, out.size(), stdout);
  }
  return 0;
}
