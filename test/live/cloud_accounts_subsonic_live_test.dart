import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/library/data/cloud/cloud_account_repository.dart';
import 'package:hilody/src/library/data/cloud/cloud_address.dart';
import 'package:hilody/src/library/data/cloud/cloud_credentials.dart';
import 'package:hilody/src/library/data/favorites_repository.dart';
import 'package:hilody/src/library/state/cloud/cloud_accounts_providers.dart';
import 'package:hilody/src/library/state/cloud/cloud_sync_controller.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/storage/data/net/source_http_client.dart';
import 'package:hilody/src/storage/data/subsonic/subsonic_client.dart';
import 'package:hilody/src/storage/data/subsonic/subsonic_mapping.dart';
import 'package:hilody/src/storage/data/subsonic/subsonic_provider.dart';
import 'package:hilody/src/storage/domain/cloud/source_error.dart';
import 'package:hilody/src/storage/domain/net/source_http_types.dart';
import 'package:hilody/src/storage/domain/net/source_net_error.dart';
import 'package:hilody/src/storage/state/subsonic_provider_factory.dart';

import '../database/support/test_db.dart';
import '../support/memory_settings_store.dart';

class _Http extends SourceHttpClient {
  final paths = <String>[];
  Future<void> Function()? afterPing;

  @override
  Future<Result<SourceResponse, SourceNetError>> send(
    SourceRequest request, {
    CancelToken? cancel,
    Duration? deadline,
    int? maxBytes,
    bool deadlineIncludesQueue = false,
  }) async {
    paths.add(request.url.path);
    final result = await super.send(
      request,
      cancel: cancel,
      deadline: deadline,
      maxBytes: maxBytes,
      deadlineIncludesQueue: deadlineIncludesQueue,
    );
    if (request.url.path.endsWith('/ping.view') && result.isOk) {
      await afterPing?.call();
    }
    return result;
  }
}

class _Server {
  _Server(this.name);
  final String name;
  String get url =>
      name == 'GONIC' ? 'http://127.0.0.1:4747' : 'http://127.0.0.1:4533';
  String get user => Platform.environment['${name}_USER']!;
  String get password => Platform.environment['${name}_PASSWORD']!;

  // Admin traffic is separate from the engine client. Never log response bodies.
  Future<void> change(String current, String next) async {
    final client = HttpClient()..findProxy = (_) => 'DIRECT';
    final login = {'username': user, 'password': current};
    try {
      if (name == 'GONIC') {
        Future<List<Cookie>> post(
          String path,
          Map<String, String> form,
          List<Cookie> cookies,
        ) async {
          final req = await client.postUrl(Uri.parse('$url$path'));
          req.followRedirects = false;
          req.cookies.addAll(cookies);
          req.headers.contentType = ContentType(
            'application',
            'x-www-form-urlencoded',
          );
          req.write(Uri(queryParameters: form).query);
          final res = await req.close();
          await res.drain<void>();
          expect(res.statusCode, inInclusiveRange(200, 399));
          return res.cookies;
        }

        final cookies = await post('/admin/login_do', login, []);
        expect(cookies.isNotEmpty, isTrue);
        await post(
          '/admin/change_password_do?user=${Uri.encodeQueryComponent(user)}',
          {'password_one': next, 'password_two': next},
          cookies,
        );
        return;
      }
      String? token;
      Future<Map<String, dynamic>> api(
        String method,
        String path, [
        Map<String, dynamic>? body,
      ]) async {
        final req = await client.openUrl(method, Uri.parse('$url$path'));
        req.followRedirects = false;
        req.headers.set('x-nd-client-unique-id', 'hilody-live');
        if (token != null) {
          req.headers.set('x-nd-authorization', 'Bearer $token');
        }
        if (body != null) {
          req.headers.contentType = ContentType.json;
          req.write(jsonEncode(body));
        }
        final res = await req.close();
        final data = await utf8.decoder.bind(res).join();
        expect(
          res.statusCode,
          inInclusiveRange(200, 299),
          reason: 'Navidrome $method',
        );
        return method == 'PUT' ? {} : jsonDecode(data) as Map<String, dynamic>;
      }

      final session = await api('POST', '/auth/login', login);
      token = session['token'] as String;
      final path = '/api/user/${session['id']}';
      final account = await api('GET', path);
      await api('PUT', path, {
        ...account,
        'password': next,
        'currentPassword': current,
        'changePassword': true,
      });
    } finally {
      client.close(force: true);
    }
  }
}

