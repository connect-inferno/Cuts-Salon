import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// The longest side a QR image is stored at. Plenty for a phone screen and
/// for scanning, and it keeps the file small.
const int kQrMaxSide = 800;

/// Above this the upload is refused by the uploadSalonQr function
/// (directory-project/functions/qr_core.js MAX_BYTES is 400 KB), so the
/// shrinker keeps lowering quality until the image is well under it.
const int kQrTargetBytes = 250 * 1024;

/// Turns whatever the owner picked (a phone screenshot, a PNG from the bank
/// app, a photo of a printed QR) into a small JPEG: cut down to the QR
/// itself when one is found ([findQr]), so it fills the screen; upright, at most
/// [kQrMaxSide] pixels on the long side, transparent areas made white -
/// a QR on a transparent background would otherwise turn black as a JPEG
/// and stop scanning.
///
/// Throws [FormatException] when the bytes are not an image.
Uint8List compressQrImage(Uint8List input) {
  final decoded = img.decodeImage(input);
  if (decoded == null) throw const FormatException('That file is not an image.');

  var image = img.bakeOrientation(decoded);

  final qr = findQr(image);
  if (qr != null) {
    image = img.copyCrop(image, x: qr.left, y: qr.top, width: qr.width, height: qr.height);
  }

  final longest = math.max(image.width, image.height);
  if (longest > kQrMaxSide) {
    image = img.copyResize(
      image,
      width: image.width >= image.height ? kQrMaxSide : null,
      height: image.height > image.width ? kQrMaxSide : null,
      interpolation: img.Interpolation.average,
    );
  }

  if (image.hasAlpha || image.hasPalette) {
    final flat = img.Image(width: image.width, height: image.height);
    img.fill(flat, color: img.ColorRgb8(255, 255, 255));
    img.compositeImage(flat, image);
    image = flat;
  }

  var quality = 85;
  var out = img.encodeJpg(image, quality: quality);
  while (out.length > kQrTargetBytes && quality > 40) {
    quality -= 15;
    out = img.encodeJpg(image, quality: quality);
  }
  return Uint8List.fromList(out);
}

/// Where the QR sits in [picture], with its white border, or null when it
/// can't be found for sure (the whole picture is kept then).
///
/// Every QR has the same square eye in three of its corners. A straight line
/// through an eye's middle, across or down, crosses dark, light, dark,
/// light, dark in widths 1:1:3:1:1, which almost nothing else does.
///
/// shortcut: only a QR that is upright, dark on light. A tilted photo is
/// kept whole; read it with a scanner library if owners upload many of those.
math.Rectangle<int>? findQr(img.Image picture) {
  // Finding it needs far fewer pixels than showing it.
  final scale = math.max(1.0, math.max(picture.width, picture.height) / kQrMaxSide);
  final small = scale == 1
      ? picture
      : img.copyResize(picture, width: (picture.width / scale).round(), interpolation: img.Interpolation.average);
  final w = small.width, h = small.height;
  final light = Uint8List(w * h);
  for (final p in small) {
    // A see-through background is saved as white.
    final a = p.aNormalized;
    light[p.y * w + p.x] = (p.luminanceNormalized * a * 255 + (1 - a) * 255).round().clamp(0, 255);
  }

  // Dim photos need a lower line between dark and light, washed-out ones a higher.
  for (final cut in const [128, 90, 170]) {
    final found = _qrFromEyes(_findEyes(light, w, h, cut));
    if (found == null) continue;
    final (left, top, right, bottom) = found;
    final x0 = math.max(0, (left * scale).floor()), y0 = math.max(0, (top * scale).floor());
    final x1 = math.min(picture.width, (right * scale).ceil()), y1 = math.min(picture.height, (bottom * scale).ceil());
    return math.Rectangle(x0, y0, x1 - x0, y1 - y0);
  }
  return null;
}

/// An eye's middle, and the width of one QR square ("unit").
typedef _Eye = ({double x, double y, double unit});

