import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'core/theme.dart';
import 'scanner/unified_scanner_service.dart';
import 'session/document_session.dart';
import 'state/workspace_controller.dart';
import 'storage/app_preferences.dart';
import 'ui/workspace_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final docsDir = await getApplicationDocumentsDirectory();
  final tempDir = await getTemporaryDirectory();

  final preferences = await AppPreferences.create();
  final session = DocumentSession(Directory(p.join(docsDir.path, 'sessions')));
  final scanner = UnifiedScannerService(preferences: preferences);

  final controller = WorkspaceController(
    scanner: scanner,
    session: session,
    preferences: preferences,
    tempRootDir: Directory(p.join(tempDir.path, 'scanstack')),
    exportsDir: Directory(p.join(docsDir.path, 'exports')),
  );
  await controller.init();

  runApp(ScanStackApp(controller: controller));
}

class ScanStackApp extends StatelessWidget {
  const ScanStackApp({
    super.key,
    required this.controller,
  });

  final WorkspaceController controller;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ScanStack',
      debugShowCheckedModeBanner: false,
      theme: buildScanStackTheme(),
      home: WorkspaceScreen(controller: controller),
    );
  }
}
