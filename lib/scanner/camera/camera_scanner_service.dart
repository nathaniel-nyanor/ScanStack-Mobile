import 'dart:io';

import 'package:cunning_document_scanner/cunning_document_scanner.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../core/models.dart';

typedef DocumentScanCallback = Future<ScanResult?> Function({
  required int noOfPages,
  required ScannerSource scannerSource,
  required ScanOutput output,
  required AndroidScannerMode androidScannerMode,
  IosScannerOptions? iosScannerOptions,
});

typedef CleanScannerCacheCallback = Future<void> Function();

class CameraScannerService {
  CameraScannerService({
    DocumentScanCallback? scanDocuments,
    CleanScannerCacheCallback? cleanCache,
    Uuid? uuid,
  })  : _scanDocuments = scanDocuments ?? CunningDocumentScanner.scanDocuments,
        _cleanCache = cleanCache ?? CunningDocumentScanner.cleanCache,
        _uuid = uuid ?? const Uuid();

  final DocumentScanCallback _scanDocuments;
  final CleanScannerCacheCallback _cleanCache;
  final Uuid _uuid;

  Future<List<String>> scan({
    required ScannerSource source,
    required Directory tempDir,
    int maxPages = 50,
  }) async {
    await tempDir.create(recursive: true);

    final ScanResult? result;
    try {
      result = await _scanDocuments(
        noOfPages: maxPages,
        scannerSource: source,
        output: ScanOutput.images,
        androidScannerMode: AndroidScannerMode.full,
        iosScannerOptions: IosScannerOptions(
          imageFormat: IosImageFormat.png,
        ),
      );
    } on CunningDocumentScannerException catch (error) {
      if (error.code == 'permission_denied') {
        throw ScanStackException(
          ScannerErrorCode.permissionDenied,
          error.message.isNotEmpty
              ? error.message
              : 'Camera permission was denied.',
          details: error,
        );
      }
      throw ScanStackException(
        ScannerErrorCode.scanFailed,
        error.message.isNotEmpty
            ? error.message
            : 'Camera document scan failed.',
        details: error,
      );
    } catch (error) {
      throw ScanStackException(
        ScannerErrorCode.scanFailed,
        'Camera document scan failed: $error',
        details: error,
      );
    }

    if (result == null || result.images.isEmpty) {
      throw const ScanStackException(
        ScannerErrorCode.cancelled,
        'Scan cancelled.',
      );
    }

    final copiedPaths = <String>[];
    try {
      for (final sourcePath in result.images) {
        final sourceFile = File(sourcePath);
        if (!await sourceFile.exists()) continue;
        final ext = p.extension(sourcePath).toLowerCase();
        final normalizedExt = (ext == '.jpg' || ext == '.jpeg') ? '.jpg' : '.png';
        final targetPath = p.join(tempDir.path, '${_uuid.v4()}$normalizedExt');
        await sourceFile.copy(targetPath);
        copiedPaths.add(targetPath);
      }
    } finally {
      try {
        await _cleanCache();
      } catch (_) {
        // Best-effort cache cleanup; do not fail a completed scan.
      }
    }

    if (copiedPaths.isEmpty) {
      throw const ScanStackException(
        ScannerErrorCode.scanFailed,
        'No readable scan images were produced.',
      );
    }

    return copiedPaths;
  }
}
