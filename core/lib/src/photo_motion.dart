import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'screen_record.dart';
import 'studio.dart';

/// "Mi imagen" (v0.36, Mamfred 23.12): a photo from the phone laid over
/// the sign and moving, as one piece of "Mi show". The app renders the
/// motion at the sign's real LED positions (one frame per picture column,
/// one row per LED), so the board plays it like any Studio picture clip.

/// How the photo moves over the sign.
enum PhotoMotion { still, left, right, up, down, zoom, spin }

/// Frames of one round of the motion.
const int photoFrameCount = 60;

/// Largest side of a photo as it is kept in the app.
const int maxPhotoSide = 96;

/// One round of the motion at middle speed, milliseconds.
const int photoRoundMs = 4000;

/// Milliseconds of one round at [speed] (128 = [photoRoundMs]; 255 about
/// four times faster, 0 four times slower).
double photoRoundAt(int speed) => photoRoundMs / math.pow(2, (speed.clamp(0, 255) - 128) / 64);

/// Makes a picture file small for keeping in the app: turned as the
/// camera says, at most [maxPhotoSide] pixels on its longest side, PNG.
/// Throws [FormatException] when [bytes] is not a picture.
Uint8List shrinkPhoto(Uint8List bytes) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) throw const FormatException('not a picture');
  // Transparent parts of a drawing go black (= LEDs off), not to the
  // hidden colour behind them.
  final turned = img.bakeOrientation(decoded);
  final flat = turned.hasAlpha
      ? img.compositeImage(img.Image(width: turned.width, height: turned.height, numChannels: 3), turned)
      : turned;
  var p = flat.convert(numChannels: 3, format: img.Format.uint8);
  final side = math.max(p.width, p.height);
  if (side > maxPhotoSide) {
    final f = maxPhotoSide / side;
    p = img.copyResize(
      p,
      width: math.max(1, (p.width * f).round()),
      height: math.max(1, (p.height * f).round()),
      interpolation: img.Interpolation.average,
    );
  }
  return Uint8List.fromList(img.encodePng(p));
}

/// [png] turned a quarter turn clockwise ("Girar 90°": a wide flag on a
/// tall sign); unchanged when it is not a picture.
Uint8List turnPhoto(Uint8List png) {
  final p = img.decodeImage(png);
  return p == null ? png : Uint8List.fromList(img.encodePng(img.copyRotate(p, angle: 90)));
}

/// One round of [motion] of [photo] over the sign: per frame, the RGB
/// colour of every LED of [leds] (strip order; null = LED not found, dark).
/// Moving, the photo covers the sign like a wallpaper (cut to the sign's
/// shape, never stretched) and sliding motions go round seamlessly.
/// [PhotoMotion.still] shows the whole photo fitted inside the sign, never
/// cut (Mamfred 26.12: "quieta should show the whole picture"); LEDs past
/// its edges stay dark.
List<Uint8List> photoFrames(
  img.Image photo,
  List<math.Point<double>?> leds,
  PhotoMotion motion, {
  int frames = photoFrameCount,
}) {
  final fit = _Cover.of(photo, leds, whole: motion == PhotoMotion.still);
  final w = photo.width, h = photo.height;
  return [
    for (var f = 0; f < frames; f++)
      () {
        final t = f / frames;
        final out = Uint8List(leds.length * 3);
        for (var i = 0; i < leds.length; i++) {
          final p = leds[i];
          if (p == null) continue;
          var (x, y) = fit.at(p);
          switch (motion) {
            case PhotoMotion.still:
              break;
            case PhotoMotion.left:
              x = _wrap(x + t * w, w);
            case PhotoMotion.right:
              x = _wrap(x - t * w, w);
            case PhotoMotion.up:
              y = _wrap(y + t * h, h);
            case PhotoMotion.down:
              y = _wrap(y - t * h, h);
            case PhotoMotion.zoom:
              // In to 1.5x and back out, smoothly.
              final s = 1 + 0.25 * (1 - math.cos(2 * math.pi * t));
              x = fit.cx + (x - fit.cx) / s;
              y = fit.cy + (y - fit.cy) / s;
            case PhotoMotion.spin:
              final a = -2 * math.pi * t, dx = x - fit.cx, dy = y - fit.cy;
              x = fit.cx + dx * math.cos(a) - dy * math.sin(a);
              y = fit.cy + dx * math.sin(a) + dy * math.cos(a);
          }
          if (fit.pads && (x < 0 || y < 0 || x > w || y > h)) continue;
          final px = photo.getPixel(x.floor().clamp(0, w - 1), y.floor().clamp(0, h - 1));
          out[i * 3] = px.r.toInt();
          out[i * 3 + 1] = px.g.toInt();
          out[i * 3 + 2] = px.b.toInt();
        }
        return out;
      }(),
  ];
}

