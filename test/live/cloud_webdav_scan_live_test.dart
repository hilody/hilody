import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/database.dart';
import 'package:kanaru/src/foundation/async/cancel_token.dart';
import 'package:kanaru/src/foundation/result.dart';
import 'package:kanaru/src/library/data/cloud/cloud_account_repository.dart';
import 'package:kanaru/src/library/data/cloud/enrich_runner.dart';
import 'package:kanaru/src/library/data/favorites_repository.dart';
import 'package:kanaru/src/library/domain/cloud/network_rules.dart';
import 'package:kanaru/src/library/domain/scan/tag_read.dart';
import 'package:kanaru/src/library/state/cloud/cloud_account_prefs_provider.dart';
import 'package:kanaru/src/library/state/cloud/cloud_sync_controller.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/platform/state/settings_providers.dart';
import 'package:kanaru/src/storage/data/net/source_http_client.dart';
import 'package:kanaru/src/storage/data/webdav/webdav_provider.dart';
import 'package:kanaru/src/storage/domain/cloud/storage_provider.dart';
import 'package:kanaru/src/storage/domain/net/source_address.dart';
import 'package:kanaru/src/storage/domain/net/source_http_types.dart';
import 'package:kanaru/src/storage/domain/net/source_net_error.dart';
import 'package:kanaru/src/storage/state/webdav_provider_factory.dart';
import 'package:logging/logging.dart';

import '../database/support/test_db.dart';
import '../support/memory_settings_store.dart';

typedef _Reply = Result<SourceStreamResponse, SourceNetError>;

class _Http extends SourceHttpClient {
  final calls = <String>[];
  Future<void> Function()? beforeSend;

  Future<_Reply> record(SourceRequest r, Future<_Reply> Function() send) async {
    final i = calls.length;
    calls.add(
      '${r.method} ${r.headers['Depth'] ?? ''} ${r.url.pathSegments.lastOrNull ?? ''}',
    );
    await beforeSend?.call();
    final result = await send();
    calls[i] +=
        ' ${result.fold((v) => v.status.toString(), (e) => e.kind.name)}';
    return result;
  }

  @override
  Future<_Reply> openStream(
    SourceRequest request, {
    CancelToken? cancel,
    Duration? deadline,
  }) => record(
    request,
    () => super.openStream(request, cancel: cancel, deadline: deadline),
  );
  @override
  Future<_Reply> openRange(
    SourceRequest request, {
    CancelToken? cancel,
    Duration? deadline,
  }) => record(
    request,
    () => super.openRange(request, cancel: cancel, deadline: deadline),
  );
}

// Never pass Docker diagnostics or command arguments into test failures.
Future<String> _docker(
  List<String> args, {
  String? input,
  Map<String, String>? env,
}) async {
  final p = await Process.start('docker', args, environment: env);
  final out = p.stdout.transform(utf8.decoder).join();
  final err = p.stderr.drain<void>();
  if (input != null) p.stdin.writeln(input);
  await p.stdin.close();
  await err;
  expect(await p.exitCode, 0, reason: 'docker ${args.first}');
  return out;
}

Future<String> _mount(String container, String target) async => (await _docker([
  'inspect',
  '-f',
  '{{range .Mounts}}{{if eq .Destination "$target"}}{{.Source}}{{end}}{{end}}',
  container,
])).trim();

class _Server {
  _Server(this.name);
  final String name;
  String get container => 'hilody-test-webdav-$name';
  String setting(String key) =>
      Platform.environment['WEBDAV_${name.toUpperCase()}_$key']!;
  String get user => setting('USER');
  String get password => setting('PASS');
  Uri get root => Uri.parse(setting('URL')).replace(host: '127.0.0.1');
  String auth(String pass) => base64Encode(utf8.encode('$user:$pass'));
  Uri url(String key) => root.resolveUri(Uri(pathSegments: key.split('/')));

