import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/rendering.dart' show OffsetLayer;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/platform/domain/document_picker.dart';
import 'package:hilody/src/plugins/domain/install/repo_results.dart';
import 'package:hilody/src/plugins/domain/skins/skin_install_result.dart';
import 'package:hilody/src/plugins/state/skins/skin_ops.dart';
import 'package:hilody/src/plugins/state/skins/skin_store_providers.dart';
import 'package:hilody/src/plugins/state/store_ops.dart';
import 'package:path_provider/path_provider.dart'
    show getExternalStorageDirectory;

/// File name inside `skinzips/` that selects offline mode on Android (and
/// Linux when present), complementing the Linux `SKIN_OFFLINE=1` env var.
const String skinOfflineMarkerName = 'OFFLINE';

/// Resolves whether a skin selfcheck should run in offline mode: true when
/// `SKIN_OFFLINE=1` is set in [environment] (defaults to `Platform.environment`)
/// or a marker file named [skinOfflineMarkerName] exists inside [zipDir].
bool resolveSkinOfflineMode(
  Directory zipDir, {
  Map<String, String>? environment,
}) {
  final env = environment ?? Platform.environment;
  if (env['SKIN_OFFLINE'] == '1') return true;
  return File('${zipDir.path}/$skinOfflineMarkerName').existsSync();
}

/// Signature of a real-time condition poller (`RunningApp.pumpUntil`).
typedef SelfcheckPumpUntil = Future<void> Function(
  bool Function() condition, {
  required String what,
});

/// Keeps every provider in [providers] actively listened while awaiting
/// [action], closing every subscription in `finally`.
///
/// Riverpod 3 pauses providers with no active listener, so awaiting
/// `container.read(p.future)` or polling `container.read(p)` hangs when no
/// mounted widget watches `p`.
Future<R> withActiveProviders<R>(
  ProviderContainer container,
  Iterable<ProviderListenable<Object?>> providers,
  Future<R> Function() action,
) async {
  final subs = [for (final p in providers) container.listen(p, (_, _) {})];
  try {
    return await action();
  } finally {
    for (final sub in subs) {
      sub.close();
    }
  }
}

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
  Future<Result<void, DocumentError>> readFile(
    PickedDocument doc,
    File target, {
    required int maxBytes,
  }) async => const Err(DocumentError.unsupported);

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
  Future<bool> discard(SaveTarget target) async => true;

  @override
  Future<Result<void, DocumentError>> writeFile(
    SaveTarget target,
    File source,
  ) async => const Err(DocumentError.unsupported);

  @override
  Future<Result<void, DocumentError>> write(
    SaveTarget target,
    Uint8List bytes,
  ) async => const Err(DocumentError.unsupported);
}

/// Locates the directory holding fixture skin zips (`<slug>.zip`):
/// - Linux: `$SKIN_ZIPS`, or `test/plugins/fixtures/skins/zips` when present.
/// - Android: `<externalFilesDir>/skinzips` (pushed via `adb push` after
///   `pm clear` and run without `--clear`).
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
        '/sdcard/Android/data/io.github.hilody.hilody/files/skinzips/ '
        'after `pm clear` and run it-run.sh without --clear.',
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
      'Android: run `pm clear io.github.hilody.hilody`, then '
      '`adb shell mkdir -p /sdcard/Android/data/io.github.hilody.hilody/files/skinzips` '
      'and `adb push test/plugins/fixtures/skins/zips/. '
      '/sdcard/Android/data/io.github.hilody.hilody/files/skinzips/`, '
      'then run it-run.sh WITHOUT --clear.',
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

/// The hand-made scene skin: `scene.zip` pushed with the others on Android,
/// beside the zips folder in the repository.
String sceneSkinZip(Directory zipDir) {
  for (final path in [
    '${zipDir.path}/scene.zip',
    '${zipDir.path}/../scene.zip',
  ]) {
    if (File(path).existsSync()) return path;
  }
  throw TestFailure(
    'scene.zip not found: adb push test/plugins/fixtures/skins/scene.zip '
    'into skinzips/',
  );
}

