import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:snaproll/screens/document_scan_screen.dart';

void main() {
  test('rechaza esquinas cruzadas o fuera de la imagen', () {
    expect(
      isValidDocumentQuadrilateral([0.1, 0.1, 0.9, 0.9, 0.9, 0.1, 0.1, 0.9]),
      isFalse,
    );
    expect(
      isValidDocumentQuadrilateral([-0.1, 0.1, 0.9, 0.1, 0.9, 0.9, 0.1, 0.9]),
      isFalse,
    );
  });

  test('acepta las cuatro esquinas válidas de una hoja', () {
    expect(
      isValidDocumentQuadrilateral([0.1, 0.1, 0.9, 0.1, 0.9, 0.9, 0.1, 0.9]),
      isTrue,
    );
  });

  test('detecta las esquinas de la hoja y la endereza', () {
    const width = 600;
    const height = 480;

    // Hoja clara sobre un fondo oscuro, con las cuatro esquinas inclinadas.
    final quad = <List<double>>[
      [120, 90],
      [490, 120],
      [500, 400],
      [80, 390],
    ];

    final source = img.Image(width: width, height: height);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final inside = _insideQuad(x.toDouble(), y.toDouble(), quad);
        final value = inside ? 238 : 26;
        source.setPixelRgb(x, y, value, value, value + (inside ? 0 : 6));
      }
    }

    final bytes = Uint8List.fromList(img.encodeJpg(source, quality: 92));
    final detected = detectDocumentCorners(bytes);
    expect(detected.length, 8);
    expect(isValidDocumentQuadrilateral(detected), isTrue);

    const expected = <double>[
      0.20,
      0.1875,
      0.8167,
      0.25,
      0.8333,
      0.8333,
      0.1333,
      0.8125,
    ];

    for (var i = 0; i < 4; i++) {
      expect(
        detected[i * 2],
        closeTo(expected[i * 2], 0.04),
        reason: 'esquina ${i + 1} en x',
      );
      expect(
        detected[i * 2 + 1],
        closeTo(expected[i * 2 + 1], 0.04),
        reason: 'esquina ${i + 1} en y',
      );
    }

    final warpedBytes = warpDocument(<String, dynamic>{
      'bytes': bytes,
      'corners': detected,
    });
    final warped = img.decodeImage(warpedBytes);

    expect(warped, isNotNull);
    expect(warped!.width, greaterThan(350));
    expect(warped.height, greaterThan(280));
  });

  test('aplica todos los filtros y el texto queda legible', () {
    const width = 180;
    const height = 120;
    final source = img.Image(width: width, height: height);

    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final textRow = y > 45 && y < 75;
        final textColumn = x > 30 && x < 150 && (x ~/ 9) % 2 == 0;
        final shade = (245 - x * 0.35).round().clamp(0, 255);
        final value = textRow && textColumn ? 35 : shade;
        source.setPixelRgb(x, y, value, value, value);
      }
    }

    for (final filter in DocumentFilter.values) {
      final output = applyDocumentFilter(source.clone(), filter);
      expect(output.width, width, reason: filter.label);
      expect(output.height, height, reason: filter.label);
      expect(
        img.decodeImage(img.encodeJpg(output)),
        isNotNull,
        reason: filter.label,
      );
    }

    final bw = applyDocumentFilter(source.clone(), DocumentFilter.blackWhite);
    var white = 0;
    var black = 0;
    for (final pixel in bw) {
      if (pixel.luminance > 200) white++;
      if (pixel.luminance < 40) black++;
    }
    expect(white, greaterThan(width * height * 0.4));
    expect(black, greaterThan(100));
  });

  test('endereza aplicando un filtro de mejora', () {
    final source = img.Image(width: 240, height: 180);
    for (var y = 0; y < 180; y++) {
      for (var x = 0; x < 240; x++) {
        final value = (225 - x * 0.2).round().clamp(0, 255);
        source.setPixelRgb(x, y, value, value, value);
      }
    }

    final output = warpDocument(<String, dynamic>{
      'bytes': img.encodeJpg(source, quality: 90),
      'corners': <double>[0.1, 0.1, 0.9, 0.1, 0.9, 0.9, 0.1, 0.9],
      'filter': 'shadowless',
    });
    final warped = img.decodeImage(output);

    expect(warped, isNotNull);
    expect(warped!.width, greaterThan(120));
    expect(warped.height, greaterThan(90));
  });
}

bool _insideQuad(double x, double y, List<List<double>> quad) {
  var positive = false;
  var negative = false;

  for (var i = 0; i < quad.length; i++) {
    final a = quad[i];
    final b = quad[(i + 1) % quad.length];
    final cross = (b[0] - a[0]) * (y - a[1]) - (b[1] - a[1]) * (x - a[0]);
    if (cross > 0) positive = true;
    if (cross < 0) negative = true;
    if (positive && negative) return false;
  }

  return true;
}