  Future<List<int>> request(
    String method,
    String key, {
    String? to,
    List<int>? bytes,
    String? pass,
  }) async {
    final client = HttpClient()..findProxy = (_) => 'DIRECT';
    try {
      final req = await client.openUrl(method, url(key));
      req.followRedirects = false;
      req.headers.set('Authorization', 'Basic ${auth(pass ?? password)}');
      if (method == 'PROPFIND') req.headers.set('Depth', '0');
      if (to != null) {
        req.headers.set('Destination', url(to).toString());
        req.headers.set('Overwrite', 'F');
      }
      req.contentLength = bytes?.length ?? 0;
      if (bytes != null) req.add(bytes);
      final res = await req.close();
      final data = await res.fold<List<int>>([], (a, b) => a..addAll(b));
      if (res.statusCode ~/ 100 != 2) {
        throw HttpException('$method $key ${res.statusCode}');
      }
      return data;
    } finally {
      client.close(force: true);
    }
  }

  Future<void> ready([String? pass]) async {
    for (var i = 0; ; i++) {
      try {
        await request('PROPFIND', 'Music/', pass: pass);
        return;
      } on IOException {
        if (i >= 80) rethrow;
      }
      // reuse-ok: test-real-sleep: external-poll: Wait for a real Docker service to accept authenticated requests.
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
  }

  Future<void> rotate(String pass, Future<void> Function() check) async {
    Future<void> run(String value) async {
      if (name == 'nextcloud') {
        await _docker(
          [
            'exec',
            '-u',
            'www-data',
            '-e',
            'OC_PASS',
            container,
            'php',
            'occ',
            'user:resetpassword',
            '--password-from-env',
            user,
          ],
          env: {'OC_PASS': value},
        );
      } else if (name == 'rclone') {
        final data = await _mount(container, '/data');
        expect(data, endsWith('/webdav-data/rclone/data'));
        await _docker(['rm', '-f', container]);
        await _docker(
          [
            'run',
            '-d',
            '--name',
            container,
            '-p',
            '0.0.0.0:8081:8080',
            '-v',
            '$data:/data',
            '-e',
            'RCLONE_PASS',
            'rclone/rclone',
            'serve',
            'webdav',
            '/data',
            '--addr',
            ':8080',
            '--user',
            user,
          ],
          env: {'RCLONE_PASS': value},
        );
      } else if (name == 'nginx') {
        await _docker([
          'exec',
          '-i',
          container,
          'htpasswd',
          '-iB',
          '/etc/nginx/htpasswd',
          user,
        ], input: value);
      } else {
        final file = File(
          await _mount(container, '/usr/local/apache2/conf/htpasswd'),
        );
        final hash = await _docker([
          'exec',
          '-i',
          container,
          'htpasswd',
          '-niB',
          user,
        ], input: value);
        await file.writeAsString(hash);
      }
      await ready(value);
    }

    try {
      await run(pass);
      await check();
    } finally {
      await run(password);
    }
  }
}

const _song = 'Music/Albums/Andiez Album/1 Phút.flac';
const _single = 'Music/Singles/Bare.mp3';

class _Fixture {
  _Fixture(this.s, this.cache);
  final _Server s;
  final Directory cache;
  bool metered = false;
  final db = openTestDb();
  final http = _Http();
  final prefs = ProviderContainer(
    overrides: [settingsStoreProvider.overrideWithValue(MemorySettingsStore())],
  );
  late final favorites = FavoritesRepository(db);
  StorageProvider createProvider(
    String kind,
    SourceAddress address,
    String user, {
    String? password,
    Map<String, Object?>? storedAuth,
  }) => createWebDavProvider(
    client: http,
    address: address,
    username: user,
    password: password,
    storedAuth: storedAuth,
  );
  late final sync = CloudSyncController(
    db,
    createProvider,
    (p) => EnrichRunner.webDav(
      db,
      p as WebDavProvider,
      cache,
      // flutter test has no Rust library. Keep sparse mirrors and sidecar fetching real.
      decode: (paths) async => {
        for (final path in paths)
          path: TagRead(
            path: path,
            fields: TagFields(title: File(path).uri.pathSegments.last),
          ),
      },
      extract: (path, {required sidecars}) async {
        final file = File('${File(path).parent.path}/cover.jpg');
        if (!await file.exists()) return null;
        expect((await file.readAsBytes()).take(2), [255, 216]);
        return 'live-cover';
      },
    ),
    network: () => CloudNetwork(metered: metered, useMeteredData: false),
    interval: () => const Duration(days: 1),
    maintenance: () async {},
  );
  late final repo = CloudAccountRepository(
    db,
    createProvider,
    sync,
    prefs.read(cloudAccountPrefsProvider.notifier),
  );
  late String uid;
  Future<void> init() async {
    uid = (await repo.add(
      SourceKind.webdav,
      s.root.toString(),
      s.user,
      s.password,
      s.name,
    ) as Added).uid;
    http.calls.clear();
  }