class _Fixture {
  final db = openTestDb();
  final http = _Http();
  late final CloudServices services = (
    factory: (kind, address, user, {password, storedAuth}) {
      expect(kind, SourceKind.subsonic);
      return createSubsonicProvider(
        client: http,
        address: address,
        username: user,
        password: password,
        storedAuth: storedAuth,
      );
    },
    decode: (_, _) => fail('Unexpected enrichment'),
    saveCover: (_) => fail('Unexpected cover'),
    metered: () => false,
  );
  late final container = ProviderContainer(
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
      cloudServicesProvider.overrideWithValue(services),
    ],
  );
  late final repo = container.read(cloudAccountRepositoryProvider);
  late final sync = container.read(cloudSyncProvider);
  Future<AccountResult> add(_Server s) =>
      repo.add(SourceKind.subsonic, s.url, s.user, s.password, s.name);
  Future<String> create(_Server s) async => (await add(s) as Added).uid;

  Future<SubsonicProvider> restore(String uid) async {
    final row = await repo.accounts.live(uid);
    expect(row.mount.enabled, isTrue);
    final src = row.source;
    return services.factory(
      src.kind,
      cloudAddressOf(src, row.mount),
      src.account!,
      storedAuth: cloudAuth(src.configJson),
    ) as SubsonicProvider;
  }

  Future<SourceError?> connect(String uid) async {
    final provider = await restore(uid);
    final result = await provider.connect(cancel: CancelToken());
    return result.fold((_) => null, (e) => e);
  }

  Future<void> close() async {
    container.dispose();
    http.close();
    await db.close();
  }
}

Future<void> _docker(String action) async {
  final result = await Process.run('docker', [action, 'hilody-test-gonic']);
  expect(result.exitCode, 0);
}

