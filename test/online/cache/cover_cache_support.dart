import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value, Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/app_database.dart';
import 'package:kanaru/src/database/track_gc.dart' show trackOwnedChildTables;
import 'package:kanaru/src/database/tables.dart';
import 'package:kanaru/src/library/data/scan/native_cover_import.dart';
import 'package:kanaru/src/library/domain/covers/cover_choice.dart';
import 'package:kanaru/src/library/domain/scan/native_failure.dart';
import 'package:kanaru/src/media/domain/cover_files.dart';
import 'package:kanaru/src/media/domain/remote_covers.dart';
import 'package:kanaru/src/online/data/cache/cover_file_ops.dart';
import 'package:kanaru/src/online/data/cache/cover_names.dart';
import 'package:kanaru/src/online/data/cache/online_cover_cache.dart';
import 'package:kanaru/src/online/data/tracks/online_track_writer.dart';
import 'package:kanaru/src/plugins/data/store/plugin_row_types.dart';

import '../../database/support/test_db.dart';
import '../../playback/support/manual_open_clock.dart';
import '../proxy/support/world_rows.dart';
import '../proxy/hls/support/hls_upstream.dart';
import '../tracks/tracks_test_support.dart';

/// A JPEG-looking body: the signature the pre-check wants, then [size] bytes.
Uint8List jpegBytes([int size = 600, int seed = 1]) => Uint8List.fromList([
  0xFF,
  0xD8,
  0xFF,
  0xE0,
  for (var i = 0; i < size; i++) (i + seed) & 0xFF,
]);

/// Stands in for the Rust import: writes both sizes under `covers/` like it
/// does, the key follows the bytes. Can fail, throw or wait.
class ScriptedImporter implements CoverImporter {
  NativeFailure? failure;
  bool throwsOnImport = false;

  /// While set, every import waits for it.
  Completer<void>? hold;
  int calls = 0;

  @override
  Future<CoverImportResult> import({
    required String path,
    required String outDir,
    CoverCrop? crop,
  }) async {
    calls++;
    await hold?.future;
    if (throwsOnImport) throw StateError('native library missing');
    final f = failure;
    if (f != null) return CoverImportResult.failed(f);
    final bytes = File(path).readAsBytesSync();
    var h = 7;
    for (final b in bytes) {
      h = (h * 31 + b) & 0xFFFFFFFF;
    }
    final key = 'ab/${h.toRadixString(16).padLeft(32, '0')}';
    for (final size in CoverSize.values) {
      File('$outDir/${coverRelativePath(key, size)}')
        ..createSync(recursive: true)
        ..writeAsBytesSync(bytes);
    }
    return CoverImportResult.done(key: key);
  }
}

/// Plugin rows whose reads a test can make fail.
class FlakyRows extends WorldRows {
  FlakyRows(super.db, {super.clock});

  var liveThrows = false;
  var liveByIdThrows = false;

  /// Awaited before every `liveById` answer: a test holds a live check.
  Future<void> Function()? beforeLiveById;

  @override
  Future<List<PluginRow>> live() {
    if (liveThrows) return Future.error(StateError('rows unreadable'));
    return super.live();
  }

  @override
  Future<PluginRow?> liveById(String installId) async {
    await beforeLiveById?.call();
    if (liveByIdThrows) throw StateError('row unreadable');
    return super.liveById(installId);
  }
}

/// Everything an [OnlineCoverCache] test needs: a plugin database with one
/// streaming install, an https fake origin, a cache folder, a scripted
/// importer and a lock set. Call [install] once in `main`.
class CoverCacheRig {
  late AppDatabase db;
  late FlakyRows rows;
  late HlsUpstream up;
  late Directory tmp;
  late OnlineCoverCache cache;
  late PluginRow row;
  late ScriptedImporter importer;
  late ManualOpenClock clock;
  final locked = <String>{};
  var lockCalls = 0;
  var lockThrows = false;
  var _tick = 1000;

  Directory get root => Directory('${tmp.path}/online-covers');

  void install() {
    setUp(() async {
      db = openTestDb();
      rows = FlakyRows(db, clock: () => ++_tick);
      up = await HlsUpstream.start();
      tmp = Directory.systemTemp.createTempSync('cover_cache_test');
      importer = ScriptedImporter();
      clock = ManualOpenClock();
      locked.clear();
      lockCalls = 0;
      lockThrows = false;
      _id = null;
      row = await installRow();
    });
    tearDown(() async {
      await cache.close();
      await up.close();
      await db.close();
      tmp.deleteSync(recursive: true);
    });
  }

