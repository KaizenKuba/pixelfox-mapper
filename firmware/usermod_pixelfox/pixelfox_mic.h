// Pixel Fox microphone check: page http://<sign>/pfmic with a live graph of
// every step of the sound, so a "the sign does not react to music" report
// shows at once where the sound gets lost:
//   1. mic   = raw I2S sample from the microphone (before gain, squelch, AGC)
//   2. avg   = AudioReactive's smoothed level (below 1 = "quiet" in Info)
//   3. agc   = level after AGC (what WLED's own sound effects use, 0..255)
//   4. pf    = what the PF sound effects make of it (0..100 %)
//   + beats (AudioReactive's own peak flag), FFT bands, AR settings.
// /pfmic.json = last values + history, /pfmic.csv = history to download.
//
// WLED 0.15: reads AudioReactive's file-level values directly (this header
// is included in wled00/usermods_list.cpp after audio_reactive.h).
// WLED 16: AudioReactive is its own file; firmware/build.sh adds small
// pfAr_*() functions at its end that hand out the same values.
//
// Copyright (c) 2026 Quba Laser Lab. EUPL-1.2 (same as WLED).
#pragma once

#include "wled.h"
#include "pixelfox_fx.h"

#if defined(REGISTER_USERMOD) && defined(PF_AR_ACCESS)
float pfAr_micDataReal();
float pfAr_sampleAvg();
float pfAr_multAgc();
float pfAr_sampleAgc();
bool pfAr_bandPass();
#define PF_HAVE_AR 1
#define PF_AR_MIC pfAr_micDataReal()
#define PF_AR_AVG pfAr_sampleAvg()
#define PF_AR_MULTAGC pfAr_multAgc()
#define PF_AR_SAMPLEAGC pfAr_sampleAgc()
#define PF_AR_BANDPASS pfAr_bandPass()
#elif defined(USERMOD_AUDIOREACTIVE)
#define PF_HAVE_AR 1
#define PF_AR_MIC micDataReal
#define PF_AR_AVG sampleAvg
#define PF_AR_MULTAGC multAgc
#define PF_AR_SAMPLEAGC sampleAgc
#define PF_AR_BANDPASS useBandPassFilter
#endif