  Future<void> close() async {
    sync.dispose();
    prefs.dispose();
    http.close();
    await db.close();
    await cache.delete(recursive: true);
  }

  Future<List<Track>> rows() => db.select(db.tracks).get();
  Future<Track> track(String key) async =>
      (await rows()).singleWhere((r) => r.relPath == key);
  Future<int> heart() async {
    final id = (await track(_song)).id;
    await favorites.setFavorite([TrackId(id)], true);
    return id;
  }

  Future<void> saved(int id) async =>
      expect(await favorites.watchIds().first, contains(TrackId(id)));
  void idle() {
    final status = sync.status(uid);
    expect(
      status.phase,
      SyncPhase.idle,
      reason: '${status.error?.kind} ${http.calls}',
    );
  }

  // Folder adds and root edits enqueue their own full scan.
  Future<void> automatic(Future<void> Function() change) async {
    final stream = StreamIterator(sync.watch(uid));
    try {
      await stream.moveNext();
      await change();
      var started = false;
      while (await stream.moveNext()) {
        final phase = stream.current.phase;
        if (phase == SyncPhase.checking ||
            phase == SyncPhase.listing ||
            phase == SyncPhase.enriching) {
          started = true;
        }
        if (phase == SyncPhase.failed ||
            phase == SyncPhase.needsLogin ||
            phase == SyncPhase.rateLimited ||
            started && phase == SyncPhase.idle) {
          break;
        }
      }
      idle();
    } finally {
      await stream.cancel();
    }
  }

