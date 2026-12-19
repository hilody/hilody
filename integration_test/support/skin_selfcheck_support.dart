import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/rendering.dart' show OffsetLayer;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/platform/domain/document_picker.dart';
import 'package:hilody/src/plugins/domain/skins/skin_install_result.dart';
import 'package:hilody/src/plugins/state/skins/skin_ops.dart';
import 'package:hilody/src/plugins/state/skins/skin_store_providers.dart';
import 'package:path_provider/path_provider.dart'
    show getExternalStorageDirectory;

/// Reads a skin zip from a plain file path (and optionally returns a queued
/// path from [openDocument]), standing in for the system file picker dialog.
class SkinSelfcheckFilePicker implements DocumentPicker {
  String? nextPath;

  @override
  DocumentExport? get exportDocument => null;

  @override
  Future<PickedDocument?> openDocument(DocumentFilter filter) async {
    final path = nextPath;
    if (path == null) return null;
    nextPath = null;
    return PickedDocument(
      name: path.split('/').last,
      handle: path,
      localPath: path,
    );
  }

  @override
  Future<SaveTarget?> createDocument({
    required String suggestedName,
    DocumentFilter? filter,
  }) async => null;

  @override
  Future<Result<Uint8List, DocumentError>> read(
    PickedDocument doc, {
    required int maxBytes,
  }) async {
    try {
      final bytes = await File(doc.handle).readAsBytes();
      if (bytes.length > maxBytes) return const Err(DocumentError.tooLarge);
      return Ok(bytes);
    } on Object {
      return const Err(DocumentError.unreadable);
    }
  }

  @override
  Future<void> discard(SaveTarget target) async {}

  @override
  Future<Result<void, DocumentError>> write(
    SaveTarget target,
    Uint8List bytes,
  ) async => const Err(DocumentError.unsupported);
}

/// Locates the directory holding fixture skin zips (`<slug>.zip`):
/// - Linux: `$SKIN_ZIPS`, or `test/plugins/fixtures/skins/zips` when present.
/// - Android: `<externalFilesDir>/skinzips` (pushed via `adb push`).
///
/// Fails loudly with [TestFailure] when the directory or any of [requiredSlugs]
/// is missing so a selfcheck can never silently skip its subject.
Future<Directory> resolveSkinZipDir(
  WidgetTester tester, {
  required List<String> requiredSlugs,
}) async {
  final Directory dir;
  if (Platform.isAndroid) {
    final base = await tester.runAsync(getExternalStorageDirectory);
    if (base == null) {
      throw TestFailure(
        'getExternalStorageDirectory() returned null; push skin zips to '
        '/sdcard/Android/data/io.github.hilody.hilody/files/skinzips/',
      );
    }
    dir = Directory('${base.path}/skinzips');
  } else {
    final envDir = Platform.environment['SKIN_ZIPS'];
    if (envDir != null && envDir.isNotEmpty) {
      dir = Directory(envDir);
    } else {
      dir = Directory('test/plugins/fixtures/skins/zips');
    }
  }
  if (!dir.existsSync()) {
    throw TestFailure(
      'Skin zip directory not found at ${dir.path}. '
      'Linux: pass SKIN_ZIPS=<hilody-community/test/plugins/fixtures/skins/zips>. '
      'Android: adb push test/plugins/fixtures/skins/zips/. '
      '/sdcard/Android/data/io.github.hilody.hilody/files/skinzips/',
    );
  }
  final missing = <String>[
    for (final slug in requiredSlugs)
      if (!File('${dir.path}/$slug.zip').existsSync()) '$slug.zip',
  ];
  if (missing.isNotEmpty) {
    throw TestFailure(
      'Missing required skin zips in ${dir.path}: ${missing.join(', ')}',
    );
  }
  return dir;
}

/// Repacks [baseZip] with an updated `skin.json` (`version`, and optional `id`,
/// `name`) so update selfchecks can serve two real versions of one fixture skin.
Uint8List repackSkinZip(
  Uint8List baseZip, {
  required int version,
  String? id,
  String? name,
}) {
  final decoded = ZipDecoder().decodeBytes(baseZip);
  final out = Archive();
  var foundManifest = false;
  for (final file in decoded.files) {
    if (!file.isFile) continue;
    final content = file.content as List<int>;
    final baseName = file.name.split('/').last;
    if (baseName == 'skin.json') {
      foundManifest = true;
      final map = Map<String, Object?>.from(
        jsonDecode(utf8.decode(content)) as Map,
      );
      map['version'] = version;
      if (id != null) map['id'] = id;
      if (name != null) map['name'] = name;
      final encoded = utf8.encode(jsonEncode(map));
      out.addFile(ArchiveFile(file.name, encoded.length, encoded));
    } else {
      out.addFile(ArchiveFile(file.name, content.length, content));
    }
  }
  if (!foundManifest) {
    throw TestFailure('repackSkinZip: base zip did not contain skin.json');
  }
  final encoded = ZipEncoder().encode(out);
  return Uint8List.fromList(encoded);
}

/// Loopback HTTP server serving a valid Hilody skin catalog (`skins.json`) and
/// one or more skin zip payloads, supporting in-place version bumps for update
/// selfchecks without needing external network access.
class LocalSkinRepoServer {
  LocalSkinRepoServer._(this._server);

  final HttpServer _server;
  final Map<String, Uint8List> _zips = {};
  List<Map<String, Object?>> _entries = const [];
  String repoName = 'Selfcheck Skins';

