import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:xml/xml.dart';

import '../../core/models.dart';

const double _mmPerInch = 25.4;
const List<int> _standardResolutions = [75, 100, 150, 200, 300, 400, 600, 1200];

class EsclParsedCapabilities {
  const EsclParsedCapabilities({
    required this.makeAndModel,
    required this.capabilities,
    this.platenMaxWidth300,
    this.platenMaxHeight300,
    this.adfMaxWidth300,
    this.adfMaxHeight300,
  });

  final String makeAndModel;
  final DeviceCapabilities capabilities;
  final int? platenMaxWidth300;
  final int? platenMaxHeight300;
  final int? adfMaxWidth300;
  final int? adfMaxHeight300;
}

double threeHundredthsToMm(num units) => (units / 300.0) * _mmPerInch;

int mmToThreeHundredths(double mm) => (mm / _mmPerInch * 300.0).round();

ColorMode? mapEsclColorMode(String raw) {
  final token = raw.trim().toLowerCase();
  if (token == 'rgb24' || token == 'rgb48') return ColorMode.color;
  if (token == 'grayscale8' || token == 'grayscale16') {
    return ColorMode.grayscale;
  }
  if (token == 'blackandwhite1') return ColorMode.blackAndWhite;
  return null;
}

EsclParsedCapabilities parseEsclCapabilities(String xmlBody) {
  final XmlDocument doc;
  try {
    doc = XmlDocument.parse(xmlBody);
  } catch (error) {
    throw ScanStackException(
      ScannerErrorCode.scanFailed,
      'Invalid eSCL ScannerCapabilities XML.',
      details: error,
    );
  }

  final root = doc.rootElement;
  final makeAndModel = _firstTextByLocal(root, 'MakeAndModel')?.trim();
  final displayName =
      (makeAndModel != null && makeAndModel.isNotEmpty) ? makeAndModel : 'Wi-Fi Scanner';

  final platenEl = _firstDescendantByLocal(root, 'Platen');
  final adfEl = _firstDescendantByLocal(root, 'Adf');

  final inputSources = <EsclInputSource>[];
  if (platenEl != null) inputSources.add(EsclInputSource.platen);
  if (adfEl != null) inputSources.add(EsclInputSource.feeder);
  if (inputSources.isEmpty) {
    inputSources.add(EsclInputSource.platen);
  }

  final platenCapsEl = platenEl != null
      ? (_firstDescendantByLocal(platenEl, 'PlatenInputCaps') ?? platenEl)
      : null;
  final adfCapsEl = adfEl != null
      ? (_firstDescendantByLocal(adfEl, 'AdfSimplexInputCaps') ??
          _firstDescendantByLocal(adfEl, 'AdfDuplexInputCaps') ??
          adfEl)
      : null;

  final platenMaxW = _intText(platenCapsEl, 'MaxWidth');
  final platenMaxH = _intText(platenCapsEl, 'MaxHeight');
  final adfMaxW = _intText(adfCapsEl, 'MaxWidth');
  final adfMaxH = _intText(adfCapsEl, 'MaxHeight');

  final maxW300 = platenMaxW ?? adfMaxW ?? _intText(root, 'MaxWidth');
  final maxH300 = platenMaxH ?? adfMaxH ?? _intText(root, 'MaxHeight');

  final ScanAreaMm? maxAreaMm = (maxW300 != null &&
          maxH300 != null &&
          maxW300 > 0 &&
          maxH300 > 0)
      ? ScanAreaMm(
          width: threeHundredthsToMm(maxW300),
          height: threeHundredthsToMm(maxH300),
        )
      : null;

  final settingRoots = <XmlElement>[
    ?platenCapsEl,
    ?adfCapsEl,
    if (platenCapsEl == null && adfCapsEl == null) root,
  ];

  final colorModes = <ColorMode>[];
  final rawColorTokens = <ColorMode, String>{};
  final resolutionSet = <int>{};
  final docFormats = <String>[];

  for (final section in settingRoots) {
    for (final el in _descendantsByLocal(section, 'ColorMode')) {
      final token = el.innerText.trim();
      if (token.isEmpty) continue;
      final mapped = mapEsclColorMode(token);
      if (mapped != null) {
        if (!colorModes.contains(mapped)) {
          colorModes.add(mapped);
        }
        rawColorTokens.putIfAbsent(mapped, () => token);
      }
    }

    for (final resEl in _descendantsByLocal(section, 'DiscreteResolution')) {
      final xRes = _intText(resEl, 'XResolution');
      if (xRes != null && xRes > 0) {
        resolutionSet.add(xRes);
      }
    }

    for (final rangeEl in _descendantsByLocal(section, 'XResolutionRange')) {
      _collectRangeResolutions(rangeEl, resolutionSet);
    }
    for (final rangeEl in _descendantsByLocal(section, 'ResolutionRange')) {
      _collectRangeResolutions(rangeEl, resolutionSet);
    }

    for (final formatEl in _descendantsByLocal(section, 'DocumentFormat')) {
      final format = formatEl.innerText.trim();
      if (format.isNotEmpty && !docFormats.contains(format)) {
        docFormats.add(format);
      }
    }
  }

  final resolutions = resolutionSet.toList()..sort();

  final paperSizes = <PaperSize>[];
  if (maxAreaMm != null) {
    for (final size in standardPaperSizesMm) {
      if (size.widthMm <= maxAreaMm.width + 0.5 &&
          size.heightMm <= maxAreaMm.height + 0.5) {
        paperSizes.add(size);
      }
    }
  }

  return EsclParsedCapabilities(
    makeAndModel: displayName,
    platenMaxWidth300: platenMaxW,
    platenMaxHeight300: platenMaxH,
    adfMaxWidth300: adfMaxW,
    adfMaxHeight300: adfMaxH,
    capabilities: DeviceCapabilities(
      colorModes: List.unmodifiable(colorModes),
      resolutions: List.unmodifiable(resolutions),
      paperSizes: List.unmodifiable(paperSizes),
      inputSources: List.unmodifiable(inputSources),
      maxScanAreaMm: maxAreaMm,
      documentFormats: List.unmodifiable(docFormats),
      rawColorModeTokens: Map.unmodifiable(rawColorTokens),
      supportsScanArea: maxAreaMm != null,
    ),
  );
}

