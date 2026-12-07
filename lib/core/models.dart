import 'dart:io';

enum ScannerSourceType { camera, gallery, escl }

enum ColorMode {
  color('Colour'),
  grayscale('Grayscale'),
  blackAndWhite('Black and white');

  const ColorMode(this.label);
  final String label;
}

enum ExportPageSize {
  fit('Fit to image'),
  a4('A4'),
  letter('Letter');

  const ExportPageSize(this.label);
  final String label;
}

enum EsclInputSource {
  platen('Flatbed'),
  feeder('Feeder');

  const EsclInputSource(this.label);
  final String label;
}

enum ScannerErrorCode {
  noScanner,
  disconnected,
  busy,
  cancelled,
  backendUnavailable,
  unsupportedSetting,
  scanFailed,
  permissionDenied,
  emptyDocument,
  notFound,
  invalidUrl,
}

class ScanStackException implements Exception {
  const ScanStackException(this.code, this.message, {this.details});

  final ScannerErrorCode code;
  final String message;
  final Object? details;

  @override
  String toString() => 'ScanStackException(${code.name}): $message';
}

class PaperSize {
  const PaperSize({
    required this.id,
    required this.name,
    required this.widthMm,
    required this.heightMm,
  });

  final String id;
  final String name;
  final double widthMm;
  final double heightMm;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PaperSize &&
          id == other.id &&
          name == other.name &&
          widthMm == other.widthMm &&
          heightMm == other.heightMm;

  @override
  int get hashCode => Object.hash(id, name, widthMm, heightMm);
}

const List<PaperSize> standardPaperSizesMm = [
  PaperSize(id: 'a4', name: 'A4', widthMm: 210, heightMm: 297),
  PaperSize(id: 'letter', name: 'Letter', widthMm: 215.9, heightMm: 279.4),
  PaperSize(id: 'legal', name: 'Legal', widthMm: 215.9, heightMm: 355.6),
  PaperSize(id: 'a5', name: 'A5', widthMm: 148, heightMm: 210),
];

class ScanAreaMm {
  const ScanAreaMm({
    this.left = 0,
    this.top = 0,
    required this.width,
    required this.height,
  });

  final double left;
  final double top;
  final double width;
  final double height;
}

class ScannerDevice {
  const ScannerDevice({
    required this.id,
    required this.name,
    required this.sourceType,
    this.baseUrl,
    this.host,
    this.isManual = false,
  });

