import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:scanstack_mobile/core/models.dart';
import 'package:scanstack_mobile/core/theme.dart';
import 'package:scanstack_mobile/scanner/scanner_adapter.dart';
import 'package:scanstack_mobile/session/document_session.dart';
import 'package:scanstack_mobile/state/workspace_controller.dart';
import 'package:scanstack_mobile/storage/app_preferences.dart';
import 'package:scanstack_mobile/ui/workspace_screen.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeScannerAdapter implements ScannerAdapter {
  FakeScannerAdapter({
    List<ScannerDevice>? extraDevices,
  }) : _extraDevices = extraDevices ?? [];

  final List<ScannerDevice> _extraDevices;
  int _scanCounter = 0;
  int? lastMaxPages;
  String? lastDeviceId;
  ScanSettings? lastSettings;

  @override
  Future<List<ScannerDevice>> listDevices({bool refreshNetwork = false}) async {
    return [
      const ScannerDevice(
        id: kCameraDeviceId,
        name: 'Document Camera',
        sourceType: ScannerSourceType.camera,
      ),
      const ScannerDevice(
        id: kGalleryDeviceId,
        name: 'Photo Library',
        sourceType: ScannerSourceType.gallery,
      ),
      ..._extraDevices,
    ];
  }

  @override
  Future<DeviceCapabilities> getCapabilities(String deviceId) async {
    if (deviceId.startsWith('escl:')) {
      return const DeviceCapabilities(
        colorModes: [ColorMode.color, ColorMode.grayscale],
        resolutions: [150, 300],
        paperSizes: [
          PaperSize(id: 'a4', name: 'A4', widthMm: 210, heightMm: 297),
          PaperSize(id: 'letter', name: 'Letter', widthMm: 215.9, heightMm: 279.4),
        ],
        inputSources: [EsclInputSource.platen, EsclInputSource.feeder],
        supportsScanArea: true,
      );
    }
    return const DeviceCapabilities.empty();
  }

  @override
  Future<List<String>> scanPages(
    String deviceId,
    ScanSettings settings,
    Directory tempDir, {
    int maxPages = 50,
  }) async {
    lastDeviceId = deviceId;
    lastMaxPages = maxPages;
    lastSettings = settings;
    _scanCounter++;
    await tempDir.create(recursive: true);
    final image = img.Image(width: 40, height: 60);
    img.fill(image, color: img.ColorRgb8(240, 236, 228));
    final file = File(p.join(tempDir.path, 'scan_$_scanCounter.png'));
    await file.writeAsBytes(img.encodePng(image), flush: true);
    return [file.path];
  }

  @override
  Future<ScannerDevice> addManualEsclScanner(
    String rawUrlOrHost, {
    String? customName,
  }) async {
    final added = ScannerDevice(
      id: 'escl:http://$rawUrlOrHost/eSCL',
      name: customName ?? 'Manual Scanner',
      sourceType: ScannerSourceType.escl,
      baseUrl: 'http://$rawUrlOrHost/eSCL',
      host: rawUrlOrHost,
      isManual: true,
    );
    _extraDevices.add(added);
    return added;
  }

  @override
  Future<void> removeManualEsclScanner(String deviceId) async {
    _extraDevices.removeWhere((d) => d.id == deviceId);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory rootDir;
  late Directory sessionsDir;
  late Directory tempDir;
  late Directory exportsDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    rootDir = await Directory.systemTemp.createTemp('scanstack_widget_test_');
    sessionsDir = Directory(p.join(rootDir.path, 'sessions'));
    tempDir = Directory(p.join(rootDir.path, 'tmp'));
    exportsDir = Directory(p.join(rootDir.path, 'exports'));
  });

  tearDown(() async {
    if (await rootDir.exists()) await rootDir.delete(recursive: true);
  });

  Future<WorkspaceController> buildController({
    FakeScannerAdapter? scanner,
  }) async {
    final prefs = await AppPreferences.create();
    final controller = WorkspaceController(
      scanner: scanner ?? FakeScannerAdapter(),
      session: DocumentSession(sessionsDir),
      preferences: prefs,
      tempRootDir: tempDir,
      exportsDir: exportsDir,
    );
    await controller.init(discoverNetworkOnStartup: false);
    return controller;
  }

  Future<void> waitForIdle(
    WidgetTester tester,
    WorkspaceController controller,
  ) async {
    await tester.pump();
    final deadline = DateTime.now().add(const Duration(seconds: 10));
    while (controller.busy && DateTime.now().isBefore(deadline)) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('empty workspace, scan, rotate, rescan, delete, and empty PDF validation', (tester) async {
    final fakeScanner = FakeScannerAdapter();
    final controller = (await tester.runAsync(
      () => buildController(scanner: fakeScanner),
    ))!;
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildScanStackTheme(),
        home: WorkspaceScreen(controller: controller),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Scan a page to start a document'), findsOneWidget);

    // Save PDF on empty document shows snackbar
    await tester.tap(find.text('Save PDF'));
    await tester.pump();
    expect(find.text('Scan at least one page before saving a PDF.'), findsOneWidget);

    // Scan 2 pages
    await tester.tap(find.text('Scan'));
    await waitForIdle(tester, controller);
    expect(controller.pages.length, 1);
    expect(find.text('Page 1 of 1'), findsOneWidget);

    await tester.tap(find.text('Scan Next'));
    await waitForIdle(tester, controller);
    expect(controller.pages.length, 2);
    expect(find.text('Page 2 of 2'), findsOneWidget);

    // Rotate right
    await tester.tap(find.byTooltip('Rotate right'));
    await waitForIdle(tester, controller);
    expect(controller.selectedPage!.rotation, 90);

    // Rescan enforces maxPages: 1 and keeps rotation
    final idBeforeRescan = controller.selectedPage!.id;
    await tester.tap(find.byTooltip('Rescan page'));
    await waitForIdle(tester, controller);
    expect(fakeScanner.lastMaxPages, 1);
    expect(controller.selectedPage!.id, isNot(idBeforeRescan));
    expect(controller.selectedPage!.rotation, 90);

    // Delete page
    await tester.tap(find.byTooltip('Delete page'));
    await waitForIdle(tester, controller);
    expect(controller.pages.length, 1);
    expect(find.text('Page 1 of 1'), findsOneWidget);
  });

  testWidgets('unfinished session dialog offers Resume and Discard', (tester) async {
    final controller = (await tester.runAsync(() async {
      final oldDir = Directory(p.join(sessionsDir.path, 'leftover-1'));
      await oldDir.create(recursive: true);
      final image = img.Image(width: 20, height: 30);
      await File(p.join(oldDir.path, 'p1.png')).writeAsBytes(img.encodePng(image));
      await File(p.join(oldDir.path, 'manifest.json')).writeAsString(
        jsonEncode({
          'id': 'leftover-1',
          'createdAt': '2026-01-01T10:00:00.000Z',
          'pages': [
            {
              'id': 'p1',
              'filename': 'p1.png',
              'rotation': 0,
              'insertedAt': '2026-01-01T10:00:00.000Z',
            }
          ],
        }),
      );
      return buildController();
    }))!;
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildScanStackTheme(),
        home: WorkspaceScreen(controller: controller),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Resume unfinished document?'), findsOneWidget);
    expect(find.textContaining('1 page from a previous session'), findsOneWidget);

    await tester.tap(find.text('Resume'));
    await waitForIdle(tester, controller);
    expect(controller.pages.length, 1);
    expect(find.text('Page 1 of 1'), findsOneWidget);
  });

  testWidgets('unfinished session dialog Discard deletes leftover session', (tester) async {
    late Directory oldDir;
    final controller = (await tester.runAsync(() async {
      oldDir = Directory(p.join(sessionsDir.path, 'leftover-discard'));
      await oldDir.create(recursive: true);
      final image = img.Image(width: 20, height: 30);
      await File(p.join(oldDir.path, 'p1.png')).writeAsBytes(img.encodePng(image));
      await File(p.join(oldDir.path, 'manifest.json')).writeAsString(
        jsonEncode({
          'id': 'leftover-discard',
          'createdAt': '2026-01-01T10:00:00.000Z',
          'pages': [
            {
              'id': 'p1',
              'filename': 'p1.png',
              'rotation': 0,
              'insertedAt': '2026-01-01T10:00:00.000Z',
            }
          ],
        }),
      );
      return buildController();
    }))!;
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildScanStackTheme(),
        home: WorkspaceScreen(controller: controller),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Resume unfinished document?'), findsOneWidget);
    await tester.tap(find.text('Discard'));
    await waitForIdle(tester, controller);

    expect(controller.pages, isEmpty);
    final stillExists = await tester.runAsync(() => oldDir.exists());
    expect(stillExists, isFalse);
  });

  testWidgets('selecting Wi-Fi scanner exposes settings and ExportSheet builds + shares PDF', (tester) async {
    final fakeScanner = FakeScannerAdapter(
      extraDevices: const [
        ScannerDevice(
          id: 'escl:http://192.168.1.99/eSCL',
          name: 'HP LaserJet MFP',
          sourceType: ScannerSourceType.escl,
          baseUrl: 'http://192.168.1.99/eSCL',
          host: '192.168.1.99',
        ),
      ],
    );
    final controller = (await tester.runAsync(
      () => buildController(scanner: fakeScanner),
    ))!;
    addTearDown(controller.dispose);

    ShareParams? capturedShare;

    await tester.pumpWidget(
      MaterialApp(
        theme: buildScanStackTheme(),
        home: WorkspaceScreen(
          controller: controller,
          shareFiles: (params) async {
            capturedShare = params;
            return const ShareResult('shared', ShareResultStatus.success);
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Open scanner picker and select Wi-Fi scanner
    await tester.tap(find.text('Document Camera'));
    await tester.pumpAndSettle();
    expect(find.text('HP LaserJet MFP'), findsOneWidget);

    await tester.tap(find.text('HP LaserJet MFP'));
    await tester.pump();
    final capsDeadline = DateTime.now().add(const Duration(seconds: 5));
    while (controller.capabilities == null &&
        DateTime.now().isBefore(capsDeadline)) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();

    // Settings icon should now be visible
    expect(find.byTooltip('Scanner settings'), findsOneWidget);
    await tester.tap(find.byTooltip('Scanner settings'));
    await tester.pumpAndSettle();
    expect(find.text('Feeder'), findsOneWidget);
    await tester.tap(find.text('Feeder'));
    await tester.pumpAndSettle();
    expect(controller.inputSource, EsclInputSource.feeder);

    // Close settings bottom sheet
    Navigator.of(tester.element(find.text('Feeder'))).pop();
    await tester.pumpAndSettle();

    // Scan a page and export PDF
    await tester.tap(find.text('Scan from Scanner'));
    await waitForIdle(tester, controller);
    expect(controller.pages.length, 1);

    await tester.tap(find.text('Save PDF'));
    await tester.pumpAndSettle();
    expect(find.text('Export & Share PDF'), findsOneWidget);

    await tester.tap(find.text('A4'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Export & Share PDF'));
    await tester.pump();
    final exportDeadline = DateTime.now().add(const Duration(seconds: 15));
    while ((capturedShare == null || controller.busy) &&
        DateTime.now().isBefore(exportDeadline)) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();

    expect(capturedShare, isNotNull);
    expect(capturedShare!.files, isNotNull);
    expect(capturedShare!.files!.single.path.endsWith('.pdf'), isTrue);
    final pdfExists = await tester.runAsync(
      () => File(capturedShare!.files!.single.path).exists(),
    );
    expect(pdfExists, isTrue);
    // Checkbox defaults to true, so session cleared after share success
    expect(controller.pages, isEmpty);
  });

  test('controller reorderPages swaps page order cleanly', () async {
    final controller = await buildController();
    addTearDown(controller.dispose);

    await controller.scanNext();
    await controller.scanNext();
    await controller.scanNext();
    final ids = controller.pages.map((page) => page.id).toList();
    expect(ids.length, 3);

    // Move index 0 -> index 1 (matches onReorderItem adjusted newIndex)
    await controller.reorderPages(0, 1);
    expect(controller.pages.map((page) => page.id).toList(), [ids[1], ids[0], ids[2]]);

    // Move index 2 -> index 0
    await controller.reorderPages(2, 0);
    expect(controller.pages.map((page) => page.id).toList(), [ids[2], ids[1], ids[0]]);
  });
}