/// Repacks [baseZip] with an updated `skin.json` (`version`, and optional `id`,
/// `name`) so update selfchecks can serve two real versions of one fixture skin.
Uint8List repackSkinZip(
  Uint8List baseZip, {
  required int version,
  String? id,
  String? name,
  Map<String, Object?> extra = const {},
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
      map.addAll(extra);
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
        'metadata': {'name': repoName},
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
  final existing = await withActiveProviders(container, [
    installedSkinRowsProvider,
  ], () => container.read(installedSkinRowsProvider.future));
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
      'Run on a clean profile (Android: pm clear before pushing skinzips/ '
      'and run it-run.sh without --clear; Linux: fresh XDG).',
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

/// Removes [installId] via `skinOpsProvider.remove`, failing if the operation
/// returns [RemoveResult.failed] or the row does not disappear from
/// `installedSkinRowsProvider`. Drops [installId] from [installedByRun] ONLY
/// after confirmed disappearance so failed removals stay tracked for cleanup.
Future<void> removeSkinOrFail(
  ProviderContainer container,
  String installId, {
  required Set<String> installedByRun,
  required SelfcheckPumpUntil pumpUntil,
}) async {
  final result = await container.read(skinOpsProvider).remove(installId);
  if (result == RemoveResult.failed) {
    throw TestFailure('skinOps.remove($installId) returned $result');
  }
  await withActiveProviders(
    container,
    [installedSkinRowsProvider],
    () => pumpUntil(() {
      final rows = container.read(installedSkinRowsProvider).value;
      return rows != null && rows.every((r) => r.installId != installId);
    }, what: 'skin row $installId disappeared after remove ($result)'),
  );
  installedByRun.remove(installId);
}

/// Attempts every cleanup step (restoring settings, removing every skin in
/// [installedByRun], removing every repository in [addedRepoIds]), verifying
/// [RemoveResult] and [RepoRemoveResult] and confirming each row disappears.
///
/// Failed IDs stay in [installedByRun] / [addedRepoIds], every remaining
/// cleanup item is still attempted, and a [TestFailure] is thrown at the end
/// if any step failed.
Future<void> cleanupSkinSelfcheck({
  required ProviderContainer container,
  required SelfcheckPumpUntil pumpUntil,
  required String prefix,
  required Set<String> installedByRun,
  Set<int>? addedRepoIds,
  List<Future<void> Function()> restoreSteps = const [],
  Object? primaryError,
}) async {
  final errors = <String>[];

  for (final step in restoreSteps) {
    try {
      await step();
    } on Object catch (e) {
      errors.add('restore step failed: $e');
    }
  }

  for (final id in installedByRun.toList()) {
    try {
      final result = await container.read(skinOpsProvider).remove(id);
      if (result == RemoveResult.failed) {
        errors.add('skin $id remove returned $result');
        continue;
      }
      await withActiveProviders(
        container,
        [installedSkinRowsProvider],
        () => pumpUntil(() {
          final rows = container.read(installedSkinRowsProvider).value;
          return rows != null && rows.every((r) => r.installId != id);
        }, what: 'cleanup skin $id row disappeared'),
      );
      installedByRun.remove(id);
    } on Object catch (e) {
      errors.add('skin $id cleanup failed: $e');
    }
  }

  if (addedRepoIds != null) {
    for (final repoId in addedRepoIds.toList()) {
      try {
        final result = await container.read(storeOpsProvider).remove(repoId);
        if (result == RepoRemoveResult.failed) {
          errors.add('repo $repoId remove returned $result');
          continue;
        }
        await withActiveProviders(
          container,
          [repoViewsProvider],
          () => pumpUntil(() {
            final repos = container.read(repoViewsProvider).value;
            return repos != null && repos.every((r) => r.id != repoId);
          }, what: 'cleanup repo $repoId row disappeared'),
        );
        addedRepoIds.remove(repoId);
      } on Object catch (e) {
        errors.add('repo $repoId cleanup failed: $e');
      }
    }
  }

  if (errors.isNotEmpty) {
    final primaryNote = primaryError == null
        ? ''
        : ' (primary test failure: $primaryError)';
    final summary =
        '$prefix cleanup FAILED (${errors.length}): ${errors.join('; ')} '
        '[remaining skins=$installedByRun, '
        'remaining repos=${addedRepoIds ?? const <int>{}}]$primaryNote';
    debugPrint(summary);
    throw TestFailure(summary);
  }
  debugPrint('$prefix cleanup done');
}

/// Captures a screenshot, deterministically disposes the `ui.Image` once
/// encoded (Audit 16-13), and fails loudly with [TestFailure] if encoding or
/// writing the PNG fails so missing evidence can never pass silently.
Future<void> captureSelfcheckShot(
  WidgetTester tester, {
  required String prefix,
  required String androidDirName,
  required String fileName,
  String? shotRootOverride,
}) async {
  final view = tester.binding.renderViews.first;
  final layer = view.debugLayer;
  if (layer is! OffsetLayer) {
    throw TestFailure(
      '$prefix screenshot $fileName FAILED: debugLayer is $layer',
    );
  }
  final data = await tester.runAsync(() async {
    final image = await layer.toImage(
      Offset.zero & (view.size * tester.view.devicePixelRatio),
    );
    try {
      debugPrint('$prefix shot $fileName size ${image.width}x${image.height}');
      return await image.toByteData(format: ui.ImageByteFormat.png);
    } finally {
      image.dispose();
    }
  });
  if (data == null) {
    throw TestFailure(
      '$prefix screenshot $fileName FAILED: PNG encoding returned null',
    );
  }
  final png = data.buffer.asUint8List();
  if (png.isEmpty) {
    throw TestFailure(
      '$prefix screenshot $fileName FAILED: encoded PNG is empty',
    );
  }
  final File target;
  if (shotRootOverride != null) {
    final dir = Directory(shotRootOverride);
    try {
      dir.createSync(recursive: true);
    } on Object catch (e) {
      throw TestFailure(
        '$prefix screenshot $fileName FAILED creating ${dir.path}: $e',
      );
    }
    target = File('${dir.path}/$fileName.png');
  } else if (Platform.isAndroid) {
    final base = await tester.runAsync(getExternalStorageDirectory);
    if (base == null) {
      throw TestFailure(
        '$prefix screenshot $fileName FAILED: getExternalStorageDirectory() returned null',
      );
    }
    final dir = Directory('${base.path}/$androidDirName');
    try {
      dir.createSync(recursive: true);
    } on Object catch (e) {
      throw TestFailure(
        '$prefix screenshot $fileName FAILED creating ${dir.path}: $e',
      );
    }
    target = File('${dir.path}/$fileName.png');
  } else {
    final shotRoot = Platform.environment['SHOT_DIR'];
    final dir = Directory(
      shotRoot == null || shotRoot.isEmpty ? '/tmp/hilody-it-shots' : shotRoot,
    );
    try {
      dir.createSync(recursive: true);
    } on Object catch (e) {
      throw TestFailure(
        '$prefix screenshot $fileName FAILED creating ${dir.path}: $e',
      );
    }
    target = File('${dir.path}/$fileName.png');
  }
  try {
    target.writeAsBytesSync(png);
  } on Object catch (e) {
    throw TestFailure(
      '$prefix screenshot $fileName FAILED writing ${target.path}: $e',
    );
  }
  if (!target.existsSync() || target.lengthSync() == 0) {
    throw TestFailure(
      '$prefix screenshot $fileName FAILED: ${target.path} missing or empty after write',
    );
  }
  debugPrint('$prefix shot $fileName ${target.path}');
}
