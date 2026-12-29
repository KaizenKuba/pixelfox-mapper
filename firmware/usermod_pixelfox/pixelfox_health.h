// Pixel Fox board health: why the board restarted last time and how much
// memory it has, so a "the sign stops and I have to reset it" report comes
// with hard data (Mamfred 29.12: the fox and the tree on one board stopped
// after "Enviar al letrero").
//
// A small record in RTC memory survives a restart (not a power cut): the
// uptime, the lowest free memory and the running effect, written every
// second. After a restart by a crash, a watchdog of the chip or a power dip,
// the /json/info line "Pixel Fox board" says what happened and when.
// Memory = internal RAM only (on an ESP32-S3 the PSRAM would hide a shortage).
//
// Copyright (c) 2026 Quba Laser Lab. EUPL-1.2 (same as WLED).
#pragma once

#include "wled.h"
#ifdef ARDUINO_ARCH_ESP32
#include <esp_attr.h>
#include <esp_heap_caps.h>
#include <esp_system.h>
#endif

namespace pfhealth {

static const uint32_t MAGIC = 0x50465831u;  // "PFX1"

struct Record {
  uint32_t magic;
  uint32_t uptimeS;     // seconds since boot at the last write
  uint32_t minFreeKb;   // lowest free heap since boot (kB)
  uint8_t fx;           // effect running on segment 0
  uint8_t pad[3];
};

#ifdef ARDUINO_ARCH_ESP32
RTC_NOINIT_ATTR static Record rtcRecord;
#else
static Record rtcRecord;
#endif

static Record last;          // the record from before this boot (magic 0 = none)
static int resetReason = 0;  // esp_reset_reason() of this boot
static uint32_t lastWrite = 0;

static inline uint32_t freeKb() {
#ifdef ARDUINO_ARCH_ESP32
  return heap_caps_get_free_size(MALLOC_CAP_INTERNAL | MALLOC_CAP_8BIT) / 1024;
#else
  return ESP.getFreeHeap() / 1024;
#endif
}

static inline uint32_t minFreeKb() {
#ifdef ARDUINO_ARCH_ESP32
  return heap_caps_get_minimum_free_size(MALLOC_CAP_INTERNAL | MALLOC_CAP_8BIT) / 1024;
#else
  return freeKb();
#endif
}

static inline uint32_t largestKb() {
#ifdef ARDUINO_ARCH_ESP32
  return heap_caps_get_largest_free_block(MALLOC_CAP_INTERNAL | MALLOC_CAP_8BIT) / 1024;
#else
  return freeKb();
#endif
}

static void begin() {
#ifdef ARDUINO_ARCH_ESP32
  resetReason = (int)esp_reset_reason();
#endif
  last = rtcRecord.magic == MAGIC ? rtcRecord : Record{};
  rtcRecord = Record{};
  rtcRecord.magic = MAGIC;
  // A crash before the first loop() write must not read "0 kB, effect 0".
  rtcRecord.minFreeKb = minFreeKb();
  rtcRecord.fx = 255;
}

static void loop() {
  if (millis() - lastWrite < 1000) return;
  lastWrite = millis();
  rtcRecord.magic = MAGIC;
  rtcRecord.uptimeS = millis() / 1000;
  rtcRecord.minFreeKb = minFreeKb();
  rtcRecord.fx = strip.getSegmentsNum() ? strip.getSegment(0).mode : 255;
}

// Why this boot happened, in plain words; nullptr = a normal start.
static const __FlashStringHelper* reasonText() {
#ifdef ARDUINO_ARCH_ESP32
  switch ((esp_reset_reason_t)resetReason) {
    case ESP_RST_TASK_WDT:
    case ESP_RST_INT_WDT:
    case ESP_RST_WDT: return F("hung, the watchdog restarted it");
    case ESP_RST_PANIC: return F("crashed and restarted");
    case ESP_RST_BROWNOUT: return F("power dipped (brownout): check the power supply");
    default: return nullptr;
  }
#else
  return nullptr;
#endif
}

// /json/info "u" line: "memory 41 kB (lowest 18 kB, block 20 kB)" and,
// after an unexpected restart, what was running before it.
static void addInfo(JsonObject& user) {
  JsonArray a = user.createNestedArray(F("Pixel Fox board"));
  String s = String(F("memory ")) + String(freeKb()) + F(" kB (lowest ") + String(minFreeKb()) +
             F(" kB, block ") + String(largestKb()) + F(" kB)");
  const __FlashStringHelper* why = reasonText();
  if (why) {
    s += F(" - last restart: ");
    s += why;
    if (last.magic == MAGIC) {
      s += String(F(" after ")) + String(last.uptimeS / 60) + F(" min, lowest memory ") +
           String(last.minFreeKb) + F(" kB");
      if (last.fx != 255) s += String(F(", effect ")) + String(last.fx);
    }
  }
  a.add(s);
}

}  // namespace pfhealth
