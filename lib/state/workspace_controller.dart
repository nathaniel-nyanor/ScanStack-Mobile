import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../core/models.dart';
import '../pdf/pdf_exporter.dart';
import '../pipeline/image_pipeline.dart';
import '../scanner/scanner_adapter.dart';
import '../session/document_session.dart';
import '../storage/app_preferences.dart';

typedef PdfExportCallback = Future<File> Function(
  List<PageRecord> pages,
  ExportOptions options,
);

class WorkspaceController extends ChangeNotifier {
  WorkspaceController({
    required this._scanner,
    required DocumentSession session,
    required this._preferences,
    required this._tempRootDir,
    required this._exportsDir,
    ImagePipeline? pipeline,
    PdfExportCallback? exporter,
  })  : _documentSession = session,
        _pipeline = pipeline ?? const IdentityImagePipeline(),
        _exporter = exporter ?? exportPdf;

  final ScannerAdapter _scanner;
  final DocumentSession _documentSession;
  final AppPreferences _preferences;
  final Directory _tempRootDir;
  final Directory _exportsDir;
  final ImagePipeline _pipeline;
  final PdfExportCallback _exporter;

  bool _disposed = false;

  List<ScannerDevice> _devices = const [];
  String _selectedDeviceId = kCameraDeviceId;
  DeviceCapabilities? _capabilities;

  ColorMode _colorMode = ColorMode.color;
  int _resolution = 300;
  String _paperSizeId = 'a4';
  EsclInputSource _inputSource = EsclInputSource.platen;

  SessionSnapshot? _sessionSnapshot;
  String? _selectedPageId;
  SessionSnapshot? _unfinishedSession;

  bool _busy = false;
  bool _discoveringScanners = false;
  String? _statusMessage;
  String? _errorMessage;

  ExportPageSize _exportPageSize = ExportPageSize.fit;
  double _jpegQuality = 0.85;

  List<ScannerDevice> get devices => _devices;
  String get selectedDeviceId => _selectedDeviceId;
  ScannerDevice? get selectedDevice {
    for (final device in _devices) {
      if (device.id == _selectedDeviceId) return device;
    }
    return null;
  }

  DeviceCapabilities? get capabilities => _capabilities;
  ColorMode get colorMode => _colorMode;
  int get resolution => _resolution;
  String get paperSizeId => _paperSizeId;
  EsclInputSource get inputSource => _inputSource;

  SessionSnapshot? get session => _sessionSnapshot;
  List<PageRecord> get pages => _sessionSnapshot?.pages ?? const [];
  String? get selectedPageId => _selectedPageId;

  PageRecord? get selectedPage {
    final currentPages = pages;
    if (currentPages.isEmpty) return null;
    if (_selectedPageId != null) {
      for (final page in currentPages) {
        if (page.id == _selectedPageId) return page;
      }
    }
    return currentPages.last;
  }

  int get selectedPageIndex {
    final target = selectedPage;
    if (target == null) return -1;
    return pages.indexWhere((page) => page.id == target.id);
  }

  SessionSnapshot? get unfinishedSession => _unfinishedSession;

  bool get busy => _busy;
  bool get discoveringScanners => _discoveringScanners;
  String? get statusMessage => _statusMessage;
  String? get errorMessage => _errorMessage;

  ExportPageSize get exportPageSize => _exportPageSize;
  double get jpegQuality => _jpegQuality;

  Future<void> init({bool discoverNetworkOnStartup = true}) async {
    _exportPageSize = _preferences.exportPageSize;
    _jpegQuality = _preferences.jpegQuality;

    _unfinishedSession = await _documentSession.findUnfinished();
    _sessionSnapshot = await _documentSession.ensureCurrent();
    _syncSelectedPage();

    _devices = await _scanner.listDevices(refreshNetwork: false);
    final lastId = _preferences.lastDeviceId;
    if (lastId != null && _devices.any((d) => d.id == lastId)) {
      _selectedDeviceId = lastId;
    } else if (_devices.any((d) => d.id == kCameraDeviceId)) {
      _selectedDeviceId = kCameraDeviceId;
    } else if (_devices.isNotEmpty) {
      _selectedDeviceId = _devices.first.id;
    }

    if (selectedDevice?.sourceType == ScannerSourceType.escl) {
      await _loadCapabilitiesFor(_selectedDeviceId, silent: true);
    }

    _safeNotify();

    if (discoverNetworkOnStartup) {
      unawaited(refreshScanners(silent: true));
    }
  }

