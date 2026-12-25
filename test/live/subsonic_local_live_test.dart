import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/library/data/cloud/subsonic/subsonic_cover_import.dart';
import 'package:hilody/src/library/data/cloud/subsonic/subsonic_song_refresh.dart';
import 'package:hilody/src/storage/data/subsonic/subsonic_client.dart';
import 'package:hilody/src/storage/data/subsonic/subsonic_mapping.dart';
import 'package:hilody/src/storage/data/subsonic/subsonic_provider.dart';
import 'package:hilody/src/storage/data/subsonic/subsonic_source.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_source_api/net.dart';
import 'package:logging/logging.dart';

import '../database/support/test_db.dart';

import '../support/test_cloud_connections.dart';

T _ok<T>(Result<T, SourceError> result) => result.fold(
  (v) => v,
  (e) => fail('Unexpected ${e.kind} (${e.statusCode})'),
);

Future<void> _docker(String action) async {
  final result = await Process.run('docker', [action, 'hilody-test-gonic']);
  expect(result.exitCode, 0, reason: result.stderr.toString());
}

// Dedicated disposable servers only. SUBSONIC_MUSIC is their shared host
// fixture directory. The suite removes and restores Bare/Bare.mp3 and
// stops and restarts hilody-test-gonic. Set {NAVIDROME,GONIC}_{URL,USER,PASSWORD}.
void main() {
  final env = Platform.environment;
  if (env['SUBSONIC_LOCAL'] != '1') {
    test('local Subsonic servers', () {}, skip: 'Set SUBSONIC_LOCAL=1');
    return;
  }
  final music = env['SUBSONIC_MUSIC']!;
  for (final server in ['NAVIDROME', 'GONIC']) {
    group(server, () {
      final url = env['${server}_URL']!;
      final user = env['${server}_USER']!;
      final password = env['${server}_PASSWORD']!;
      final http = SourceHttpClient();
      final cancel = CancelToken();
      SubsonicProvider provider({
        String? name,
        String? pass,
        String? base,
        Map<String, Object?>? auth,
      }) => const SubsonicSource().open(
        CloudOpenRequest(
          http: http,
          root: SourceAddress.parse(base ?? url)
              .fold((v) => v, (e) => throw e)
              .toString(),
          user: name ?? user,
          password: auth == null ? pass ?? password : null,
          storedAuth: auth,
        ),
      ) as SubsonicProvider;
      final live = provider();
      final client = live.client;
      late Map<String, Object?> auth;
      final songs = <String, SubsonicJson>{};
      SubsonicSong songFor(String title) =>
          SubsonicSong.fromJson(songs[title]!);
      String id(String title) => songFor(title).locator;

      Future<void> catalog({bool bare = true}) async {
        for (var i = 0; i < 60; i++) {
          final data = await client.api(
            'getRandomSongs',
            args: {'size': '100'},
            cancel: cancel,
          );
          if (data case {'randomSongs': {'song': List rows}}) {
            songs.clear();
            for (final song in rows.whereType<SubsonicJson>()) {
              songs[song['title'] as String] = song;
            }
            if (songs.containsKey('Bare') == bare &&
                songs.containsKey('Moon') &&
                songs.containsKey('1 Phút')) {
              return;
            }
          }
          // reuse-ok: test-real-sleep: external-poll: waits for a real server scan in a live-only test
          await Future<void>.delayed(const Duration(milliseconds: 250));
        }
        fail('Scan did not converge. Found ${songs.keys}');
      }

      setUpAll(() async {
        addTearDown(http.close);
        final logs = StringBuffer();
        final previous = Logger.root.level;
        Logger.root.level = Level.ALL;
        final subscription = Logger.root.onRecord.listen((r) {
          logs.writeln('${r.message} ${r.error} ${r.stackTrace}');
        });
        final secrets = [password, '${password}wrong'];
        addTearDown(() async {
          await subscription.cancel();
          Logger.root.level = previous;
          final text = logs.toString();
          expect(text.isNotEmpty, isTrue);
          expect(
            RegExp(r'[tspu]=').hasMatch(text) ||
                secrets.any(text.contains) ||
                RegExp(r'\b[0-9a-fA-F]{32}\b').hasMatch(text),
            isFalse,
            reason: 'Sensitive log output',
          );
        });
        auth = _ok(await live.connect(cancel: cancel)).auth;
        secrets.addAll([auth['t'].toString(), auth['s'].toString()]);
        await catalog();
      });

      test('token login without password in stored auth', () {
        expect(auth.keys, unorderedEquals(['mode', 's', 't']));
        expect(auth['mode'], 'token');
        expect(jsonEncode(auth).contains(password), isFalse);
      });
      for (final wrongUser in [false, true]) {
        test(wrongUser ? 'unknown user' : 'wrong password', () async {
          final bad = wrongUser
              ? provider(name: 'missing-local-user')
              : provider(pass: '${password}wrong');
          expect(
            (await bad.connect(cancel: cancel))
                .fold((_) => null, (e) => e.kind),
            SourceErrorKind.authFailed,
          );
        });
      }
      test('restored token can fetch a song', () async {
        final song = await provider(auth: auth).client
            .getSong(id('Moon'), cancel);
        expect(song['title'], 'Moon');
      });
      test('Vietnamese title and opaque ID', () async {
        final key = id('1 Phút');
        final song = await client.getSong(key, cancel);
        expect(song['id'].toString(), key);
        expect(song['title'], '1 Phút');
      });
      for (final entry in {
        'Moon': 'Moon/Moon.mp3',
        '1 Phút': 'Andiez/1 Phút.flac',
      }.entries) {
        final file = File('$music/${entry.value}');
        final size = file.lengthSync();
        for (final (label, start, end) in [
          ('first', 0, 99),
          ('middle', size ~/ 2, size ~/ 2 + 99),
          ('last', size - 100, size - 1),
          ('open', size - 250, null),
        ]) {
          test('${entry.key} $label range', () async {
            final expected = await file
                .openRead(start, (end ?? size - 1) + 1)
                .expand((b) => b)
                .toList();
            final response = _ok(
              await live.openRange(
                id(entry.key),
                start: start,
                endInclusive: end,
                cancel: cancel,
              ),
            );
            try {
              expect(response.status, 206);
              expect(
                await response.body
                    .expand((b) => b)
                    .take(expected.length + 1)
                    .toList(),
                expected,
              );
            } finally {
              response.close();
            }
          });
        }
        test('${entry.key} past EOF', () async {
          final result = await live.openRange(
            id(entry.key),
            start: size + 1,
            cancel: cancel,
          );
          result.fold((r) {
            r.close();
            fail('Unexpected HTTP ${r.status}');
          }, (e) => expect(e.kind, SourceErrorKind.protocol));
        });
      }
      test('embedded cover', () async {
        final ref = songFor('Moon').coverRef!;
        expect(_ok(await live.fetchCover(ref, cancel: cancel)), isNotEmpty);
      });
      test('missing cover', () async {
        // Navidrome synthesizes artwork if given the song ID instead.
        final ref = songFor('Bare').coverRef;
        expect(ref, isNull);
        expect(_ok(await live.fetchCover(ref ?? '', cancel: cancel)), isNull);
      });
      test('embedded lyrics', () async {
        final text = _ok(await live.fetchLyrics(id('1 Phút'), cancel: cancel));
        // Gonic 0.23 also advertises songLyrics v1.
        if (server == 'NAVIDROME' || client.songLyrics) {
          expect(client.songLyrics, isTrue);
          expect(text?.trim().isNotEmpty, isTrue);
        } else {
          expect(text == null, isTrue);
        }
      });
      test('no embedded lyrics', () async {
        expect(_ok(await live.fetchLyrics(id('Bare'), cancel: cancel)), isNull);
      });
      test('HTML is not Subsonic', () async {
        final html = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => html.close(force: true));
        html.listen((request) {
          request.response.headers.contentType = ContentType.html;
          request.response.write('<html>hello</html>');
          request.response.close();
        });
        final result = await provider(base: 'http://127.0.0.1:${html.port}')
            .connect(cancel: cancel);
        expect(
          result.fold((_) => null, (e) => e.kind),
          SourceErrorKind.notThisProtocol,
        );
      });
      // Navidrome needs ND_SCANNER_PURGEMISSING=always for getSong to
      // stop returning a retained row after it disappears from listings.
      test('rescan and single-song refresh mark a deleted copy gone', () async {
        final key = id('Bare');
        final db = openTestDb();
        addTearDown(db.close);
        final source = await addSource(
          db,
          kind: SourceKind.subsonic,
          uid: 'local',
        );
        final track = await addTrack(
          db,
          source,
          locator: key,
          status: TrackStatus.remote,
          now: 123,
        );
        final temp = await Directory.systemTemp.createTemp('subsonic-');
        addTearDown(() => temp.delete(recursive: true));
        final provider = SubsonicProvider(client);
        final refresh = SubsonicSongRefresh(
          db,
          traitsOf: testTraitsOf,
          providerFor: (_) => provider,
          reportAuthFailed: (_) async => fail('Unexpected auth failure'),
          covers: SubsonicCoverImport(db, temp.path),
        );
        final file = File('$music/Bare/Bare.mp3');
        final backup = await file.copy('${temp.path}/Bare.mp3');
        await file.delete();
        try {
          await client.api(
            'startScan',
            args: {'fullScan': 'true'},
            cancel: cancel,
          );
          await catalog(bare: false);
          await refresh.refresh(track);
          final row = await (db.select(
            db.tracks,
          )..where((t) => t.id.equals(track))).getSingle();
          await expectLater(
            client.getSong(key, cancel),
            throwsA(
              isA<SourceError>()
                  .having((e) => e.kind, 'kind', SourceErrorKind.notFound)
                  .having((e) => e.statusCode, 'code', 70),
            ),
          );
          expect(row.scanError, 'cloud_gone');
        } finally {
          await backup.copy(file.path);
          await client.api(
            'startScan',
            args: {'fullScan': 'true'},
            cancel: cancel,
          );
          await catalog();
        }
      }, timeout: const Timeout(Duration(minutes: 1)));
      if (server == 'GONIC') {
        test('stopped server is unreachable within five seconds', () async {
          try {
            await _docker('stop');
            final result = await provider()
                .connect(cancel: cancel)
                .timeout(const Duration(seconds: 5));
            expect(
              result.fold((_) => null, (e) => e.kind),
              SourceErrorKind.unreachable,
            );
          } finally {
            await _docker('start');
          }
        });
      }
    });
  }
}