double _wrap(double v, int n) => v - (v / n).floorToDouble() * n;

/// Where each LED falls on the photo when the photo covers the sign, or
/// ([whole]) when the whole photo fits inside it.
class _Cover {
  final double left, top, wid, hgt, offX, offY, visW, visH;

  /// The sign reaches past the photo's edges (whole photo shown).
  final bool pads;

  const _Cover(
    this.left,
    this.top,
    this.wid,
    this.hgt,
    this.offX,
    this.offY,
    this.visW,
    this.visH, {
    this.pads = false,
  });

  double get cx => offX + visW / 2;
  double get cy => offY + visH / 2;

  factory _Cover.of(img.Image photo, List<math.Point<double>?> leds, {bool whole = false}) {
    var l = double.infinity, r = -double.infinity, t = double.infinity, b = -double.infinity;
    for (final p in leds) {
      if (p == null) continue;
      l = math.min(l, p.x);
      r = math.max(r, p.x);
      t = math.min(t, p.y);
      b = math.max(b, p.y);
    }
    if (l > r) return _Cover(0, 0, 1, 1, 0, 0, photo.width.toDouble(), photo.height.toDouble());
    const tiny = 1e-6;
    final wid = math.max(r - l, tiny), hgt = math.max(b - t, tiny);
    // A sign of one row or one column has no shape to fit into: cover it.
    if (r - l < 1e-3 || b - t < 1e-3) whole = false;
    final signAspect = wid / hgt, photoAspect = photo.width / photo.height;
    // Covering cuts the photo's long side; fitting whole pads the sign's.
    if ((photoAspect > signAspect) != whole) {
      final visW = photo.height * signAspect;
      return _Cover(l, t, wid, hgt, (photo.width - visW) / 2, 0, visW, photo.height.toDouble(), pads: whole);
    }
    final visH = photo.width / signAspect;
    return _Cover(l, t, wid, hgt, 0, (photo.height - visH) / 2, photo.width.toDouble(), visH, pads: whole);
  }

  (double, double) at(math.Point<double> p) {
    final u = hgt <= 1e-6 && wid <= 1e-6 ? 0.5 : (p.x - left) / wid;
    final v = hgt <= 1e-6 ? 0.5 : (p.y - top) / hgt;
    return (offX + u * visW, offY + v * visH);
  }
}

/// [photoFrames] of a picture file (PNG, JPEG...); empty when [file] is
/// not a picture.
List<Uint8List> photoFileFrames(
  Uint8List file,
  List<math.Point<double>?> leds,
  PhotoMotion motion, {
  int frames = photoFrameCount,
}) {
  final pic = img.decodeImage(file);
  return pic == null ? const [] : photoFrames(pic, leds, motion, frames: frames);
}

/// A Studio picture from [png] (made by [shrinkPhoto]) lying over the sign
/// like "Mi imagen": rows = the found LEDs of [leds] in strip order, one
/// column per frame (one for [PhotoMotion.still]). [turns] quarter turns
/// clockwise first. Null when [png] is not a picture or no LED was found.
StudioImage? pictureOverSign(
  String id,
  String name,
  Uint8List png,
  List<math.Point<double>?> leds,
  PhotoMotion motion, {
  int turns = 0,
}) {
  final found = leds.whereType<math.Point<double>>().toList();
  final p = _turned(png, turns);
  if (p == null || found.isEmpty) return null;
  final frames = photoFrames(p, found, motion, frames: motion == PhotoMotion.still ? 1 : photoFrameCount);
  return recordingImage(id, name, frames, found.length);
}

/// First frame of [pictureOverSign] at every LED of [leds] (not found =
/// dark), for a preview; null when [png] is not a picture.
Uint8List? pictureOverSignPreview(Uint8List png, List<math.Point<double>?> leds, PhotoMotion motion, {int turns = 0}) {
  final p = _turned(png, turns);
  return p == null ? null : photoFrames(p, leds, motion, frames: 1).first;
}

img.Image? _turned(Uint8List png, int turns) {
  final p = img.decodeImage(png);
  if (p == null || turns % 4 == 0) return p;
  return img.copyRotate(p, angle: 90 * (turns % 4));
}
