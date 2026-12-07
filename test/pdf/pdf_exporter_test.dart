import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:scanstack_mobile/core/models.dart';
import 'package:scanstack_mobile/pdf/pdf_exporter.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('scanstack_pdf_test_');
  });

  tearDown(() async {
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  Future<PageRecord> makeTestImagePage(
    String id, {
    required int width,
    required int height,
    required bool asJpeg,
    int rotation = 0,
  }) async {
    final image = img.Image(width: width, height: height);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        image.setPixelRgba(
          x,
          y,
          (x * 7) % 255,
          (y * 11) % 255,
          ((x + y) * 3) % 255,
          255,
        );
      }
    }
    final filename = '$id.${asJpeg ? 'jpg' : 'png'}';
    final path = p.join(tempDir.path, filename);
    final bytes = asJpeg ? img.encodeJpg(image, quality: 95) : img.encodePng(image);
    await File(path).writeAsBytes(bytes, flush: true);
    return PageRecord(
      id: id,
      filename: filename,
      path: path,
      rotation: rotation,
      insertedAt: '2026-01-01T00:00:00.000Z',
    );
  }

  test('exportPdf throws emptyDocument when pages list is empty', () async {
    await expectLater(
      exportPdf(
        const [],
        ExportOptions(outputPath: p.join(tempDir.path, 'empty.pdf')),
      ),
      throwsA(
        isA<ScanStackException>().having((e) => e.code, 'code', ScannerErrorCode.emptyDocument),
      ),
    );
  });

  test('exportPdf produces valid multi-page PDFs for Fit, A4, Letter and all rotations', () async {
    final pages = [
      await makeTestImagePage('p1', width: 120, height: 80, asJpeg: false, rotation: 0),
      await makeTestImagePage('p2', width: 120, height: 80, asJpeg: true, rotation: 90),
      await makeTestImagePage('p3', width: 90, height: 140, asJpeg: false, rotation: 180),
      await makeTestImagePage('p4', width: 120, height: 80, asJpeg: true, rotation: 270),
    ];

    for (final size in ExportPageSize.values) {
      final outPath = p.join(tempDir.path, 'out_${size.name}.pdf');
      final file = await exportPdf(
        pages,
        ExportOptions(outputPath: outPath, pageSize: size, jpegQuality: 0.85),
      );
      expect(await file.exists(), isTrue);
      final bytes = await file.readAsBytes();
      expect(utf8.decode(bytes.take(5).toList()), '%PDF-');
      expect(bytes.length, greaterThan(400));
    }
  });

  test('exportPdf respects jpegQuality compression setting', () async {
    final page = await makeTestImagePage('q1', width: 240, height: 240, asJpeg: false);
    final lowOut = await exportPdf(
      [page],
      ExportOptions(
        outputPath: p.join(tempDir.path, 'low.pdf'),
        pageSize: ExportPageSize.fit,
        jpegQuality: 0.5,
      ),
    );
    final highOut = await exportPdf(
      [page],
      ExportOptions(
        outputPath: p.join(tempDir.path, 'high.pdf'),
        pageSize: ExportPageSize.fit,
        jpegQuality: 1.0,
      ),
    );

    expect(await lowOut.length(), lessThan(await highOut.length()));
  });
}