void _collectRangeResolutions(XmlElement rangeEl, Set<int> out) {
  final min = _intText(rangeEl, 'Min');
  final max = _intText(rangeEl, 'Max');
  final step = _intText(rangeEl, 'Step');
  final normal = _intText(rangeEl, 'Normal');
  if (min == null || max == null || max < min || min <= 0) return;

  out.add(min);
  out.add(max);
  if (normal != null && normal >= min && normal <= max) {
    out.add(normal);
  }
  if (step != null && step > 0 && ((max - min) / step) <= 24) {
    for (var value = min; value <= max; value += step) {
      out.add(value);
    }
  } else {
    for (final value in _standardResolutions) {
      if (value >= min && value <= max) {
        out.add(value);
      }
    }
  }
}

String? parseEsclScannerStatus(String xmlBody) {
  try {
    final doc = XmlDocument.parse(xmlBody);
    final state = _firstTextByLocal(doc.rootElement, 'State')?.trim();
    return (state == null || state.isEmpty) ? null : state;
  } catch (_) {
    return null;
  }
}

String buildEsclScanSettingsXml(
  ScanSettings settings,
  DeviceCapabilities capabilities,
) {
  final inputSource = (settings.inputSource == EsclInputSource.feeder &&
          capabilities.inputSources.contains(EsclInputSource.feeder))
      ? 'Feeder'
      : 'Platen';

  final ColorMode? effectiveColorMode = settings.colorMode ??
      (capabilities.colorModes.isNotEmpty ? capabilities.colorModes.first : null);
  final String? colorToken = effectiveColorMode != null
      ? (capabilities.rawColorModeTokens[effectiveColorMode] ??
          _defaultEsclColorToken(effectiveColorMode))
      : null;

  int? resolvedResolution;
  if (capabilities.resolutions.isNotEmpty) {
    final wanted = settings.resolution ?? 300;
    resolvedResolution = capabilities.resolutions.reduce(
      (best, current) =>
          (current - wanted).abs() < (best - wanted).abs() ? current : best,
    );
  } else if (settings.resolution != null) {
    resolvedResolution = settings.resolution;
  }

  final documentFormat = _selectDocumentFormat(settings, capabilities);
  final region = _resolveScanRegion300(settings, capabilities);

  final builder = XmlBuilder();
  builder.processing('xml', 'version="1.0" encoding="UTF-8"');
  builder.element(
    'scan:ScanSettings',
    attributes: {
      'xmlns:scan': 'http://schemas.hp.com/imaging/escl/2011/05/03',
      'xmlns:pwg': 'http://www.pwg.org/schemas/2010/12/sm',
    },
    nest: () {
      builder.element('pwg:Version', nest: '2.0');
      builder.element(
        'pwg:ScanRegions',
        nest: () {
          builder.element(
            'pwg:ScanRegion',
            nest: () {
              builder.element(
                'pwg:ContentRegionUnits',
                nest: 'escl:ThreeHundredthsOfInches',
              );
              builder.element('pwg:XOffset', nest: '0');
              builder.element('pwg:YOffset', nest: '0');
              builder.element('pwg:Width', nest: region.$1.toString());
              builder.element('pwg:Height', nest: region.$2.toString());
            },
          );
        },
      );
      builder.element('pwg:InputSource', nest: inputSource);
      if (colorToken != null) {
        builder.element('scan:ColorMode', nest: colorToken);
      }
      builder.element('pwg:DocumentFormat', nest: documentFormat);
      if (resolvedResolution != null) {
        builder.element('scan:XResolution', nest: resolvedResolution.toString());
        builder.element('scan:YResolution', nest: resolvedResolution.toString());
      }
    },
  );
  return builder.buildDocument().toXmlString(pretty: true);
}