  Future<void> refreshScanners({bool silent = false}) async {
    _discoveringScanners = true;
    if (!silent) _errorMessage = null;
    _safeNotify();

    try {
      final listed = await _scanner.listDevices(refreshNetwork: true);
      _devices = listed;

      final lastId = _preferences.lastDeviceId;
      if (!_devices.any((d) => d.id == _selectedDeviceId)) {
        if (lastId != null && _devices.any((d) => d.id == lastId)) {
          _selectedDeviceId = lastId;
        } else if (_devices.isNotEmpty) {
          _selectedDeviceId = _devices.first.id;
        }
      }
    } catch (error) {
      if (!silent) {
        _errorMessage = _formatError(error);
      }
    } finally {
      _discoveringScanners = false;
      _safeNotify();
    }
  }

  Future<void> selectDevice(String deviceId) async {
    _selectedDeviceId = deviceId;
    _errorMessage = null;
    await _preferences.setLastDeviceId(deviceId);

    final device = selectedDevice;
    if (device == null || device.sourceType != ScannerSourceType.escl) {
      _capabilities = null;
      _safeNotify();
      return;
    }

    _safeNotify();
    await _loadCapabilitiesFor(deviceId);
  }

  Future<void> _loadCapabilitiesFor(
    String deviceId, {
    bool silent = false,
  }) async {
    try {
      final caps = await _scanner.getCapabilities(deviceId);
      if (_selectedDeviceId != deviceId) return;
      _capabilities = caps;
      _applyCapabilityDefaults(caps);
      _safeNotify();
    } catch (error) {
      if (!silent) {
        _errorMessage = _formatError(error);
        _safeNotify();
      }
    }
  }

  void _applyCapabilityDefaults(DeviceCapabilities caps) {
    if (caps.colorModes.isNotEmpty && !caps.colorModes.contains(_colorMode)) {
      _colorMode = caps.colorModes.first;
    }
    if (caps.resolutions.isNotEmpty &&
        !caps.resolutions.contains(_resolution)) {
      _resolution = _nearestInt(_resolution, caps.resolutions);
    }
    if (caps.paperSizes.isNotEmpty &&
        !caps.paperSizes.any((size) => size.id == _paperSizeId)) {
      _paperSizeId = caps.paperSizes.first.id;
    }
    if (caps.inputSources.isNotEmpty &&
        !caps.inputSources.contains(_inputSource)) {
      _inputSource = caps.inputSources.first;
    }
  }

  void updateScanSettings({
    ColorMode? colorMode,
    int? resolution,
    String? paperSizeId,
    EsclInputSource? inputSource,
  }) {
    if (colorMode != null) _colorMode = colorMode;
    if (resolution != null) _resolution = resolution;
    if (paperSizeId != null) _paperSizeId = paperSizeId;
    if (inputSource != null) _inputSource = inputSource;
    _safeNotify();
  }

  Future<ScannerDevice> addManualScanner(
    String rawUrlOrHost, {
    String? customName,
  }) async {
    final added = await _scanner.addManualEsclScanner(
      rawUrlOrHost,
      customName: customName,
    );
    _devices = await _scanner.listDevices(refreshNetwork: false);
    await selectDevice(added.id);
    return added;
  }

  Future<void> removeManualScanner(String deviceId) async {
    await _scanner.removeManualEsclScanner(deviceId);
    _devices = await _scanner.listDevices(refreshNetwork: false);
    if (_selectedDeviceId == deviceId) {
      await selectDevice(kCameraDeviceId);
    } else {
      _safeNotify();
    }
  }

  void selectPage(String pageId) {
    _selectedPageId = pageId;
    _safeNotify();
  }

