import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../core/models.dart';

class _PageExportInput {
  const _PageExportInput({
    required this.path,
    required this.rotation,
  });

  final String path;
  final int rotation;
}

Future<File> exportPdf(List<PageRecord> pages, ExportOptions options) async {
  if (pages.isEmpty) {
    throw const ScanStackException(
      ScannerErrorCode.emptyDocument,
      'Scan at least one page before saving a PDF.',
    );
  }

  final inputs = pages
      .map((page) => _PageExportInput(path: page.path, rotation: page.rotation))
      .toList(growable: false);
  final pageSize = options.pageSize;
  final quality = (options.jpegQuality.clamp(0.5, 1.0) * 100).round();

  final pdfBytes = await Isolate.run<Uint8List>(
    () => _buildPdfBytes(inputs, pageSize, quality),
  );

  final outFile = File(options.outputPath);
  await outFile.parent.create(recursive: true);
  await outFile.writeAsBytes(pdfBytes, flush: true);
  return outFile;
}

Future<Uint8List> _buildPdfBytes(
  List<_PageExportInput> inputs,
  ExportPageSize pageSize,
  int jpegQuality,
) async {
  final doc = pw.Document();

  for (final item in inputs) {
    final rawBytes = File(item.path).readAsBytesSync();
    final decoded = img.decodeImage(rawBytes);
    if (decoded == null) {
      throw ScanStackException(
        ScannerErrorCode.scanFailed,
        'Could not decode image for PDF export: ${item.path}',
      );
    }

    final baked = img.bakeOrientation(decoded);
    final normalizedRotation = normalizeRotation(item.rotation);
    final rotated = normalizedRotation == 0
        ? baked
        : img.copyRotate(baked, angle: normalizedRotation);

    final jpgBytes = Uint8List.fromList(
      img.encodeJpg(rotated, quality: jpegQuality),
    );
    final pdfImage = pw.MemoryImage(jpgBytes);

    final PdfPageFormat format = switch (pageSize) {
      ExportPageSize.a4 => PdfPageFormat.a4,
      ExportPageSize.letter => PdfPageFormat.letter,
      ExportPageSize.fit => PdfPageFormat(
          rotated.width.toDouble(),
          rotated.height.toDouble(),
          marginAll: 0,
        ),
    };

    doc.addPage(
      pw.Page(
        pageFormat: format,
        margin: pw.EdgeInsets.zero,
        build: (context) => pw.Center(
          child: pw.Image(pdfImage, fit: pw.BoxFit.contain),
        ),
      ),
    );
  }

  return doc.save();
}
