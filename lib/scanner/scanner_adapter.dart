import 'dart:io';

import '../core/models.dart';

const String kCameraDeviceId = 'device:camera';
const String kGalleryDeviceId = 'device:gallery';

abstract class ScannerAdapter {
  Future<List<ScannerDevice>> listDevices({bool refreshNetwork = false});

  Future<DeviceCapabilities> getCapabilities(String deviceId);

  Future<List<String>> scanPages(
    String deviceId,
    ScanSettings settings,
    Directory tempDir, {
    int maxPages = 50,
  });

  Future<ScannerDevice> addManualEsclScanner(
    String rawUrlOrHost, {
    String? customName,
  });

  Future<void> removeManualEsclScanner(String deviceId);
}
