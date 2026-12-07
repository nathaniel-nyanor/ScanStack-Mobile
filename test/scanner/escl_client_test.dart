import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:scanstack_mobile/core/models.dart';
import 'package:scanstack_mobile/scanner/escl/escl_client.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('scanstack_escl_client_');
  });

  tearDown(() async {
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  const sampleCapabilitiesXml = '''
<scan:ScannerCapabilities xmlns:scan="http://schemas.hp.com/imaging/escl/2011/05/03" xmlns:pwg="http://www.pwg.org/schemas/2010/12/pwg">
  <pwg:MakeAndModel>Test AirScan 3000</pwg:MakeAndModel>
  <scan:Platen>
    <scan:PlatenInputCaps>
      <scan:MaxWidth>2550</scan:MaxWidth>
      <scan:MaxHeight>3508</scan:MaxHeight>
      <scan:SettingProfiles>
        <scan:SettingProfile>
          <scan:ColorModes><scan:ColorMode>RGB24</scan:ColorMode></scan:ColorModes>
          <scan:DocumentFormats><pwg:DocumentFormat>image/jpeg</pwg:DocumentFormat></scan:DocumentFormats>
          <scan:SupportedResolutions>
            <scan:DiscreteResolutions>
              <scan:DiscreteResolution>
                <scan:XResolution>300</scan:XResolution>
                <scan:YResolution>300</scan:YResolution>
              </scan:DiscreteResolution>
            </scan:DiscreteResolutions>
          </scan:SupportedResolutions>
        </scan:SettingProfile>
      </scan:SettingProfiles>
    </scan:PlatenInputCaps>
  </scan:Platen>
  <scan:Adf>
    <scan:AdfSimplexInputCaps>
      <scan:MaxWidth>2550</scan:MaxWidth>
      <scan:MaxHeight>4200</scan:MaxHeight>
    </scan:AdfSimplexInputCaps>
  </scan:Adf>
</scan:ScannerCapabilities>
''';

  const defaultCaps = DeviceCapabilities(
    colorModes: [ColorMode.color],
    resolutions: [300],
    paperSizes: standardPaperSizesMm,
    inputSources: [EsclInputSource.platen, EsclInputSource.feeder],
    maxScanAreaMm: ScanAreaMm(width: 215.9, height: 297.0),
    documentFormats: ['image/jpeg'],
    rawColorModeTokens: {ColorMode.color: 'RGB24'},
    supportsScanArea: true,
  );

  test('fetchCapabilities parses XML and maps 503 to busy', () async {
    final mock = MockClient((request) async {
      if (request.url.path.endsWith('/ScannerCapabilities')) {
        return http.Response(sampleCapabilitiesXml, 200);
      }
      return http.Response('Not found', 404);
    });

    final client = EsclClient(httpClient: mock);
    final parsed = await client.fetchCapabilities('http://192.168.1.50/eSCL');
    expect(parsed.makeAndModel, 'Test AirScan 3000');
    expect(parsed.capabilities.inputSources, [EsclInputSource.platen, EsclInputSource.feeder]);

    final busyClient = EsclClient(
      httpClient: MockClient((_) async => http.Response('Busy', 503)),
    );
    await expectLater(
      busyClient.fetchCapabilities('http://192.168.1.50/eSCL'),
      throwsA(
        isA<ScanStackException>().having((e) => e.code, 'code', ScannerErrorCode.busy),
      ),
    );
  });

  test('scanPages Platen retries 503 warmup and resolves relative Location', () async {
    var nextCalls = 0;
    final fakeJpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3]);

    final client = EsclClient(
      httpClient: MockClient((request) async {
        if (request.method == 'POST' && request.url.path == '/eSCL/ScanJobs') {
          expect(request.body, contains('ScanSettings'));
          return http.Response(
            '',
            201,
            headers: {'location': '/eSCL/ScanJobs/42'},
          );
        }
        if (request.method == 'GET' &&
            request.url.path == '/eSCL/ScanJobs/42/NextDocument') {
          nextCalls++;
          if (nextCalls == 1) {
            return http.Response('Warming up', 503);
          }
          return http.Response.bytes(
            fakeJpeg,
            200,
            headers: {'content-type': 'image/jpeg'},
          );
        }
        return http.Response('Unexpected ${request.method} ${request.url}', 500);
      }),
    );

    final pages = await client.scanPages(
      'http://192.168.1.50/eSCL',
      const ScanSettings(inputSource: EsclInputSource.platen),
      defaultCaps,
      tempDir,
      retryDelay: Duration.zero,
    );

    expect(nextCalls, 2);
    expect(pages.length, 1);
    expect(pages.first.endsWith('.jpg'), isTrue);
    expect(await File(pages.first).readAsBytes(), fakeJpeg);
  });

  test('scanPages Feeder pulls multiple pages until 404 and detects PNG magic bytes', () async {
    var nextCalls = 0;
    final fakePng = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A]);

    final client = EsclClient(
      httpClient: MockClient((request) async {
        if (request.method == 'POST' && request.url.path == '/eSCL/ScanJobs') {
          return http.Response(
            '',
            201,
            headers: {'location': 'http://192.168.1.50/eSCL/ScanJobs/99'},
          );
        }
        if (request.method == 'GET' &&
            request.url.path == '/eSCL/ScanJobs/99/NextDocument') {
          nextCalls++;
          if (nextCalls <= 2) {
            return http.Response.bytes(fakePng, 200);
          }
          return http.Response('No more pages', 404);
        }
        return http.Response('Unexpected', 500);
      }),
    );

    final pages = await client.scanPages(
      'http://192.168.1.50/eSCL',
      const ScanSettings(inputSource: EsclInputSource.feeder),
      defaultCaps,
      tempDir,
      retryDelay: Duration.zero,
    );

    expect(pages.length, 2);
    expect(pages.every((path) => path.endsWith('.png')), isTrue);
  });

  test('scanPages maps 503/409 job creation errors and cleans up with DELETE on mid-job failure', () async {
    final busyClient = EsclClient(
      httpClient: MockClient((_) async => http.Response('Busy', 503)),
    );
    await expectLater(
      busyClient.scanPages(
        'http://192.168.1.50/eSCL',
        const ScanSettings(),
        defaultCaps,
        tempDir,
      ),
      throwsA(
        isA<ScanStackException>().having((e) => e.code, 'code', ScannerErrorCode.busy),
      ),
    );

    final unsupportedClient = EsclClient(
      httpClient: MockClient((_) async => http.Response('Conflict', 409)),
    );
    await expectLater(
      unsupportedClient.scanPages(
        'http://192.168.1.50/eSCL',
        const ScanSettings(),
        defaultCaps,
        tempDir,
      ),
      throwsA(
        isA<ScanStackException>()
            .having((e) => e.code, 'code', ScannerErrorCode.unsupportedSetting),
      ),
    );

    var deleteCalled = false;
    final emptyFeederClient = EsclClient(
      httpClient: MockClient((request) async {
        if (request.method == 'POST') {
          return http.Response('', 201, headers: {'location': '/eSCL/ScanJobs/7'});
        }
        if (request.method == 'GET') {
          return http.Response('No paper', 404);
        }
        if (request.method == 'DELETE' && request.url.path == '/eSCL/ScanJobs/7') {
          deleteCalled = true;
          return http.Response('', 200);
        }
        return http.Response('', 500);
      }),
    );

    await expectLater(
      emptyFeederClient.scanPages(
        'http://192.168.1.50/eSCL',
        const ScanSettings(inputSource: EsclInputSource.feeder),
        defaultCaps,
        tempDir,
        retryDelay: Duration.zero,
      ),
      throwsA(
        isA<ScanStackException>().having((e) => e.code, 'code', ScannerErrorCode.scanFailed),
      ),
    );
    expect(deleteCalled, isTrue);
  });
}