// Disposable loopback servers only. Requires {NAVIDROME,GONIC}_{USER,PASSWORD}.
// Temporarily rotates each password and restarts hilody-test-gonic.
void main() {
  if (Platform.environment['SUBSONIC_LOCAL'] != '1') {
    test('live Subsonic accounts', () {}, skip: 'Set SUBSONIC_LOCAL=1');
    return;
  }
  late _Fixture f;
  setUp(() {
    f = _Fixture();
    addTearDown(f.close);
  });
  final nav = _Server('NAVIDROME');
  final gonic = _Server('GONIC');
  for (final s in [nav, gonic]) {
    group(s.name, () {
      test(
        'token storage, UI projection, duplicate and empty password edits',
        () async {
          final uid = await f.create(s);
          final source = (await f.repo.accounts.live(uid)).source;
          final auth = cloudAuth(source.configJson);
          expect(auth.keys, unorderedEquals(['mode', 't', 's']));
          expect(auth['mode'] == 'token', isTrue);
          final rows = await f.db.customSelect('SELECT * FROM sources').get();
          for (final row in rows) {
            for (final value in row.data.values.whereType<String>()) {
              expect(value.contains(s.password), isFalse);
            }
          }
          final subscription = f.container.listen(
            cloudAccountsProvider,
            (_, _) {},
          );
          addTearDown(subscription.close);
          final view = (await f.container.read(cloudAccountsProvider.future))
              .single;
          expect(view.uid, uid);
          for (final secret in [
            s.password,
            auth['t'] as String,
            auth['s'] as String,
          ]) {
            expect(view.toString().contains(secret), isFalse);
          }
          expect((await f.add(s) as AlreadyAdded).uid, uid);
          expect(
            await f.db.select(f.db.sources).get(),
            hasLength(1),
            reason: 'a duplicate add must not create a second account',
          );
          final count = f.http.paths.length;
          expect(
            await f.repo.edit(uid, password: '', displayName: 'Renamed'),
            isA<Edited>(),
          );
          expect(f.http.paths.length, count);
          final renamed = (await f.repo.accounts.live(uid)).source;
          expect(renamed.name, 'Renamed');
          expect(renamed.configJson == source.configJson, isTrue);
          expect(await f.connect(uid), isNull);
          f.http.paths.clear();
          // Another origin with an empty password must not reuse the stored
          // credentials: the edit asks for the password and sends nothing.
          expect(
            await f.repo.edit(
              uid,
              address: s.url.replaceFirst('127.0.0.1', 'localhost'),
              password: '',
            ),
            isA<NeedsPassword>(),
          );
          expect(f.http.paths, isEmpty);
          expect(
            (await f.repo.accounts.live(uid)).source.configJson ==
                source.configJson,
            isTrue,
          );
        },
      );

      test('scheduled scans skip Subsonic', () async {
        final uid = await f.create(s);
        expect(f.http.paths, [
          '/rest/ping.view',
          '/rest/getOpenSubsonicExtensions.view',
        ]);
        f.http.paths.clear();
        await f.sync.scheduled();
        await expectLater(f.sync.trigger(uid), throwsStateError);
        await expectLater(f.sync.resumeEnrich(uid), throwsStateError);
        expect(f.http.paths, isEmpty);
      });

      test(
        'favorite survives removal and resolves through revived mount',
        () async {
          final uid = await f.create(s);
          final src = (await f.repo.accounts.live(uid)).source;
          final data = await (await f.restore(uid)).client.api(
            'getRandomSongs',
            args: {'size': '1'},
            cancel: CancelToken(),
          );
          final songs = (data['randomSongs'] as SubsonicJson)['song'] as List;
          final song = SubsonicSong.fromJson(songs.first as SubsonicJson);
          final id = await addTrack(
            f.db,
            src.id,
            uid: trackUid(uid, song.locator),
            locator: song.locator,
            status: TrackStatus.remote,
          );
          final favorites = FavoritesRepository(f.db);
          await favorites.setFavorite([TrackId(id)], true);
          await f.repo.remove(uid);
          expect(
            (await f.repo.accounts.find(uid))!.source.deletedAt,
            isNotNull,
          );
          final track = await f.db.select(f.db.tracks).getSingle();
          expect(track.id, id);
          expect(track.status, TrackStatus.remote);
          expect(track.lib, 1);
          expect(track.inLibrary, 1);
          expect(
            (await favorites.watchIds().first).contains(TrackId(id)),
            isTrue,
          );
          expect(await f.create(s), uid);
          expect((await f.repo.accounts.live(uid)).source.id, track.sourceId);
          final revived = await f.db.select(f.db.tracks).getSingle();
          expect(revived.id, id);
          expect(revived.lib, 1);
          final resolved = await (await f.restore(uid)).client
              .getSong(revived.locator, CancelToken());
          expect(SubsonicSong.fromJson(resolved).locator, song.locator);
        },
      );

      test('password rotation, needs-login gate and recovery', () async {
        final uid = await f.create(s);
        final random = Random.secure();
        final temporary = base64Url.encode(
          List.generate(24, (_) => random.nextInt(256)),
        );
        await s.change(s.password, temporary);
        try {
          final error = await f.connect(uid);
          expect(error?.kind, SourceErrorKind.authFailed);
          // Subsonic callers report adapter errors to the shared controller.
          f.sync.reportError(uid, error!);
          expect(f.sync.status(uid).phase, SyncPhase.needsLogin);
          final count = f.http.paths.length;
          await f.sync.trigger(uid);
          await f.sync.fullRescan(uid);
          await f.sync.resumeEnrich(uid);
          await f.sync.scheduled();
          expect(f.http.paths.length, count);
          expect(f.sync.status(uid).phase, SyncPhase.needsLogin);
        } finally {
          await s.change(temporary, s.password);
        }
        f.sync.clearAuthFailed(uid);
        expect(f.sync.status(uid).phase, SyncPhase.idle);
        expect(await f.connect(uid), isNull);
      });
    });
  }
  test(
    'Gonic outage between ping and extension discovery is isolated',
    () async {
      final a = await f.create(nav);
      final b = await f.create(gonic);
      f.http.afterPing = () async {
        f.http.afterPing = null;
        await _docker('stop');
      };
      try {
        final error = await f.connect(b);
        expect(error?.kind, SourceErrorKind.unreachable);
        f.sync.reportError(b, error!);
        expect(f.sync.status(b).error?.kind, SourceErrorKind.unreachable);
        expect(f.sync.status(a).phase, SyncPhase.idle);
        expect(await f.connect(a), isNull);
      } finally {
        await _docker('start');
        for (var i = 0; i < 40; i++) {
          if (await f.connect(b) == null) break;
          // reuse-ok: test-real-sleep: external-poll: wait for Docker's Gonic listener
          await Future<void>.delayed(const Duration(milliseconds: 250));
        }
        expect(await f.connect(b), isNull);
      }
    },
  );
}
