import 'dart:typed_data';

import 'gray.dart';

enum FrameKind { dark, full, bit }

/// One photo of the scan: which LEDs are on.
class ScanFrame {
  final FrameKind kind;

  /// Bit number for [FrameKind.bit] frames, else -1.
  final int bit;

  /// true = the inverse pattern of [bit].
  final bool inverted;

  const ScanFrame._(this.kind, this.bit, this.inverted);
  const ScanFrame.dark() : this._(FrameKind.dark, -1, false);
  const ScanFrame.full() : this._(FrameKind.full, -1, false);
  const ScanFrame.bit(int bit, {bool inverted = false})
      : this._(FrameKind.bit, bit, inverted);

  @override
  String toString() => switch (kind) {
        FrameKind.dark => 'dark',
        FrameKind.full => 'full',
        FrameKind.bit => 'bit$bit${inverted ? "'" : ""}',
      };
}

/// The list of photos for a binary (Gray code) scan.
///
/// Photo order: dark, full, then for each bit the pattern and its inverse.
/// 600 LEDs -> 10 bits -> 22 photos. 4000 LEDs -> 12 bits -> 26 photos.
class ScanPlan {
  /// LEDs this scan reads (codes 0..ledCount-1).
  final int ledCount;
  final int bits;
  final List<ScanFrame> frames;

  /// Scan of one part of a big sign: code k is strip LED [first] + k, the
  /// rest of the strip ([stripLength] LEDs in all) stays dark.
  final int first;
  final int stripLength;

  ScanPlan._(this.ledCount, this.bits, this.frames, [this.first = 0, int? stripLength])
      : stripLength = stripLength ?? ledCount;

  /// Only LEDs [first]..[first]+[count]-1 of a strip of [stripLength].
  factory ScanPlan.part(int stripLength, int first, int count) {
    final p = ScanPlan(count);
    return ScanPlan._(p.ledCount, p.bits, p.frames, first, stripLength);
  }

  factory ScanPlan(int ledCount) {
    final bits = bitsFor(ledCount);
    final frames = <ScanFrame>[
      const ScanFrame.dark(),
      const ScanFrame.full(),
      for (var b = 0; b < bits; b++) ...[
        ScanFrame.bit(b),
        ScanFrame.bit(b, inverted: true),
      ],
    ];
    return ScanPlan._(ledCount, bits, List.unmodifiable(frames));
  }

  int get photoCount => frames.length;

  bool isOn(ScanFrame frame, int led) {
    switch (frame.kind) {
      case FrameKind.dark:
        return false;
      case FrameKind.full:
        return true;
      case FrameKind.bit:
        final set = (toGray(led) >> frame.bit) & 1 == 1;
        return set != frame.inverted;
    }
  }

  /// On/off mask for every LED of the strip in [frame].
  List<bool> mask(ScanFrame frame) => List<bool>.generate(stripLength, (i) {
        final k = i - first;
        return k >= 0 && k < ledCount && isOn(frame, k);
      }, growable: false);

  /// RGB bytes (3 per LED) to send to the sign for [frame].
  /// Scan colour is white by default; keep it dim enough that LEDs don't
  /// bloom into each other on camera.
  Uint8List rgb(ScanFrame frame, {int r = 160, int g = 160, int b = 160}) {
    final out = Uint8List(stripLength * 3);
    for (var k = 0; k < ledCount; k++) {
      final i = first + k;
      if (i < stripLength && isOn(frame, k)) {
        out[i * 3] = r;
        out[i * 3 + 1] = g;
        out[i * 3 + 2] = b;
      }
    }
    return out;
  }
}