  Future<void> scanNext() async {
    await _runBusy('Scanning...', () async {
      final incomingDir = await _createTempSubdir('incoming');
      final processedDir = await _createTempSubdir('processed');
      try {
        final rawPaths = await _scanner.scanPages(
          _selectedDeviceId,
          _buildScanSettings(),
          incomingDir,
          maxPages: 50,
        );
        final processedPaths = <String>[];
        for (var i = 0; i < rawPaths.length; i++) {
          final ext = p.extension(rawPaths[i]).isNotEmpty
              ? p.extension(rawPaths[i])
              : '.png';
          final dest = p.join(processedDir.path, 'page-$i$ext');
          await _pipeline.process(rawPaths[i], dest);
          processedPaths.add(dest);
        }

        final added = await _documentSession.appendPages(processedPaths);
        _sessionSnapshot = _documentSession.snapshot;
        if (added.isNotEmpty) {
          _selectedPageId = added.last.id;
        }
        await _preferences.setLastDeviceId(_selectedDeviceId);
      } finally {
        await _deleteDirSilently(incomingDir);
        await _deleteDirSilently(processedDir);
      }
    }, ignoreCancelled: true);
  }

  Future<void> rescanSelected() async {
    final target = selectedPage;
    if (target == null) return;

    await _runBusy('Rescanning page...', () async {
      final incomingDir = await _createTempSubdir('incoming');
      final processedDir = await _createTempSubdir('processed');
      try {
        final rawPaths = await _scanner.scanPages(
          _selectedDeviceId,
          _buildScanSettings(),
          incomingDir,
          maxPages: 1,
        );
        if (rawPaths.isEmpty) return;

        final ext = p.extension(rawPaths.first).isNotEmpty
            ? p.extension(rawPaths.first)
            : '.png';
        final processedPath = p.join(processedDir.path, 'replace$ext');
        await _pipeline.process(rawPaths.first, processedPath);

        final replacement = await _documentSession.replacePage(
          target.id,
          processedPath,
        );
        _sessionSnapshot = _documentSession.snapshot;
        _selectedPageId = replacement.id;
      } finally {
        await _deleteDirSilently(incomingDir);
        await _deleteDirSilently(processedDir);
      }
    }, ignoreCancelled: true);
  }

  Future<void> rotateSelected(int delta) async {
    final target = selectedPage;
    if (target == null) return;

    await _runBusy(null, () async {
      await _documentSession.rotatePage(target.id, delta);
      _sessionSnapshot = _documentSession.snapshot;
    });
  }

  Future<void> deleteSelected() async {
    final target = selectedPage;
    if (target == null) return;
    final previousIndex = pages.indexWhere((page) => page.id == target.id);

    await _runBusy(null, () async {
      await _documentSession.deletePage(target.id);
      _sessionSnapshot = _documentSession.snapshot;
      final remaining = pages;
      if (remaining.isEmpty) {
        _selectedPageId = null;
      } else {
        final nextIndex = previousIndex.clamp(0, remaining.length - 1);
        _selectedPageId = remaining[nextIndex].id;
      }
    });
  }

  Future<void> reorderPages(int oldIndex, int newIndex) async {
    final currentPages = pages;
    if (oldIndex < 0 || oldIndex >= currentPages.length) return;
    if (newIndex < 0 || newIndex >= currentPages.length) return;
    if (oldIndex == newIndex) return;

    final reordered = currentPages.map((page) => page.id).toList();
    final moved = reordered.removeAt(oldIndex);
    reordered.insert(newIndex, moved);

    await _runBusy(null, () async {
      await _documentSession.reorderPages(reordered);
      _sessionSnapshot = _documentSession.snapshot;
    });
  }

  Future<void> newDocument() async {
    await _runBusy(null, () async {
      final current = _documentSession.snapshot;
      if (current != null) {
        await _documentSession.discard(current.manifest.id);
      }
      _sessionSnapshot = await _documentSession.create();
      _selectedPageId = null;
    });
  }