/// The unit when five runs read 1:1:3:1:1, else null.
double? _eyeUnit(List<int> r) {
  final unit = (r[0] + r[1] + r[2] + r[3] + r[4]) / 7;
  if (unit < 1) return null;
  final slack = math.max(1.0, unit * 0.5);
  for (var i = 0; i < 5; i++) {
    final want = i == 2 ? 3 * unit : unit;
    if ((r[i] - want).abs() > (i == 2 ? slack * 1.5 : slack)) return null;
  }
  return unit;
}

List<_Eye> _findEyes(Uint8List light, int w, int h, int cut) {
  bool dark(int x, int y) => light[y * w + x] < cut;

  // The same pattern read downwards through (x, y).
  (double, double)? down(int x, int y) {
    var top = y;
    while (top > 0 && dark(x, top - 1)) {
      top--;
    }
    var bottom = y;
    while (bottom < h - 1 && dark(x, bottom + 1)) {
      bottom++;
    }
    int run(int from, int step, bool want) {
      var n = 0;
      for (var i = from; i >= 0 && i < h && dark(x, i) == want; i += step) {
        n++;
      }
      return n;
    }

    final up1 = run(top - 1, -1, false), up2 = run(top - 1 - up1, -1, true);
    final dn1 = run(bottom + 1, 1, false), dn2 = run(bottom + 1 + dn1, 1, true);
    final unit = _eyeUnit([up2, up1, bottom - top + 1, dn1, dn2]);
    return unit == null ? null : ((top + bottom + 1) / 2, unit);
  }

  final eyes = <_Eye>[];
  for (var y = 0; y < h; y++) {
    final runs = <int>[]; // widths; the first is always light (maybe 0)
    var x = 0, want = false;
    while (x < w) {
      final from = x;
      while (x < w && dark(x, y) == want) {
        x++;
      }
      runs.add(x - from);
      want = !want;
    }
    var start = 0;
    for (var i = 1; i + 4 < runs.length; i += 2) {
      start += runs[i - 1];
      final across = _eyeUnit(runs.sublist(i, i + 5));
      if (across != null) {
        final cx = start + runs[i] + runs[i + 1] + runs[i + 2] / 2;
        final v = down(cx.floor(), y);
        if (v != null && (v.$2 - across).abs() < math.max(1, across * 0.4)) {
          final known = eyes.any((e) => (e.x - cx).abs() < 3 * across && (e.y - v.$1).abs() < 3 * across);
          if (!known) eyes.add((x: cx, y: v.$1, unit: (across + v.$2) / 2));
        }
      }
      start += runs[i];
    }
  }
  return eyes;
}

/// Three eyes of one size in a square corner make a QR; the biggest wins.
(double, double, double, double)? _qrFromEyes(List<_Eye> eyes) {
  (double, double, double, double)? best;
  var bestSide = 0.0;
  for (final a in eyes) {
    for (final b in eyes) {
      // a is the shared corner, b beside it, c above or below it.
      if ((b.y - a.y).abs() > 3 * a.unit) continue; // keeps a busy photo quick
      for (final c in eyes) {
        final side = (b.x - a.x).abs(), tall = (c.y - a.y).abs();
        final unit = (a.unit + b.unit + c.unit) / 3;
        final near = math.max(2.0, 2 * unit);
        if (side <= bestSide || side < 12 * unit) continue; // the smallest QR is 14 between eyes
        if ((side - tall).abs() > near || (b.y - a.y).abs() > near || (c.x - a.x).abs() > near) continue;
        if ([a, b, c].any((e) => (e.unit - unit).abs() > math.max(1, unit * 0.4))) continue;
        // 3.5 squares to the QR's edge, 4 more of the white border scanners need.
        final edge = 7.5 * unit;
        bestSide = side;
        best = (
          math.min(a.x, b.x) - edge,
          math.min(a.y, c.y) - edge,
          math.max(a.x, b.x) + edge,
          math.max(a.y, c.y) + edge,
        );
      }
    }
  }
  return best;
}
