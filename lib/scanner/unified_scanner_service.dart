import 'dart:io';

import 'package:cunning_document_scanner/cunning_document_scanner.dart';

import '../core/models.dart';
import '../storage/app_preferences.dart';
import 'camera/camera_scanner_service.dart';
import 'escl/escl_client.dart';
import 'escl/escl_discovery.dart';
import 'escl/escl_xml.dart';
import 'scanner_adapter.dart';

class UnifiedScannerService implements ScannerAdapter {
  UnifiedScannerService({
    required this._preferences,
    CameraScannerService? cameraService,
    EsclClient? esclClient,
    EsclDiscovery? discovery,
  })  : _cameraService = cameraService ?? CameraScannerService(),
        _esclClient = esclClient ?? EsclClient(),
        _discovery = discovery ?? const EsclDiscovery();

  final AppPreferences _preferences;
  final CameraScannerService _cameraService;
  final EsclClient _esclClient;
  final EsclDiscovery _discovery;

  List<ScannerDevice> _discoveredNetworkDevices = const [];
  final Map<String, DeviceCapabilities> _capabilityCache = {};

  static const ScannerDevice cameraDevice = ScannerDevice(
    id: kCameraDeviceId,
    name: 'Document Camera',
    sourceType: ScannerSourceType.camera,
  );

  static const ScannerDevice galleryDevice = ScannerDevice(
    id: kGalleryDeviceId,
    name: 'Photo Library',
    sourceType: ScannerSourceType.gallery,
  );

  @override
  Future<List<ScannerDevice>> listDevices({bool refreshNetwork = false}) async {
    if (refreshNetwork) {
      _discoveredNetworkDevices = await _discovery.discover();
    }

    final manual = _preferences.manualEsclScanners;
    final networkById = <String, ScannerDevice>{};
    for (final device in _discoveredNetworkDevices) {
      networkById[device.id] = device;
    }
    for (final device in manual) {
      networkById.putIfAbsent(device.id, () => device);
    }

    return [
      cameraDevice,
      galleryDevice,
      ...networkById.values,
    ];
  }

  @override
  Future<DeviceCapabilities> getCapabilities(String deviceId) async {
    if (deviceId == kCameraDeviceId || deviceId == kGalleryDeviceId) {
      return const DeviceCapabilities.empty();
    }

    final device = await _findDevice(deviceId);
    if (device == null || device.baseUrl == null) {
      throw const ScanStackException(
        ScannerErrorCode.noScanner,
        'Selected scanner is no longer available.',
      );
    }

    final parsed = await _esclClient.fetchCapabilities(device.baseUrl!);
    _capabilityCache[deviceId] = parsed.capabilities;
    return parsed.capabilities;
  }

  @override
  Future<List<String>> scanPages(
    String deviceId,
    ScanSettings settings,
    Directory tempDir, {
    int maxPages = 50,
  }) async {
    if (deviceId == kCameraDeviceId) {
      return _cameraService.scan(
        source: ScannerSource.camera,
        tempDir: tempDir,
        maxPages: maxPages,
      );
    }
    if (deviceId == kGalleryDeviceId) {
      return _cameraService.scan(
        source: ScannerSource.gallery,
        tempDir: tempDir,
        maxPages: maxPages,
      );
    }

    final device = await _findDevice(deviceId);
    if (device == null || device.baseUrl == null) {
      throw const ScanStackException(
        ScannerErrorCode.noScanner,
        'Selected scanner is no longer available.',
      );
    }

    final capabilities =
        _capabilityCache[deviceId] ?? await getCapabilities(deviceId);
    return _esclClient.scanPages(
      device.baseUrl!,
      settings,
      capabilities,
      tempDir,
      maxPages: maxPages,
    );
  }

  @override
  Future<ScannerDevice> addManualEsclScanner(
    String rawUrlOrHost, {
    String? customName,
  }) async {
    final baseUrl = normalizeEsclBaseUrl(rawUrlOrHost);
    final parsed = await _esclClient.fetchCapabilities(baseUrl);
    final uri = Uri.parse(baseUrl);
    final trimmedCustom = customName?.trim();
    final name = (trimmedCustom != null && trimmedCustom.isNotEmpty)
        ? trimmedCustom
        : parsed.makeAndModel;

    final device = ScannerDevice(
      id: 'escl:$baseUrl',
      name: name,
      sourceType: ScannerSourceType.escl,
      baseUrl: baseUrl,
      host: uri.host,
      isManual: true,
    );
    _capabilityCache[device.id] = parsed.capabilities;
    await _preferences.saveManualEsclScanner(device);
    return device;
  }

  @override
  Future<void> removeManualEsclScanner(String deviceId) async {
    _capabilityCache.remove(deviceId);
    await _preferences.removeManualEsclScanner(deviceId);
  }

  Future<ScannerDevice?> _findDevice(String deviceId) async {
    for (final device in _discoveredNetworkDevices) {
      if (device.id == deviceId) return device;
    }
    for (final device in _preferences.manualEsclScanners) {
      if (device.id == deviceId) return device;
    }
    if (deviceId.startsWith('escl:')) {
      final rawUrl = deviceId.substring('escl:'.length);
      final uri = Uri.tryParse(rawUrl);
      if (uri != null && uri.host.isNotEmpty) {
        return ScannerDevice(
          id: deviceId,
          name: uri.host,
          sourceType: ScannerSourceType.escl,
          baseUrl: rawUrl,
          host: uri.host,
        );
      }
    }
    return null;
  }
}
