// QR images are shrunk on the phone before upload: the upload function
// refuses anything that is not a small JPEG (directory-project/functions).

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:qr_flutter/qr_flutter.dart';

import 'package:mobile/data/qr_image.dart';

bool _isJpeg(Uint8List b) => b.length > 3 && b[0] == 0xff && b[1] == 0xd8 && b[2] == 0xff;

/// A real QR, [unit] pixels a square, drawn on [page] with its corner at (x, y).
int _drawQr(img.Image page, {required int x, required int y, required int unit, img.Color? ink}) {
  final qr = QrImage(QrCode.fromData(
    data: 'upi://pay?pa=salon@bank&pn=Test%20Salon&cu=INR',
    errorCorrectLevel: QrErrorCorrectLevel.M,
  ));
  for (var r = 0; r < qr.moduleCount; r++) {
    for (var c = 0; c < qr.moduleCount; c++) {
      if (!qr.isDark(r, c)) continue;
      img.fillRect(page,
          x1: x + c * unit, y1: y + r * unit, x2: x + (c + 1) * unit - 1, y2: y + (r + 1) * unit - 1,
          color: ink ?? img.ColorRgb8(0, 0, 0));
    }
  }
  return qr.moduleCount * unit;
}

img.Image _page(int w, int h, [int shade = 255]) =>
    img.fill(img.Image(width: w, height: h), color: img.ColorRgb8(shade, shade, shade));

void main() {
  test('a tall payment screenshot is cut down to its QR and white border', () {
    final page = _page(1080, 2400);
    // The app's own dark header, and a name in thick letters above the QR.
    img.fillRect(page, x1: 0, y1: 0, x2: 1079, y2: 200, color: img.ColorRgb8(20, 40, 90));
    img.fillRect(page, x1: 300, y1: 400, x2: 780, y2: 460, color: img.ColorRgb8(0, 0, 0));
    final size = _drawQr(page, x: 240, y: 800, unit: 18);

    final cut = findQr(page)!;
    expect(cut.left, lessThanOrEqualTo(240 - 3 * 18));
    expect(cut.top, lessThanOrEqualTo(800 - 3 * 18));
    expect(cut.right, greaterThanOrEqualTo(240 + size + 3 * 18));
    expect(cut.bottom, greaterThanOrEqualTo(800 + size + 3 * 18));
    expect(cut.width, lessThan(size + 10 * 18));

    final back = img.decodeJpg(compressQrImage(Uint8List.fromList(img.encodePng(page))))!;
    expect((back.width - back.height).abs(), lessThan(8), reason: 'square now, not 1080 x 2400');
  });

  test('a coloured QR, a dim photo and one at the very edge are all kept whole', () {
    for (final (page, x, unit, ink) in [
      (_page(900, 1600), 200, 12, img.ColorRgb8(30, 70, 160)),
      (_page(900, 1600, 115), 200, 12, img.ColorRgb8(25, 25, 25)),
      (_page(900, 1600), 0, 12, img.ColorRgb8(0, 0, 0)),
    ]) {
      final size = _drawQr(page, x: x, y: 500, unit: unit, ink: ink);
      final cut = findQr(page)!;
      expect(cut.left, lessThanOrEqualTo(x));
      expect(cut.top, lessThanOrEqualTo(500));
      expect(cut.right, greaterThanOrEqualTo(x + size));
      expect(cut.bottom, greaterThanOrEqualTo(500 + size));
    }
  });

  test('no QR, or only part of one: the picture is left alone', () {
    expect(findQr(_page(600, 900)), isNull);
    final half = _page(600, 900);
    final size = _drawQr(half, x: 100, y: 100, unit: 10);
    img.fillRect(half, x1: 100, y1: 100 + size ~/ 2, x2: 599, y2: 899, color: img.ColorRgb8(255, 255, 255));
    expect(findQr(half), isNull);
  });

  test('a big screenshot comes out as a small JPEG, long side 800', () {
    final big = img.Image(width: 1600, height: 2400);
    img.fill(big, color: img.ColorRgb8(250, 250, 250));
    img.fillRect(big, x1: 300, y1: 600, x2: 1300, y2: 1600, color: img.ColorRgb8(0, 0, 0));

    final out = compressQrImage(Uint8List.fromList(img.encodePng(big)));
    final back = img.decodeJpg(out)!;

    expect(_isJpeg(out), isTrue);
    expect(back.height, kQrMaxSide);
    expect(back.width, 533);
    expect(out.length, lessThan(kQrTargetBytes));
  });

  test('a transparent PNG gets a white background, not black', () {
    final clear = img.Image(width: 200, height: 200, numChannels: 4);
    img.fill(clear, color: img.ColorRgba8(0, 0, 0, 0));

    final back = img.decodeJpg(compressQrImage(Uint8List.fromList(img.encodePng(clear))))!;
    final p = back.getPixel(100, 100);

    expect(p.r, greaterThan(240));
    expect(p.g, greaterThan(240));
    expect(p.b, greaterThan(240));
  });

  test('a small image is not blown up', () {
    final small = img.Image(width: 300, height: 300);
    final back = img.decodeJpg(compressQrImage(Uint8List.fromList(img.encodePng(small))))!;
    expect(back.width, 300);
  });

  test('a file that is not an image is refused', () {
    expect(() => compressQrImage(Uint8List.fromList('hello'.codeUnits)), throwsFormatException);
  });
}
