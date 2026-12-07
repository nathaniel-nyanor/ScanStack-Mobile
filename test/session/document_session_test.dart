import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:scanstack_mobile/core/models.dart';
import 'package:scanstack_mobile/session/document_session.dart';

void main() {
  late Directory tempRoot;
  late Directory sourceDir;

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('scanstack_session_test_');
    sourceDir = await Directory.systemTemp.createTemp('scanstack_src_test_');
  });

  tearDown(() async {
    if (await tempRoot.exists()) await tempRoot.delete(recursive: true);
    if (await sourceDir.exists()) await sourceDir.delete(recursive: true);
  });

  Future<File> createDummyImage(String name) async {
    final file = File(p.join(sourceDir.path, name));
    await file.writeAsBytes(utf8.encode('image-$name'));
    return file;
  }

  test('create, append, rotate, replace, reorder, delete, and persist', () async {
    final session = DocumentSession(tempRoot);
    final created = await session.create();
    expect(created.pages, isEmpty);
    expect(await File(p.join(created.directory.path, 'manifest.json')).exists(), isTrue);

    final pngFile = await createDummyImage('scan1.png');
    final jpgFile = await createDummyImage('scan2.jpeg');

    final p1 = await session.appendPage(pngFile.path);
    final p2 = await session.appendPage(jpgFile.path);
    expect(p1.filename.endsWith('.png'), isTrue);
    expect(p2.filename.endsWith('.jpg'), isTrue);
    expect(session.snapshot!.pages.length, 2);

    // Rotation wraparound: 0 -> 270 -> 0 -> 90 -> 180
    final r1 = await session.rotatePage(p1.id, -90);
    expect(r1.rotation, 270);
    final r2 = await session.rotatePage(p1.id, 90);
    expect(r2.rotation, 0);
    await session.rotatePage(p1.id, 90);
    final r3 = await session.rotatePage(p1.id, 90);
    expect(r3.rotation, 180);

    // Replace preserves rotation and removes old file
    final oldPath = r3.path;
    final replacementFile = await createDummyImage('replace1.jpg');
    final replaced = await session.replacePage(p1.id, replacementFile.path);
    expect(replaced.id, isNot(p1.id));
    expect(replaced.rotation, 180);
    expect(replaced.filename.endsWith('.jpg'), isTrue);
    expect(await File(oldPath).exists(), isFalse);
    expect(await File(replaced.path).exists(), isTrue);

    // Reorder
    await session.reorderPages([p2.id, replaced.id]);
    expect(session.snapshot!.pages.map((p) => p.id).toList(), [p2.id, replaced.id]);

    // Invalid reorder throws
    await expectLater(
      session.reorderPages([p2.id]),
      throwsA(
        isA<ScanStackException>().having((e) => e.code, 'code', ScannerErrorCode.notFound),
      ),
    );
    await expectLater(
      session.reorderPages([p2.id, p2.id]),
      throwsA(
        isA<ScanStackException>().having((e) => e.code, 'code', ScannerErrorCode.notFound),
      ),
    );

    // Delete removes file and updates manifest
    final deletedPath = p2.path;
    await session.deletePage(p2.id);
    expect(session.snapshot!.pages.map((p) => p.id).toList(), [replaced.id]);
    expect(await File(deletedPath).exists(), isFalse);
  });

  test('findUnfinished returns newest non-empty session and skips corrupt/empty', () async {
    // Older non-empty session
    final oldDir = Directory(p.join(tempRoot.path, 'old-session'));
    await oldDir.create(recursive: true);
    await File(p.join(oldDir.path, 'p1.png')).writeAsBytes([1, 2, 3]);
    await File(p.join(oldDir.path, 'manifest.json')).writeAsString(
      jsonEncode({
        'id': 'old-session',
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

    // Newer empty session (should be skipped)
    final emptyDir = Directory(p.join(tempRoot.path, 'empty-session'));
    await emptyDir.create(recursive: true);
    await File(p.join(emptyDir.path, 'manifest.json')).writeAsString(
      jsonEncode({
        'id': 'empty-session',
        'createdAt': '2026-03-01T10:00:00.000Z',
        'pages': [],
      }),
    );

    // Corrupt session (missing image file / invalid JSON)
    final corruptDir = Directory(p.join(tempRoot.path, 'corrupt-session'));
    await corruptDir.create(recursive: true);
    await File(p.join(corruptDir.path, 'manifest.json')).writeAsString('{broken');

    // Newest valid non-empty session
    final newDir = Directory(p.join(tempRoot.path, 'new-session'));
    await newDir.create(recursive: true);
    await File(p.join(newDir.path, 'p2.png')).writeAsBytes([4, 5, 6]);
    await File(p.join(newDir.path, 'manifest.json')).writeAsString(
      jsonEncode({
        'id': 'new-session',
        'createdAt': '2026-02-01T10:00:00.000Z',
        'pages': [
          {
            'id': 'p2',
            'filename': 'p2.png',
            'rotation': 90,
            'insertedAt': '2026-02-01T10:00:00.000Z',
          }
        ],
      }),
    );

    final session = DocumentSession(tempRoot);
    final found = await session.findUnfinished();
    expect(found, isNotNull);
    expect(found!.manifest.id, 'new-session');
    expect(found.pages.length, 1);
    expect(found.pages.first.rotation, 90);

    final resumed = await session.resume('new-session');
    expect(resumed.manifest.id, 'new-session');
    expect(session.snapshot!.pages.length, 1);

    await session.discard('new-session');
    expect(await newDir.exists(), isFalse);
    expect(session.snapshot, isNull);
  });

  test('assertNotEmpty throws emptyDocument when session is empty or uninitialized', () async {
    final session = DocumentSession(tempRoot);
    expect(
      () => session.assertNotEmpty(),
      throwsA(
        isA<ScanStackException>().having((e) => e.code, 'code', ScannerErrorCode.emptyDocument),
      ),
    );
    await session.create();
    expect(
      () => session.assertNotEmpty(),
      throwsA(
        isA<ScanStackException>().having((e) => e.code, 'code', ScannerErrorCode.emptyDocument),
      ),
    );
  });
}