  static Future<LocalSkinRepoServer> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final instance = LocalSkinRepoServer._(server);
    server.listen(instance._handle);
    return instance;
  }

  String get catalogUrl => 'http://127.0.0.1:${_server.port}/skins.json';

  /// Publishes a single skin [zipBytes] under [skinId] and [version] (reading
  /// name/author/description from its `skin.json`).
  void publishSkin({
    required String skinId,
    required int version,
    required Uint8List zipBytes,
  }) {
    final decoded = ZipDecoder().decodeBytes(zipBytes);
    Map<String, Object?>? manifest;
    for (final f in decoded.files) {
      if (f.isFile && f.name.split('/').last == 'skin.json') {
        manifest = Map<String, Object?>.from(
          jsonDecode(utf8.decode(f.content as List<int>)) as Map,
        );
        break;
      }
    }
    if (manifest == null) {
      throw TestFailure('publishSkin: zip missing skin.json');
    }
    final zipPath = 'zips/$skinId-v$version.zip';
    _zips['/$zipPath'] = zipBytes;
    final sha = crypto.sha256.convert(zipBytes).toString();
    _entries = [
      {
        'id': skinId,
        'version': version,
        'schema': manifest['schema'] ?? 1,
        'name': manifest['name'] ?? skinId,
        'author': manifest['author'] ?? 'hilody',
        'description': manifest['description'] ?? '',
        'parts': const ['seekbar'],
        'path': zipPath,
        'size': zipBytes.length,
        'sha256': sha,
      },
    ];
  }

  Future<void> _handle(HttpRequest request) async {
    final path = request.uri.path;
    if (path == '/skins.json') {
      final body = jsonEncode({
        'name': repoName,
        'data': const <Object?>[],
        'skins': _entries,
      });
      request.response
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType.json
        ..write(body);
      await request.response.close();
      return;
    }
    final bytes = _zips[path];
    if (bytes != null) {
      request.response
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType.binary
        ..add(bytes);
      await request.response.close();
      return;
    }
    request.response.statusCode = HttpStatus.notFound;
    await request.response.close();
  }

  Future<void> close() => _server.close(force: true);
}

/// Installs [zipPath] via the real `skinOpsProvider` prepare + install path.
///
/// Enforces clean-profile ownership before mutating: if the zip's `installId`
/// is already installed before this run, fails immediately so cleanup can never
/// delete a skin the user already had (Audit 16-R06). Adds the installed id to
/// [installedByRun] ONLY after `SkinInstalled` succeeds.
Future<String> installSkinZipOrFail(
  ProviderContainer container,
  String zipPath, {
  required Set<String> installedByRun,
}) async {
  final ops = container.read(skinOpsProvider);
  final existing = await container.read(installedSkinRowsProvider.future);
  final existingIds = {for (final v in existing) v.installId};

  final fileName = zipPath.split('/').last;
  final prepared = await ops
      .prepareFile(
        PickedDocument(name: fileName, handle: zipPath, localPath: zipPath),
      )
      .result;
  final held = switch (prepared) {
    Ok(:final value) => value,
    Err(:final error) => throw TestFailure(
      'prepareFile($fileName) failed: $error',
    ),
  };
  if (held.hasProblems) {
    ops.discard(held.token);
    throw TestFailure(
      'prepareFile($fileName) had blocking problems: ${held.problems}',
    );
  }
  if (existingIds.contains(held.installId)) {
    ops.discard(held.token);
    throw TestFailure(
      'Profile already has skin ${held.installId} ($fileName). '
      'Run on a clean profile (--clear on Android, fresh XDG on Linux).',
    );
  }
  final result = await ops.install(held.token);
  switch (result) {
    case SkinInstalled(:final installId):
      installedByRun.add(installId);
      return installId;
    case SkinInstallRefused(:final failure, :final decodeProblem):
      throw TestFailure(
        'install($fileName) refused: $failure ($decodeProblem)',
      );
    case SkinInstallPrepareFailed(:final failure):
      throw TestFailure('install($fileName) prepare failed: $failure');
  }
}

/// Captures a screenshot and deterministically disposes the `ui.Image` once
/// encoded (Audit 16-13). Screenshot I/O errors are logged and never mask test
/// assertions.
Future<void> captureSelfcheckShot(
  WidgetTester tester, {
  required String prefix,
  required String androidDirName,
  required String fileName,
}) async {
  try {
    final view = tester.binding.renderViews.first;
    final layer = view.debugLayer! as OffsetLayer;
    final data = await tester.runAsync(() async {
      final image = await layer.toImage(
        Offset.zero & (view.size * tester.view.devicePixelRatio),
      );
      try {
        debugPrint(
          '$prefix shot $fileName size ${image.width}x${image.height}',
        );
        return await image.toByteData(format: ui.ImageByteFormat.png);
      } finally {
        image.dispose();
      }
    });
    final png = data!.buffer.asUint8List();
    if (Platform.isAndroid) {
      final base = await tester.runAsync(getExternalStorageDirectory);
      if (base == null) {
        debugPrint('$prefix screenshot $fileName FAILED: no files dir');
        return;
      }
      final dir = Directory('${base.path}/$androidDirName')
        ..createSync(recursive: true);
      final file = File('${dir.path}/$fileName.png')..writeAsBytesSync(png);
      debugPrint('$prefix shot $fileName ${file.path}');
      return;
    }
    final shotRoot = Platform.environment['SHOT_DIR'];
    final dir = Directory(
      shotRoot == null || shotRoot.isEmpty ? '/tmp/hilody-it-shots' : shotRoot,
    )..createSync(recursive: true);
    File('${dir.path}/$fileName.png').writeAsBytesSync(png);
  } on Object catch (e) {
    debugPrint('$prefix screenshot $fileName FAILED: $e');
  }
}