  final String id;
  final String name;
  final ScannerSourceType sourceType;
  final String? baseUrl;
  final String? host;
  final bool isManual;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'sourceType': sourceType.name,
        if (baseUrl != null) 'baseUrl': baseUrl,
        if (host != null) 'host': host,
        'isManual': isManual,
      };

  factory ScannerDevice.fromJson(Map<String, dynamic> json) {
    final sourceStr = json['sourceType'] as String? ?? 'escl';
    final sourceType = ScannerSourceType.values.firstWhere(
      (value) => value.name == sourceStr,
      orElse: () => ScannerSourceType.escl,
    );
    return ScannerDevice(
      id: json['id'] as String,
      name: json['name'] as String,
      sourceType: sourceType,
      baseUrl: json['baseUrl'] as String?,
      host: json['host'] as String?,
      isManual: json['isManual'] as bool? ?? false,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ScannerDevice &&
          id == other.id &&
          name == other.name &&
          sourceType == other.sourceType &&
          baseUrl == other.baseUrl &&
          host == other.host &&
          isManual == other.isManual;

  @override
  int get hashCode =>
      Object.hash(id, name, sourceType, baseUrl, host, isManual);
}

class DeviceCapabilities {
  const DeviceCapabilities({
    this.colorModes = const [],
    this.resolutions = const [],
    this.paperSizes = const [],
    this.inputSources = const [],
    this.maxScanAreaMm,
    this.documentFormats = const [],
    this.rawColorModeTokens = const {},
    this.supportsScanArea = false,
  });

  const DeviceCapabilities.empty() : this();

  final List<ColorMode> colorModes;
  final List<int> resolutions;
  final List<PaperSize> paperSizes;
  final List<EsclInputSource> inputSources;
  final ScanAreaMm? maxScanAreaMm;
  final List<String> documentFormats;
  final Map<ColorMode, String> rawColorModeTokens;
  final bool supportsScanArea;

  bool get hasConfigurableSettings =>
      colorModes.isNotEmpty ||
      resolutions.isNotEmpty ||
      paperSizes.isNotEmpty ||
      inputSources.length > 1;
}

class ScanSettings {
  const ScanSettings({
    this.colorMode,
    this.resolution,
    this.paperSizeId,
    this.inputSource,
    this.documentFormat,
  });

  final ColorMode? colorMode;
  final int? resolution;
  final String? paperSizeId;
  final EsclInputSource? inputSource;
  final String? documentFormat;

  ScanSettings copyWith({
    ColorMode? colorMode,
    int? resolution,
    String? paperSizeId,
    EsclInputSource? inputSource,
    String? documentFormat,
  }) {
    return ScanSettings(
      colorMode: colorMode ?? this.colorMode,
      resolution: resolution ?? this.resolution,
      paperSizeId: paperSizeId ?? this.paperSizeId,
      inputSource: inputSource ?? this.inputSource,
      documentFormat: documentFormat ?? this.documentFormat,
    );
  }
}

int normalizeRotation(int degrees) {
  final mod = ((degrees % 360) + 360) % 360;
  if (mod == 90 || mod == 180 || mod == 270) return mod;
  return 0;
}

class ManifestPage {
  const ManifestPage({
    required this.id,
    required this.filename,
    required this.rotation,
    required this.insertedAt,
  });

  final String id;
  final String filename;
  final int rotation;
  final String insertedAt;

  Map<String, dynamic> toJson() => {
        'id': id,
        'filename': filename,
        'rotation': rotation,
        'insertedAt': insertedAt,
      };

  factory ManifestPage.fromJson(Map<String, dynamic> json) {
    return ManifestPage(
      id: json['id'] as String,
      filename: json['filename'] as String,
      rotation: normalizeRotation((json['rotation'] as num?)?.toInt() ?? 0),
      insertedAt: json['insertedAt'] as String,
    );
  }
}

class PageRecord {
  const PageRecord({
    required this.id,
    required this.filename,
    required this.path,
    required this.rotation,
    required this.insertedAt,
  });

  final String id;
  final String filename;
  final String path;
  final int rotation;
  final String insertedAt;

  PageRecord copyWith({
    String? id,
    String? filename,
    String? path,
    int? rotation,
    String? insertedAt,
  }) {
    return PageRecord(
      id: id ?? this.id,
      filename: filename ?? this.filename,
      path: path ?? this.path,
      rotation: rotation ?? this.rotation,
      insertedAt: insertedAt ?? this.insertedAt,
    );
  }

  ManifestPage toManifestPage() => ManifestPage(
        id: id,
        filename: filename,
        rotation: rotation,
        insertedAt: insertedAt,
      );
}

class SessionManifest {
  const SessionManifest({
    required this.id,
    required this.createdAt,
    required this.pages,
  });

  final String id;
  final String createdAt;
  final List<ManifestPage> pages;

  Map<String, dynamic> toJson() => {
        'id': id,
        'createdAt': createdAt,
        'pages': pages.map((page) => page.toJson()).toList(),
      };

  factory SessionManifest.fromJson(Map<String, dynamic> json) {
    final rawPages = json['pages'] as List<dynamic>? ?? const [];
    return SessionManifest(
      id: json['id'] as String,
      createdAt: json['createdAt'] as String,
      pages: rawPages
          .map((item) => ManifestPage.fromJson(item as Map<String, dynamic>))
          .toList(),
    );
  }
}

class SessionSnapshot {
  const SessionSnapshot({
    required this.manifest,
    required this.pages,
    required this.directory,
  });

  final SessionManifest manifest;
  final List<PageRecord> pages;
  final Directory directory;
}

class ExportOptions {
  const ExportOptions({
    required this.outputPath,
    this.pageSize = ExportPageSize.fit,
    this.jpegQuality = 0.85,
  });

  final String outputPath;
  final ExportPageSize pageSize;
  final double jpegQuality;
}
