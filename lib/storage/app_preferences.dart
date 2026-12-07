import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../core/models.dart';

class AppPreferences {
  AppPreferences(this._prefs);

  static const _keyLastDeviceId = 'scanstack.lastDeviceId';
  static const _keyManualScanners = 'scanstack.manualEsclScanners';
  static const _keyExportPageSize = 'scanstack.exportPageSize';
  static const _keyJpegQuality = 'scanstack.jpegQuality';

  final SharedPreferences _prefs;

  static Future<AppPreferences> create() async {
    final prefs = await SharedPreferences.getInstance();
    return AppPreferences(prefs);
  }

  String? get lastDeviceId => _prefs.getString(_keyLastDeviceId);

  Future<void> setLastDeviceId(String deviceId) async {
    await _prefs.setString(_keyLastDeviceId, deviceId);
  }

  List<ScannerDevice> get manualEsclScanners {
    final raw = _prefs.getStringList(_keyManualScanners) ?? const [];
    final devices = <ScannerDevice>[];
    for (final entry in raw) {
      try {
        final decoded = jsonDecode(entry) as Map<String, dynamic>;
        devices.add(ScannerDevice.fromJson(decoded));
      } catch (_) {
        // Ignore malformed entries.
      }
    }
    return devices;
  }

  Future<void> saveManualEsclScanner(ScannerDevice device) async {
    final existing = manualEsclScanners.where((item) => item.id != device.id).toList()
      ..add(device);
    await _saveManualList(existing);
  }

  Future<void> removeManualEsclScanner(String deviceId) async {
    final remaining = manualEsclScanners.where((item) => item.id != deviceId).toList();
    await _saveManualList(remaining);
  }

  Future<void> _saveManualList(List<ScannerDevice> devices) async {
    final encoded = devices.map((device) => jsonEncode(device.toJson())).toList();
    await _prefs.setStringList(_keyManualScanners, encoded);
  }

  ExportPageSize get exportPageSize {
    final raw = _prefs.getString(_keyExportPageSize);
    return ExportPageSize.values.firstWhere(
      (value) => value.name == raw,
      orElse: () => ExportPageSize.fit,
    );
  }

  Future<void> setExportPageSize(ExportPageSize pageSize) async {
    await _prefs.setString(_keyExportPageSize, pageSize.name);
  }

  double get jpegQuality {
    final stored = _prefs.getDouble(_keyJpegQuality);
    if (stored == null) return 0.85;
    return stored.clamp(0.5, 1.0).toDouble();
  }

  Future<void> setJpegQuality(double quality) async {
    await _prefs.setDouble(_keyJpegQuality, quality.clamp(0.5, 1.0).toDouble());
  }
}
