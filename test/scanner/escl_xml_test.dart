import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:scanstack_mobile/core/models.dart';
import 'package:scanstack_mobile/scanner/escl/escl_xml.dart';
import 'package:xml/xml.dart';

void main() {
  test('parseEsclCapabilities handles Platen + ADF, discrete resolutions, and custom prefixes', () {
    const xml = '''
<?xml version="1.0" encoding="UTF-8"?>
<escl:ScannerCapabilities xmlns:escl="http://schemas.hp.com/imaging/escl/2011/05/03" xmlns:pwg="http://www.pwg.org/schemas/2010/12/pwg">
  <pwg:Version>2.63</pwg:Version>
  <pwg:MakeAndModel>Brother MFC-L2750DW</pwg:MakeAndModel>
  <escl:Platen>
    <escl:PlatenInputCaps>
      <escl:MinWidth>300</escl:MinWidth>
      <escl:MaxWidth>2550</escl:MaxWidth>
      <escl:MinHeight>300</escl:MinHeight>
      <escl:MaxHeight>3508</escl:MaxHeight>
      <escl:SettingProfiles>
        <escl:SettingProfile>
          <escl:ColorModes>
            <escl:ColorMode>RGB24</escl:ColorMode>
            <escl:ColorMode>Grayscale8</escl:ColorMode>
            <escl:ColorMode>BlackAndWhite1</escl:ColorMode>
          </escl:ColorModes>
          <escl:DocumentFormats>
            <pwg:DocumentFormat>image/jpeg</pwg:DocumentFormat>
            <pwg:DocumentFormat>application/pdf</pwg:DocumentFormat>
          </escl:DocumentFormats>
          <escl:SupportedResolutions>
            <escl:DiscreteResolutions>
              <escl:DiscreteResolution>
                <escl:XResolution>150</escl:XResolution>
                <escl:YResolution>150</escl:YResolution>
              </escl:DiscreteResolution>
              <escl:DiscreteResolution>
                <escl:XResolution>300</escl:XResolution>
                <escl:YResolution>300</escl:YResolution>
              </escl:DiscreteResolution>
              <escl:DiscreteResolution>
                <escl:XResolution>600</escl:XResolution>
                <escl:YResolution>600</escl:YResolution>
              </escl:DiscreteResolution>
            </escl:DiscreteResolutions>
          </escl:SupportedResolutions>
        </escl:SettingProfile>
      </escl:SettingProfiles>
    </escl:PlatenInputCaps>
  </escl:Platen>
  <escl:Adf>
    <escl:AdfSimplexInputCaps>
      <escl:MaxWidth>2550</escl:MaxWidth>
      <escl:MaxHeight>4200</escl:MaxHeight>
    </escl:AdfSimplexInputCaps>
  </escl:Adf>
</escl:ScannerCapabilities>
''';

    final parsed = parseEsclCapabilities(xml);
    expect(parsed.makeAndModel, 'Brother MFC-L2750DW');
    expect(parsed.capabilities.inputSources, [EsclInputSource.platen, EsclInputSource.feeder]);
    expect(parsed.capabilities.colorModes, [
      ColorMode.color,
      ColorMode.grayscale,
      ColorMode.blackAndWhite,
    ]);
    expect(parsed.capabilities.resolutions, [150, 300, 600]);
    expect(parsed.capabilities.documentFormats, ['image/jpeg', 'application/pdf']);
    // MaxWidth 2550 = 215.9mm, MaxHeight 3508 = 297.01mm -> A4, Letter, A5 fit; Legal (355.6mm) does not.
    expect(
      parsed.capabilities.paperSizes.map((p) => p.id),
      containsAll(['a4', 'letter', 'a5']),
    );
    expect(parsed.capabilities.paperSizes.map((p) => p.id), isNot(contains('legal')));
  });

  test('parseEsclCapabilities handles unprefixed XML and ResolutionRange', () {
    const xml = '''
<ScannerCapabilities xmlns="http://schemas.hp.com/imaging/escl/2011/05/03">
  <MakeAndModel>Canon Pixma</MakeAndModel>
  <Platen>
    <PlatenInputCaps>
      <MaxWidth>2550</MaxWidth>
      <MaxHeight>3508</MaxHeight>
      <SettingProfiles>
        <SettingProfile>
          <ColorModes>
            <ColorMode>RGB48</ColorMode>
          </ColorModes>
          <SupportedResolutions>
            <ResolutionRange>
              <XResolutionRange>
                <Min>75</Min>
                <Max>1200</Max>
                <Step>0</Step>
              </XResolutionRange>
            </ResolutionRange>
          </SupportedResolutions>
          <DocumentFormats>
            <DocumentFormat>image/png</DocumentFormat>
          </DocumentFormats>
        </SettingProfile>
      </SettingProfiles>
    </PlatenInputCaps>
  </Platen>
</ScannerCapabilities>
''';

    final parsed = parseEsclCapabilities(xml);
    expect(parsed.makeAndModel, 'Canon Pixma');
    expect(parsed.capabilities.colorModes, [ColorMode.color]);
    expect(parsed.capabilities.rawColorModeTokens[ColorMode.color], 'RGB48');
    expect(parsed.capabilities.resolutions, [75, 100, 150, 200, 300, 400, 600, 1200]);
    expect(parsed.capabilities.inputSources, [EsclInputSource.platen]);
  });

  test('buildEsclScanSettingsXml builds valid eSCL XML with nearest resolution and clamped paper', () {
    const caps = DeviceCapabilities(
      colorModes: [ColorMode.color, ColorMode.grayscale],
      resolutions: [150, 300, 600],
      paperSizes: standardPaperSizesMm,
      inputSources: [EsclInputSource.platen, EsclInputSource.feeder],
      maxScanAreaMm: ScanAreaMm(width: 215.9, height: 297.0),
      documentFormats: ['image/png'],
      rawColorModeTokens: {
        ColorMode.color: 'RGB48',
        ColorMode.grayscale: 'Grayscale8',
      },
      supportsScanArea: true,
    );

    final xmlString = buildEsclScanSettingsXml(
      const ScanSettings(
        colorMode: ColorMode.grayscale,
        resolution: 280,
        paperSizeId: 'legal', // height 355.6mm should clamp to 297mm (3508 units)
        inputSource: EsclInputSource.feeder,
      ),
      caps,
    );

    final doc = XmlDocument.parse(xmlString);
    final root = doc.rootElement;
    expect(root.name.local, 'ScanSettings');
    expect(
      root.getAttribute('xmlns:pwg'),
      'http://www.pwg.org/schemas/2010/12/sm',
    );
    XmlElement elementByLocal(String local) => root.descendants
        .whereType<XmlElement>()
        .firstWhere((e) => e.name.local == local);
    String textOf(String local) => elementByLocal(local).innerText;

    expect(elementByLocal('InputSource').name.qualified, 'pwg:InputSource');
    expect(elementByLocal('DocumentFormat').name.qualified, 'pwg:DocumentFormat');
    expect(textOf('InputSource'), 'Feeder');
    expect(textOf('ColorMode'), 'Grayscale8');
    expect(textOf('XResolution'), '300');
    expect(textOf('YResolution'), '300');
    expect(textOf('DocumentFormat'), 'image/png');
    expect(int.parse(textOf('Height')), closeTo(3508, 2));
  });

  test('parseEsclScannerStatus extracts scanner state', () {
    const xml = '''
<scan:ScannerStatus xmlns:scan="http://schemas.hp.com/imaging/escl/2011/05/03" xmlns:pwg="http://www.pwg.org/schemas/2010/12/pwg">
  <pwg:Version>2.0</pwg:Version>
  <pwg:State>Idle</pwg:State>
</scan:ScannerStatus>
''';
    expect(parseEsclScannerStatus(xml), 'Idle');
    expect(parseEsclScannerStatus('not-xml'), isNull);
  });

  test('normalizeEsclBaseUrl normalizes bare IP, ports, and endpoint suffixes', () {
    expect(normalizeEsclBaseUrl('192.168.1.45'), 'http://192.168.1.45/eSCL');
    expect(
      normalizeEsclBaseUrl('http://192.168.1.45:8080/'),
      'http://192.168.1.45:8080/eSCL',
    );
    expect(
      normalizeEsclBaseUrl('https://scanner.local:443/eSCL/ScannerCapabilities/'),
      'https://scanner.local/eSCL',
    );
    expect(
      normalizeEsclBaseUrl('http://10.0.0.5/custom/ScanJobs'),
      'http://10.0.0.5/custom',
    );
    expect(
      () => normalizeEsclBaseUrl('   '),
      throwsA(
        isA<ScanStackException>().having((e) => e.code, 'code', ScannerErrorCode.invalidUrl),
      ),
    );
    expect(
      () => normalizeEsclBaseUrl('ftp://192.168.1.2'),
      throwsA(
        isA<ScanStackException>().having((e) => e.code, 'code', ScannerErrorCode.invalidUrl),
      ),
    );
  });

  test('parseMdnsTxtRecord decodes UTF-8 entries', () {
    final txt = parseMdnsTxtRecord({
      'rs': Uint8List.fromList(utf8.encode('eSCL')),
      'ty': Uint8List.fromList(utf8.encode('HP Envy 6000')),
      'empty': null,
    });
    expect(txt, {'rs': 'eSCL', 'ty': 'HP Envy 6000'});
  });
}