  Future<void> add([String key = 'Music']) => automatic(() async {
    await repo.addLibraryFolder(uid, key);
  });
  Future<void> scan() async {
    await sync.trigger(uid);
    idle();
  }
}

// Disposable local Docker fixtures only. Source WEBDAV_<NAME>_{USER,PASS,URL}
// and set WEBDAV_LOCAL=1. Rotates passwords and restarts the four servers.
void _liveTest(String name, Future<void> Function() body) =>
    test(name, body, timeout: const Timeout(Duration(minutes: 3)));

void main() {
  if (Platform.environment['WEBDAV_LOCAL'] != '1') {
    test('local Docker WebDAV', () {}, skip: 'Set WEBDAV_LOCAL=1');
    return;
  }
  for (final name in ['rclone', 'apache', 'nginx', 'nextcloud']) {
    final s = _Server(name);
    group(name, () {
      late _Fixture f;
      late List<String> paths;
      final random = Random.secure();
      final temporary =
          'Test!${base64UrlEncode(List.generate(18, (_) => random.nextInt(256)))}aZ1';
      setUpAll(() async {
        const ports = {
          'rclone': 8081,
          'apache': 8082,
          'nginx': 8083,
          'nextcloud': 8084,
        };
        expect(s.root.port, ports[name]);
        expect(s.root.scheme, 'http');
        final data = Directory(
          await _mount('hilody-test-webdav-rclone', '/data'),
        );
        final tree = Directory(
          '${data.parent.parent.parent.path}/webdav-music',
        );
        paths = [
          await for (final file in Directory(
            '${tree.path}/Music',
          ).list(recursive: true))
            if (file is File && RegExp(r'\.(mp3|flac)$').hasMatch(file.path))
              file.path.substring(tree.path.length + 1),
        ];
        expect(paths, hasLength(9));
      });
      setUp(() async {
        final secrets = [
          for (final pass in [s.password, temporary]) ...[pass, s.auth(pass)],
        ];
        var leaked = false;
        final level = Logger.root.level;
        Logger.root.level = Level.ALL;
        final logs = Logger.root.onRecord.listen((r) {
          final line =
              '${r.loggerName} ${r.message} ${r.object} ${r.error} ${r.stackTrace}';
          leaked |= secrets.any(line.contains);
        });
        addTearDown(() async {
          await logs.cancel();
          Logger.root.level = level;
          expect(leaked, isFalse, reason: 'Credential in logs');
        });
        f = _Fixture(s, await Directory.systemTemp.createTemp());
        addTearDown(f.close);
        await f.init();
      });
      _liveTest('1 exact scope and decoded paths', () async {
        await f.add();
        final rows = await f.rows();
        expect(rows.map((t) => t.relPath), unorderedEquals(paths));
        for (final t in rows) {
          expect(t.status, 'present');
          expect(t.locator, t.relPath);
          expect(t.title, t.relPath.split('/').last);
        }
      });
      _liveTest('2 unchanged scan', () async {
        await f.add();
        final first = f.http.calls.toList();
        await f.db.customStatement('CREATE TEMP TABLE writes(n INTEGER)');
        for (final op in ['INSERT', 'UPDATE', 'DELETE']) {
          await f.db.customStatement(
            'CREATE TEMP TRIGGER count_$op AFTER $op ON tracks BEGIN INSERT INTO writes VALUES(1); END',
          );
        }
        f.http.calls.clear();
        await f.scan();
        final calls = f.http.calls;
        final writes = await f.db.customSelect('SELECT * FROM writes').get();
        debugPrint(
          '$name first ${first.length}, repeat ${calls.length}, writes ${writes.length}',
        );
        expect(writes, isEmpty);
        // rclone has no folder file id, so it has no tree change signal and
        // relists; only the written rows must stay at zero there.
        if (name == 'nextcloud') {
          expect(calls.length, lessThan(first.length));
          expect(
            calls.where(
              (r) =>
                  r.startsWith('PROPFIND infinity Music ') ||
                  r.startsWith('PROPFIND 1 Music '),
            ),
            isEmpty,
          );
        }
      });
      _liveTest('3 favorite follows MOVE', () async {
        await f.add();
        final id = await f.heart();
        const dest = 'Music/Singles/1 Phút.flac';
        await s.request('MOVE', _song, to: dest);
        try {
          await f.scan();
          final moved = await f.track(dest);
          final rows = await f.rows();
          final original = rows.singleWhere((t) => t.id == id);
          final hearts = await f.favorites.watchIds().first;
          expect(moved.status, 'present');
          if (name == 'nginx') {
            // nginx lists no etag or file id, so a move cannot be matched
            // (accepted limit): the saved row stays, missing and still saved.
            expect(original.status, 'missing');
            expect(hearts.map((v) => v.value), contains(id));
            expect(moved.id, isNot(id));
            return;
          }
          expect(
            moved.id,
            id,
            reason:
                '${f.http.calls} rows ${rows.length}, original ${original.status}, '
                'favorites ${hearts.map((v) => v.value)}',
          );
          expect(rows, hasLength(paths.length));
          await f.saved(id);
        } finally {
          await s.request('MOVE', dest, to: _song);
        }
      });
      _liveTest('4 deleted and returned track', () async {
        await f.add();
        final id = (await f.track(_single)).id;
        final bytes = await s.request('GET', _single);
        await s.request('DELETE', _single);
        try {
          await f.scan();
          expect((await f.track(_single)).status, 'missing');
        } finally {
          await s.request('PUT', _single, bytes: bytes);
        }
        await f.scan();
        final restored = await f.track(_single);
        expect(restored.status, 'present');
        expect(restored.id, id);
      });
      _liveTest('5 remove, restore and re-add Music', () async {
        await f.add();
        final id = await f.heart();
        final ids = (await f.rows()).map((t) => t.id).toList();
        // The repository exposes undoAdd only. Revive the tombstone to undo removal.
        for (var i = 0; i < 2; i++) {
          await f.repo.removeLibraryFolder(f.uid, 'Music');
          for (final t in await f.rows()) {
            expect(t.status, t.id == id ? 'remote' : 'hidden');
            expect(t.lib, t.id == id ? 1 : 0);
          }
          await f.saved(id);
          if (i == 1) await f.sync.trigger(f.uid);
          await f.add();
          final rows = await f.rows();
          expect(rows.map((t) => t.id), unorderedEquals(ids));
          expect(rows.map((t) => t.status), everyElement('present'));
          await f.saved(id);
        }
      });
      _liveTest('6 root round trip', () async {
        await f.add();
        final id = await f.heart();
        final before = await f.rows();
        for (final child in [true, false]) {
          await f.automatic(() async {
            expect(
              await f.repo.edit(
                f.uid,
                address: (child ? s.url('Music/') : s.root).toString(),
              ),
              isA<Edited>(),
            );
          });
          final rows = await f.rows();
          expect(rows, hasLength(paths.length));
          for (final old in before) {
            final t = rows.singleWhere((r) => r.id == old.id);
            expect(t.relPath, child ? old.relPath.substring(6) : old.relPath);
            expect(t.locator, t.relPath);
            expect(t.status, 'present');
          }
          await f.saved(id);
        }
      });
      _liveTest('7 password rotation and auth gate', () async {
        await f.add();
        await s.rotate(temporary, () async {
          f.http.calls.clear();
          await f.sync.trigger(f.uid);
          expect(
            f.sync.status(f.uid).phase,
            SyncPhase.needsLogin,
            reason: f.http.calls.toString(),
          );
          await f.sync.trigger(f.uid);
          await f.sync.fullRescan(f.uid);
          expect(f.http.calls, hasLength(1));
          expect(f.http.calls.single, endsWith(' 401'));
        });
        f.sync.clearAuthFailed(f.uid);
        await f.scan();
        expect(f.http.calls.length, greaterThan(1));
      });
      _liveTest('8 interrupted first scan', () async {
        // Queue two roots while metered, so even a single infinity page
        // leaves another listing request after the first committed batch.
        f.metered = true;
        for (final key in ['Music', 'Other']) {
          await f.repo.addLibraryFolder(f.uid, key);
          await f.sync.trigger(f.uid);
          expect(f.sync.status(f.uid).phase, SyncPhase.waitingUnmetered);
        }
        f.metered = false;
        Future<String>? stopping;
        f.http.beforeSend = () async {
          final status = f.sync.status(f.uid);
          if (status.phase == SyncPhase.listing && status.written > 0) {
            await (stopping ??= _docker(['stop', '-t', '2', s.container]));
          }
        };
        try {
          await f.sync.trigger(f.uid);
          expect(stopping, isNotNull);
          expect(f.sync.status(f.uid).phase, SyncPhase.failed);
          final rows = await f.rows();
          expect(rows, isNotEmpty);
          expect(rows.length, lessThan(paths.length + 1));
          expect(rows.map((t) => t.status), isNot(contains('missing')));
        } finally {
          f.http.beforeSend = null;
          if (stopping != null) {
            await _docker(['start', s.container]);
            await s.ready();
          }
        }
        await f.scan();
        expect(
          (await f.rows())
              .where((t) => t.status == 'present')
              .map((t) => t.relPath),
          unorderedEquals([...paths, 'Other/Moon.mp3']),
        );
        expect(f.sync.status(f.uid).pending, 0);
      });
      _liveTest('9 consecutive library 404s', () async {
        await f.add();
        const folder = 'Live404';
        const key = '$folder/Moon.mp3';
        final bytes = await s.request('GET', 'Other/Moon.mp3');
        await s.request('MKCOL', '$folder/');
        var deleted = false;
        try {
          await s.request('PUT', key, bytes: bytes);
          await f.add(folder);
          expect((await f.track(key)).status, 'present');
          await s.request('DELETE', '$folder/');
          deleted = true;
          for (final status in ['present', 'missing']) {
            f.http.calls.clear();
            await f.scan();
            expect(
              f.http.calls.any((r) => r.endsWith('$folder 404')),
              isTrue,
              reason: f.http.calls.toString(),
            );
            expect((await f.track(key)).status, status);
            expect(
              (await f.rows()).where(
                (t) => t.relPath != key && t.status == 'present',
              ),
              hasLength(paths.length),
            );
          }
        } finally {
          if (!deleted) await s.request('DELETE', '$folder/');
        }
      });
      _liveTest('10 cover and lyrics', () async {
        await f.add();
        final details = await f.db
            .customSelect(
              'SELECT rel_path,cover_src,lrc_locator FROM tracks JOIN track_details ON tracks.id=track_id',
            )
            .get();
        final art = details.singleWhere((r) => r.data['cover_src'] != null);
        expect(art.data['rel_path'], _song);
        expect(
          (jsonDecode(art.read<String>('cover_src')) as List).first,
          'Music/Albums/Andiez Album/cover.jpg',
        );
        final lrc = details.singleWhere((r) => r.data['lrc_locator'] != null);
        const stem = 'Music/Albums/Thờ Ơ Gapless/01 - Thờ Ơ (part 1)';
        expect(lrc.data['rel_path'], '$stem.flac');
        expect(lrc.data['lrc_locator'], '$stem.lrc');
        expect((await f.track(_song)).coverKey, 'live-cover');
      });
    });
  }
}
