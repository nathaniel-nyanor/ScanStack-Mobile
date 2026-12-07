import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../core/models.dart';

class DocumentSession {
  DocumentSession(this.rootDir, {Uuid? uuid}) : _uuid = uuid ?? const Uuid();

  final Directory rootDir;
  final Uuid _uuid;

  _MutableSession? _current;

  SessionSnapshot? get snapshot => _current?.toSnapshot();

  Future<SessionSnapshot> create() async {
    final id = _uuid.v4();
    final directory = Directory(p.join(rootDir.path, id));
    await directory.create(recursive: true);
    _current = _MutableSession(
      id: id,
      createdAt: DateTime.now().toUtc().toIso8601String(),
      directory: directory,
      pages: [],
    );
    await _persist();
    return _current!.toSnapshot();
  }

  Future<SessionSnapshot?> findUnfinished() async {
    await rootDir.create(recursive: true);
    final entries = await rootDir.list(followLinks: false).toList();
    final sessions = <SessionSnapshot>[];
    for (final entry in entries) {
      if (entry is! Directory) continue;
      final id = p.basename(entry.path);
      try {
        final loaded = await _readSession(id);
        if (loaded.pages.isNotEmpty) {
          sessions.add(loaded);
        }
      } catch (_) {
        // Ignore incomplete or corrupt folders left by a crash mid-write.
      }
    }
    if (sessions.isEmpty) return null;
    sessions.sort(
      (a, b) => b.manifest.createdAt.compareTo(a.manifest.createdAt),
    );
    return sessions.first;
  }

  Future<SessionSnapshot> resume(String id) async {
    final loaded = await _readSession(id);
    _current = _MutableSession(
      id: loaded.manifest.id,
      createdAt: loaded.manifest.createdAt,
      directory: loaded.directory,
      pages: List<PageRecord>.from(loaded.pages),
    );
    return _current!.toSnapshot();
  }

  Future<void> discard([String? id]) async {
    final target = id ?? _current?.id;
    if (target == null) return;
    final dir = Directory(p.join(rootDir.path, target));
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
    if (_current?.id == target) {
      _current = null;
    }
  }

  Future<SessionSnapshot> ensureCurrent() async {
    final existing = _current;
    if (existing != null) {
      return existing.toSnapshot();
    }
    return create();
  }

  Future<PageRecord> appendPage(String sourcePath, {int? insertIndex}) async {
    await ensureCurrent();
    final current = _current!;
    final page = await _importPage(current.directory, sourcePath);
    if (insertIndex == null || insertIndex >= current.pages.length) {
      current.pages.add(page);
    } else {
      final index = insertIndex < 0 ? 0 : insertIndex;
      current.pages.insert(index, page);
    }
    await _persist();
    return page;
  }

  Future<List<PageRecord>> appendPages(
    List<String> sourcePaths, {
    int? insertIndex,
  }) async {
    await ensureCurrent();
    final current = _current!;
    final imported = <PageRecord>[];
    var cursor = insertIndex;
    for (final sourcePath in sourcePaths) {
      final page = await _importPage(current.directory, sourcePath);
      if (cursor == null || cursor >= current.pages.length) {
        current.pages.add(page);
      } else {
        final index = cursor < 0 ? 0 : cursor;
        current.pages.insert(index, page);
        cursor = index + 1;
      }
      imported.add(page);
    }
    if (imported.isNotEmpty) {
      await _persist();
    }
    return imported;
  }

  Future<PageRecord> replacePage(String pageId, String sourcePath) async {
    await ensureCurrent();
    final current = _current!;
    final index = current.pages.indexWhere((page) => page.id == pageId);
    if (index < 0) {
      throw ScanStackException(
        ScannerErrorCode.notFound,
        'Page $pageId was not found.',
      );
    }
    final previous = current.pages[index];
    final replacement = await _importPage(
      current.directory,
      sourcePath,
      rotation: previous.rotation,
    );
    current.pages[index] = replacement;
    await _persist();
    final previousFile = File(previous.path);
    if (await previousFile.exists()) {
      await previousFile.delete();
    }
    return replacement;
  }

  Future<void> deletePage(String pageId) async {
    await ensureCurrent();
    final current = _current!;
    final index = current.pages.indexWhere((page) => page.id == pageId);
    if (index < 0) {
      throw ScanStackException(
        ScannerErrorCode.notFound,
        'Page $pageId was not found.',
      );
    }
    final removed = current.pages.removeAt(index);
    await _persist();
    final file = File(removed.path);
    if (await file.exists()) {
      await file.delete();
    }
  }