namespace pfmic {

static const int HIST = 300;  // 15 s at 20 samples a second
struct Sample {
  uint16_t ms;     // time since the previous sample
  float mic;       // biggest |raw sample| in this slot
  float avg;       // sampleAvg
  float agc;       // volumeSmth 0..255
  float pf;        // PF level 0..1
  uint8_t peak;    // AudioReactive peak seen in this slot
};
static Sample hist[HIST];
static int head = 0, count = 0;
static uint32_t lastSlot = 0, peaks = 0;
static float slotMic = 0;
static bool slotPeak = false;
static pixelfox::SoundLevel level;   // same levelling as the PF effects
static float pfNow = 0;
static uint32_t lastPf = 0;

static bool haveAr() {
#ifdef PF_HAVE_AR
  return true;
#else
  return false;
#endif
}

static float volumeNow(bool& peak) {
  peak = false;
  um_data_t* um = nullptr;
  if (!UsermodManager::getUMData(&um, USERMOD_ID_AUDIOREACTIVE) || !um) return -1;
  if (um->u_size > 3 && um->u_data[3]) peak = *(bool*)um->u_data[3];
  return *(float*)um->u_data[0];
}

// Called from the usermod's loop() on every pass.
static void loop() {
  if (!haveAr()) return;
#ifdef PF_HAVE_AR
  float m = fabsf(PF_AR_MIC);
  if (m > slotMic) slotMic = m;
#endif
  bool pk;
  float v = volumeNow(pk);
  if (pk) slotPeak = true;
  uint32_t now = millis();
  if (now - lastPf >= 20 && v >= 0) {
    float dt = (now - lastPf) / 1000.0f;
    lastPf = now;
    pfNow = level.step(v / 255.0f, dt > 0.5f ? 0.02f : dt, 0.5f);
  }
  if (now - lastSlot < 50) return;
  Sample& s = hist[head];
  s.ms = (uint16_t)min<uint32_t>(now - lastSlot, 60000);
  lastSlot = now;
  s.mic = slotMic;
#ifdef PF_HAVE_AR
  s.avg = PF_AR_AVG;
#else
  s.avg = 0;
#endif
  s.agc = v < 0 ? 0 : v;
  s.pf = pfNow;
  s.peak = slotPeak;
  if (slotPeak) peaks++;
  slotMic = 0;
  slotPeak = false;
  head = (head + 1) % HIST;
  if (count < HIST) count++;
}

static void settings(JsonObject o) {
  Usermod* ar = UsermodManager::lookup(USERMOD_ID_AUDIOREACTIVE);
  o[F("firmware")] = String(F("Pixel Fox on WLED ")) + versionString;
  o[F("audioreactive")] = ar != nullptr;
  um_data_t* um = nullptr;
  o[F("enabled")] = UsermodManager::getUMData(&um, USERMOD_ID_AUDIOREACTIVE) && um;
  if (ar) {
    // AudioReactive's own saved settings (pins, gain, squelch, AGC...).
    JsonObject cfg = o.createNestedObject(F("cfg"));
    ar->addToConfig(cfg);
  }
#ifdef PF_HAVE_AR
  o[F("multAgc")] = PF_AR_MULTAGC;
  o[F("sampleAgc")] = PF_AR_SAMPLEAGC;
  o[F("bandPass")] = PF_AR_BANDPASS;
#endif
}

static void sendJson(AsyncWebServerRequest* req) {
  AsyncJsonResponse* r = new AsyncJsonResponse(6144);
  JsonObject root = r->getRoot();
  settings(root.createNestedObject(F("settings")));
  root[F("beats")] = peaks;
  um_data_t* um = nullptr;
  if (UsermodManager::getUMData(&um, USERMOD_ID_AUDIOREACTIVE) && um) {
    JsonArray b = root.createNestedArray(F("bands"));
    uint8_t* f = (uint8_t*)um->u_data[2];
    for (int i = 0; i < 16; i++) b.add(f[i]);
  }
  // The newest samples first is easier to trim; send oldest first anyway.
  int want = req->hasParam("n") ? req->getParam("n")->value().toInt() : 100;
  if (want < 1 || want > HIST) want = HIST;
  if (want > count) want = count;
  JsonArray h = root.createNestedArray(F("hist"));
  for (int k = want; k > 0; k--) {
    const Sample& s = hist[(head - k + HIST) % HIST];
    JsonArray e = h.createNestedArray();
    e.add((int)s.mic);
    e.add(roundf(s.avg * 10) / 10);
    e.add((int)s.agc);
    e.add((int)(s.pf * 100));
    e.add(s.peak);
  }
  r->setLength();
  req->send(r);
}

static void sendCsv(AsyncWebServerRequest* req) {
  String out;
  out.reserve(HIST * 28 + 200);
  out += F("ms,mic_raw,ar_avg,ar_agc_0_255,pf_percent,peak\n");
  uint32_t t = 0;
  for (int k = count; k > 0; k--) {
    const Sample& s = hist[(head - k + HIST) % HIST];
    t += s.ms;
    out += String(t) + ',' + String((int)s.mic) + ',' + String(s.avg, 1) + ',' + String((int)s.agc) + ',' +
           String((int)(s.pf * 100)) + ',' + String(s.peak) + '\n';
  }
  AsyncWebServerResponse* r = req->beginResponse(200, F("text/csv"), out);
  r->addHeader(F("Content-Disposition"), F("attachment; filename=pfmic.csv"));
  req->send(r);
}

static const char PAGE[] PROGMEM = R"HTML(<!DOCTYPE html><html><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>Pixel Fox mic</title>
<style>body{background:#141010;color:#eee;font:15px sans-serif;margin:10px}canvas{width:100%;height:220px;background:#000;border-radius:6px}
.k{display:inline-block;margin:4px 10px 4px 0}.b{display:inline-block;width:5.5%;background:#e8702a;vertical-align:bottom;margin-right:.4%}
a,button{color:#fff;background:#c85a1e;border:0;border-radius:6px;padding:8px 12px;text-decoration:none;margin:4px 4px 4px 0;display:inline-block}
pre{white-space:pre-wrap;font-size:12px;background:#1e1a18;padding:8px;border-radius:6px}</style></head><body>
<h3>Pixel Fox - micrófono en vivo</h3>
<div><span class="k" style="color:#6cf">■ micrófono (crudo)</span><span class="k" style="color:#fd5">■ AR promedio</span>
<span class="k" style="color:#5e5">■ AR después de AGC</span><span class="k" style="color:#f6a">■ efectos PF</span><span class="k">| golpe</span></div>
<canvas id="c" width="900" height="300"></canvas>
<div id="v" style="font-size:18px;margin:6px 0"></div>
<div id="pins" style="font-size:18px;margin:6px 0"></div>
<div id="d" style="font-size:17px;margin:6px 0;padding:8px;border-radius:6px"></div>
<div id="bands" style="height:70px;background:#000;border-radius:6px;padding:2px"></div>
<p><button onclick="p=!p;this.textContent=p?'Seguir':'Pausa'">Pausa</button><a href="/pfmic.csv">Descargar CSV (15 s)</a><a href="/pfmic.json?n=300">JSON</a></p>
<pre id="s"></pre>
<script>
var p=false,c=document.getElementById('c'),g=c.getContext('2d'),H=[];
function line(i,col,max){g.strokeStyle=col;g.lineWidth=2;g.beginPath();H.forEach(function(e,x){var y=c.height-2-Math.min(1,e[i]/max)*(c.height-4);x=x*c.width/299;x?g.lineTo(x,y):g.moveTo(x,y)});g.stroke()}
function draw(){g.fillStyle='#000';g.fillRect(0,0,c.width,c.height);var mm=1;H.forEach(function(e){mm=Math.max(mm,e[0])});
g.fillStyle='#555';H.forEach(function(e,x){if(e[4])g.fillRect(x*c.width/299,0,2,c.height)});
line(0,'#6cf',mm);line(1,'#fd5',Math.max(10,mm/16));line(2,'#5e5',255);line(3,'#f6a',100)}
function tick(){if(p)return setTimeout(tick,300);fetch('/pfmic.json?n=300').then(function(r){return r.json()}).then(function(j){H=j.hist;draw();
var e=H[H.length-1]||[0,0,0,0];document.getElementById('v').innerHTML='mic <b>'+e[0]+'</b> · promedio <b>'+e[1]+'</b>'+(e[1]<1?' (quiet)':'')+' · AGC <b>'+e[2]+'</b>/255 · PF <b>'+e[3]+'%</b> · golpes <b>'+j.beats+'</b>';
var b='';(j.bands||[]).forEach(function(v){b+='<div class="b" style="height:'+(v/255*66+1)+'px"></div>'});document.getElementById('bands').innerHTML=b;
document.getElementById('s').textContent=JSON.stringify(j.settings,null,1);
var ar=(j.settings.cfg||{}).AudioReactive||{},dm=ar.digitalmic||{},pn=dm.pin||[];
document.getElementById('pins').innerHTML='Pines del micrófono en la configuración: SD <b>'+pn[0]+'</b> · WS <b>'+pn[1]+'</b> · SCK <b>'+pn[2]+'</b> (deben ser los GPIO donde están soldados los cables)';
var mx=0;H.forEach(function(e){mx=Math.max(mx,e[0])});var d=document.getElementById('d');
if(H.length<100){d.style.background='#333';d.textContent='Midiendo...'}
else if(mx<150){d.style.background='#7a1d1d';d.innerHTML='<b>Casi no llega señal del micrófono</b> (máximo '+mx+'). Con música fuerte cerca debería pasar de 300. Lo más probable: los pines WS / SCK de arriba no son los GPIO donde están los cables, o L/R no está a GND. Revisa y pulsa Save en Config &gt; Usermods.'}
else if(mx<400){d.style.background='#6b5a12';d.innerHTML='Señal débil (máximo '+mx+'). Acerca el micrófono al sonido o sube Gain.'}
else{d.style.background='#1d5a2a';d.innerHTML='El micrófono entrega señal (máximo '+mx+').'}setTimeout(tick,250)}).catch(function(){setTimeout(tick,1000)})}
tick();
</script></body></html>)HTML";

static void begin() {
  server.on(F("/pfmic.json"), HTTP_GET, sendJson);
  server.on(F("/pfmic.csv"), HTTP_GET, sendCsv);
  server.on(F("/pfmic"), HTTP_GET, [](AsyncWebServerRequest* req) {
    req->send_P(200, F("text/html"), PAGE);
  });
}

}  // namespace pfmic