  /// Builds the cache (start it after seeding [root] if a test needs to).
  OnlineCoverCache start({
    int capBytes = 100 * 1024 * 1024,
    int sealedCapBytes = 100 * 1024 * 1024,
    CoverFileOps fileOps = const CoverFileOps(),
    int maxRunning = 4,
    Duration importTimeout = const Duration(seconds: 60),
  }) {
    return cache = OnlineCoverCache(
      rows: rows,
      database: db,
      lockedIds: () async {
        lockCalls++;
        if (lockThrows) throw StateError('lock check down');
        return Set.of(locked);
      },
      root: root,
      client: up.client,
      importer: importer,
      clock: clock,
      capBytes: capBytes,
      sealedCapBytes: sealedCapBytes,
      fileOps: fileOps,
      maxRunning: maxRunning,
      importTimeout: importTimeout,
    );
  }

  String get installId => row.installId;

  /// Installs the streaming plugin (again, for the same id): manifests may
  /// not declare `.test` hosts, so [WorldRows] reports them as declared and
  /// the consent is written here in the same transaction.
  Future<PluginRow> installRow({
    PluginSource source = repoSource,
    String? id,
  }) => rows.transaction(() async {
    final installed = await installStreaming(
      rows,
      installId: id ?? _id,
      source: source,
      manifest: streamingWith(hosts: ['example.com']),
    );
    _id = installed.installId;
    await (db.update(
      db.plugins,
    )..where((t) => t.installId.equals(installed.installId))).write(
      PluginsCompanion(consentedHostsJson: Value(jsonEncode(worldHosts))),
    );
    return (await rows.byId(installed.installId))!;
  });

  String? _id;

  /// The `sources.account` of the live install.
  String? get account => pluginSourceAccount(row);

  /// Writes the track row of [itemId] for the live install (a saved song).
  Future<void> saveSong(String itemId) async {
    final writer = OnlineTrackWriter(
      db,
      rows,
      configOf(db, rows),
      storageOf(db),
    );
    await writer.upsertCards(installId, [track(itemId)]);
  }

  /// Deletes the track row of [itemId] of the install (a song the library no
  /// longer holds).
  Future<void> dropSong(String itemId) async {
    final found = await db
        .customSelect(
          'SELECT id FROM tracks WHERE locator = ?',
          variables: [Variable<String>(itemId)],
        )
        .get();
    for (final r in found) {
      final id = r.read<int>('id');
      for (final child in trackOwnedChildTables) {
        await db.customStatement('DELETE FROM $child WHERE track_id = ?', [id]);
      }
      await db.customStatement('DELETE FROM tracks WHERE id = ?', [id]);
    }
  }

  /// The ref of a saved song: its row's account, [url] when it has a link.
  RemoteCoverRef songRef(
    String itemId, {
    String? account,
    String? path,
    String? installId,
  }) => RemoteCoverRef(
    installId: installId ?? this.installId,
    kind: RemoteCoverKind.track,
    itemId: itemId,
    url: path == null ? null : 'https://stream.example.test$path',
    account: account,
  );

  /// The folder of the live install, as the cache names it.
  String get liveGroup => coverGroupName(installId, account);

  RemoteCoverRef ref(
    String itemId, {
    String? path = '/c.jpg',
    String host = 'stream.example.test',
    RemoteCoverKind kind = RemoteCoverKind.track,
  }) => RemoteCoverRef(
    installId: installId,
    kind: kind,
    itemId: itemId,
    url: path == null ? null : 'https://$host$path',
  );

  /// Loads, waits for the answer and releases.
  Future<RemoteCoverResult> fetch(
    RemoteCoverRef r, {
    bool urgent = false,
  }) async {
    final load = cache.load(r, urgent: urgent);
    final result = await load.result;
    load.release();
    return result;
  }

  /// Group folders and their file names, as on disk. Scratch and trash
  /// folders are not groups; a folder removed meanwhile is skipped.
  Map<String, List<String>> onDisk() {
    if (!root.existsSync()) return {};
    final result = <String, List<String>>{};
    for (final d in root.listSync(followLinks: false).whereType<Directory>()) {
      final name = d.uri.pathSegments.where((s) => s.isNotEmpty).last;
      if (!isCoverGroupName(name)) continue;
      try {
        result[name] = [
          for (final f in d.listSync(followLinks: false))
            f.uri.pathSegments.where((s) => s.isNotEmpty).last,
        ];
      } on FileSystemException {
        // Purged between the two listings.
      }
    }
    return result;
  }
}