(int, int) _resolveScanRegion300(
  ScanSettings settings,
  DeviceCapabilities capabilities,
) {
  final maxArea = capabilities.maxScanAreaMm;
  final maxW = maxArea != null ? mmToThreeHundredths(maxArea.width) : null;
  final maxH = maxArea != null ? mmToThreeHundredths(maxArea.height) : null;

  PaperSize? selectedPaper;
  if (settings.paperSizeId != null) {
    for (final size in capabilities.paperSizes) {
      if (size.id == settings.paperSizeId) {
        selectedPaper = size;
        break;
      }
    }
    selectedPaper ??= standardPaperSizesMm
        .where((size) => size.id == settings.paperSizeId)
        .firstOrNull;
  }

  if (selectedPaper != null) {
    final targetW = mmToThreeHundredths(selectedPaper.widthMm);
    final targetH = mmToThreeHundredths(selectedPaper.heightMm);
    return (
      maxW != null ? math.min(targetW, maxW) : targetW,
      maxH != null ? math.min(targetH, maxH) : targetH,
    );
  }

  if (maxW != null && maxH != null && maxW > 0 && maxH > 0) {
    return (maxW, maxH);
  }

  // Fallback to A4 at 300 units/inch.
  return (mmToThreeHundredths(210), mmToThreeHundredths(297));
}

String _selectDocumentFormat(
  ScanSettings settings,
  DeviceCapabilities capabilities,
) {
  final requested = settings.documentFormat?.trim();
  if (requested != null && requested.isNotEmpty) {
    return requested;
  }
  final formats = capabilities.documentFormats.map((f) => f.toLowerCase()).toList();
  if (formats.contains('image/jpeg')) return 'image/jpeg';
  if (formats.contains('image/png')) return 'image/png';
  if (formats.isEmpty) return 'image/jpeg';
  return capabilities.documentFormats.first;
}

String _defaultEsclColorToken(ColorMode mode) {
  switch (mode) {
    case ColorMode.color:
      return 'RGB24';
    case ColorMode.grayscale:
      return 'Grayscale8';
    case ColorMode.blackAndWhite:
      return 'BlackAndWhite1';
  }
}

String normalizeEsclBaseUrl(String rawInput) {
  final trimmed = rawInput.trim();
  if (trimmed.isEmpty) {
    throw const ScanStackException(
      ScannerErrorCode.invalidUrl,
      'Enter a scanner IP address or URL.',
    );
  }
  final withScheme =
      trimmed.contains('://') ? trimmed : 'http://$trimmed';
  final Uri uri;
  try {
    uri = Uri.parse(withScheme);
  } catch (error) {
    throw ScanStackException(
      ScannerErrorCode.invalidUrl,
      'Invalid scanner URL: $rawInput',
      details: error,
    );
  }

  if ((uri.scheme != 'http' && uri.scheme != 'https') || uri.host.isEmpty) {
    throw ScanStackException(
      ScannerErrorCode.invalidUrl,
      'Invalid scanner URL: $rawInput',
    );
  }

  var path = uri.path.trim();
  while (path.endsWith('/') && path.length > 1) {
    path = path.substring(0, path.length - 1);
  }
  final lower = path.toLowerCase();
  if (lower.endsWith('/scannercapabilities')) {
    path = path.substring(0, path.length - '/scannercapabilities'.length);
  } else if (lower.endsWith('/scanjobs')) {
    path = path.substring(0, path.length - '/scanjobs'.length);
  }
  while (path.endsWith('/') && path.length > 1) {
    path = path.substring(0, path.length - 1);
  }
  if (path.isEmpty || path == '/') {
    path = '/eSCL';
  }

  final cleaned = Uri(
    scheme: uri.scheme,
    host: uri.host,
    port: uri.hasPort ? uri.port : null,
    path: path,
  );
  return cleaned.toString();
}

Map<String, String> parseMdnsTxtRecord(Map<String, Uint8List?>? txt) {
  if (txt == null || txt.isEmpty) return const {};
  final out = <String, String>{};
  for (final entry in txt.entries) {
    final bytes = entry.value;
    if (bytes == null) continue;
    out[entry.key] = utf8.decode(bytes, allowMalformed: true).trim();
  }
  return out;
}

Iterable<XmlElement> _descendantsByLocal(XmlNode root, String localName) sync* {
  for (final node in root.descendants) {
    if (node is XmlElement && node.name.local == localName) {
      yield node;
    }
  }
}

XmlElement? _firstDescendantByLocal(XmlNode root, String localName) {
  for (final node in root.descendants) {
    if (node is XmlElement && node.name.local == localName) {
      return node;
    }
  }
  return null;
}

String? _firstTextByLocal(XmlNode root, String localName) {
  return _firstDescendantByLocal(root, localName)?.innerText;
}

int? _intText(XmlNode? root, String localName) {
  if (root == null) return null;
  final raw = _firstTextByLocal(root, localName)?.trim();
  if (raw == null || raw.isEmpty) return null;
  return int.tryParse(raw);
}