  Future<PageRecord> rotatePage(String pageId, int delta) async {
    await ensureCurrent();
    final current = _current!;
    final index = current.pages.indexWhere((page) => page.id == pageId);
    if (index < 0) {
      throw ScanStackException(
        ScannerErrorCode.notFound,
        'Page $pageId was not found.',
      );
    }
    final page = current.pages[index];
    final next = normalizeRotation(page.rotation + delta);
    final updated = page.copyWith(rotation: next);
    current.pages[index] = updated;
    await _persist();
    return updated;
  }

  Future<void> reorderPages(List<String> orderedIds) async {
    await ensureCurrent();
    final current = _current!;
    final byId = {for (final page in current.pages) page.id: page};
    if (orderedIds.length != current.pages.length ||
        orderedIds.any((id) => !byId.containsKey(id)) ||
        orderedIds.toSet().length != current.pages.length) {
      throw const ScanStackException(
        ScannerErrorCode.notFound,
        'Page order does not match the current document.',
      );
    }
    current.pages
      ..clear()
      ..addAll(orderedIds.map((id) => byId[id]!));
    await _persist();
  }

  SessionSnapshot assertNotEmpty() {
    final current = _current;
    if (current == null || current.pages.isEmpty) {
      throw const ScanStackException(
        ScannerErrorCode.emptyDocument,
        'Scan at least one page before saving a PDF.',
      );
    }
    return current.toSnapshot();
  }

  Future<PageRecord> _importPage(
    Directory sessionDir,
    String sourcePath, {
    int rotation = 0,
  }) async {
    final id = _uuid.v4();
    final ext = _normalizedImageExtension(sourcePath);
    final filename = '$id$ext';
    final destination = File(p.join(sessionDir.path, filename));
    if (p.normalize(sourcePath) != p.normalize(destination.path)) {
      await File(sourcePath).copy(destination.path);
    }
    return PageRecord(
      id: id,
      filename: filename,
      path: destination.path,
      rotation: normalizeRotation(rotation),
      insertedAt: DateTime.now().toUtc().toIso8601String(),
    );
  }

  String _normalizedImageExtension(String sourcePath) {
    final ext = p.extension(sourcePath).toLowerCase();
    if (ext == '.jpg' || ext == '.jpeg') return '.jpg';
    if (ext == '.png') return '.png';
    return '.png';
  }

  Future<void> _persist() async {
    final current = _current;
    if (current == null) return;
    final manifestFile = File(p.join(current.directory.path, 'manifest.json'));
    final tempFile = File('${manifestFile.path}.tmp');
    final encoded = const JsonEncoder.withIndent('  ').convert(
      current.toManifest().toJson(),
    );
    await tempFile.writeAsString(encoded, flush: true);
    await tempFile.rename(manifestFile.path);
  }

  Future<SessionSnapshot> _readSession(String id) async {
    final directory = Directory(p.join(rootDir.path, id));
    final manifestFile = File(p.join(directory.path, 'manifest.json'));
    final raw = await manifestFile.readAsString();
    final manifest = SessionManifest.fromJson(
      jsonDecode(raw) as Map<String, dynamic>,
    );
    final pages = <PageRecord>[];
    for (final item in manifest.pages) {
      final pageFile = File(p.join(directory.path, item.filename));
      if (!await pageFile.exists()) {
        throw StateError('Missing page file ${item.filename}');
      }
      pages.add(
        PageRecord(
          id: item.id,
          filename: item.filename,
          path: pageFile.path,
          rotation: item.rotation,
          insertedAt: item.insertedAt,
        ),
      );
    }
    return SessionSnapshot(
      manifest: manifest,
      pages: List.unmodifiable(pages),
      directory: directory,
    );
  }
}

class _MutableSession {
  _MutableSession({
    required this.id,
    required this.createdAt,
    required this.directory,
    required this.pages,
  });

  final String id;
  final String createdAt;
  final Directory directory;
  final List<PageRecord> pages;

  SessionManifest toManifest() => SessionManifest(
        id: id,
        createdAt: createdAt,
        pages: pages.map((page) => page.toManifestPage()).toList(),
      );

  SessionSnapshot toSnapshot() => SessionSnapshot(
        manifest: toManifest(),
        pages: List<PageRecord>.unmodifiable(pages),
        directory: directory,
      );
}
