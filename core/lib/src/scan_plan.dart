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
  final int ledCount;
  final int bits;
  final List<ScanFrame> frames;

  ScanPlan._(this.ledCount, this.bits, this.frames);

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

  /// On/off mask for every LED in [frame].
  List<bool> mask(ScanFrame frame) =>
      List<bool>.generate(ledCount, (i) => isOn(frame, i), growable: false);

  /// RGB bytes (3 per LED) to send to the sign for [frame].
  /// Scan colour is white by default; keep it dim enough that LEDs don't
  /// bloom into each other on camera.
  Uint8List rgb(ScanFrame frame, {int r = 160, int g = 160, int b = 160}) {
    final out = Uint8List(ledCount * 3);
    for (var i = 0; i < ledCount; i++) {
      if (isOn(frame, i)) {
        out[i * 3] = r;
        out[i * 3 + 1] = g;
        out[i * 3 + 2] = b;
      }
    }
    return out;
  }
}