  Future<void> resumeUnfinished() async {
    final leftover = _unfinishedSession;
    if (leftover == null) return;

    await _runBusy(null, () async {
      final current = _documentSession.snapshot;
      if (current != null &&
          current.pages.isEmpty &&
          current.manifest.id != leftover.manifest.id) {
        await _documentSession.discard(current.manifest.id);
      }
      _sessionSnapshot = await _documentSession.resume(leftover.manifest.id);
      _unfinishedSession = null;
      _syncSelectedPage();
    });
  }

  Future<void> discardUnfinished() async {
    final leftover = _unfinishedSession;
    if (leftover == null) return;

    await _runBusy(null, () async {
      await _documentSession.discard(leftover.manifest.id);
      _unfinishedSession = null;
    });
  }

  Future<File?> exportDocument({
    required String filename,
    required ExportPageSize pageSize,
    required double jpegQuality,
  }) async {
    File? outputFile;
    await _runBusy('Building PDF...', () async {
      final snapshot = _documentSession.assertNotEmpty();
      final sanitized = _sanitizePdfFilename(filename);
      await _exportsDir.create(recursive: true);
      final targetPath = p.join(_exportsDir.path, sanitized);

      await _preferences.setExportPageSize(pageSize);
      await _preferences.setJpegQuality(jpegQuality);
      _exportPageSize = pageSize;
      _jpegQuality = jpegQuality;

      outputFile = await _exporter(
        snapshot.pages,
        ExportOptions(
          outputPath: targetPath,
          pageSize: pageSize,
          jpegQuality: jpegQuality,
        ),
      );
    });
    return outputFile;
  }

  Future<void> clearSessionAfterExport() async {
    await newDocument();
  }

  void clearError() {
    if (_errorMessage == null) return;
    _errorMessage = null;
    _safeNotify();
  }

  ScanSettings _buildScanSettings() {
    final device = selectedDevice;
    if (device == null || device.sourceType != ScannerSourceType.escl) {
      return const ScanSettings();
    }
    return ScanSettings(
      colorMode: _colorMode,
      resolution: _resolution,
      paperSizeId: _paperSizeId,
      inputSource: _inputSource,
    );
  }

  void _syncSelectedPage() {
    final currentPages = pages;
    if (currentPages.isEmpty) {
      _selectedPageId = null;
      return;
    }
    if (_selectedPageId == null ||
        !currentPages.any((page) => page.id == _selectedPageId)) {
      _selectedPageId = currentPages.last.id;
    }
  }

  Future<void> _runBusy(
    String? status,
    Future<void> Function() action, {
    bool ignoreCancelled = false,
  }) async {
    if (_busy) return;
    _busy = true;
    _statusMessage = status;
    _errorMessage = null;
    _safeNotify();

    try {
      await action();
    } on ScanStackException catch (error) {
      if (!(ignoreCancelled && error.code == ScannerErrorCode.cancelled)) {
        _errorMessage = error.message;
      }
    } catch (error) {
      _errorMessage = _formatError(error);
    } finally {
      _busy = false;
      _statusMessage = null;
      _safeNotify();
    }
  }

  Future<Directory> _createTempSubdir(String prefix) async {
    final dir = Directory(
      p.join(
        _tempRootDir.path,
        '$prefix-${DateTime.now().microsecondsSinceEpoch}',
      ),
    );
    await dir.create(recursive: true);
    return dir;
  }

  Future<void> _deleteDirSilently(Directory dir) async {
    try {
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
    } catch (_) {}
  }

  int _nearestInt(int wanted, List<int> options) {
    return options.reduce(
      (best, current) =>
          (current - wanted).abs() < (best - wanted).abs() ? current : best,
    );
  }

  String _sanitizePdfFilename(String raw) {
    var cleaned = raw.trim().replaceAll(RegExp(r'[\\/:*?"<>|]+'), '_');
    if (cleaned.isEmpty) {
      cleaned = 'ScanStack';
    }
    if (!cleaned.toLowerCase().endsWith('.pdf')) {
      cleaned = '$cleaned.pdf';
    }
    return cleaned;
  }

  String _formatError(Object error) {
    if (error is ScanStackException) return error.message;
    return error.toString();
  }

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
