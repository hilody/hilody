import 'dart:io';

import 'package:hilody/src/foundation/undo_break.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/library/data/m3u/m3u_export_entries.dart';
import 'package:hilody/src/library/data/m3u/m3u_export_service.dart';
import 'package:hilody/src/library/data/m3u/m3u_results.dart';
import 'package:hilody/src/library/domain/playlists/playlist_ids.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/platform/data/document_picker_android.dart';
import 'package:hilody/src/platform/domain/document_picker.dart';

import '../../database/support/test_db.dart';
import 'support/m3u_env.dart';

void main() {
  // The whole file once per break, so that no break hides another: group
  // `break 0` is the control and must stay green.
  for (final number in [0, 40]) {
    group('break $number:', () {
      setUp(() => undoBreak = number);
      tearDown(() => undoBreak = 0);
      _tests();
    });
  }
}

void _tests() {
  late M3uEnv env;
  setUp(() async => env = await M3uEnv.open());

  SaveTarget target({String? dir}) {
    final path = '${dir ?? '${env.tmp}/lists'}/out.m3u';
    return SaveTarget(name: 'out.m3u', handle: path, localPath: path);
  }

  M3uExportService service() => M3uExportService(env.db, env.picker, realPath);

  M3uExportResult ok(Result<M3uExportResult, M3uExportError> r) =>
      (r as Ok<M3uExportResult, M3uExportError>).value;

  Future<String> playlist(List<int> ids) => env.repo.createPlaylist(
    name: 'P',
    tracks: [for (final i in ids) TrackId(i)],
  );

  test('order equals loadPlaylist after a move', () async {
    final a = await addTrack(env.db, env.source, locator: 'a.mp3', title: 'A');
    final b = await addTrack(env.db, env.source, locator: 'b.mp3', title: 'B');
    final c = await addTrack(env.db, env.source, locator: 'c.mp3', title: 'C');
    final uid = await playlist([a, b, c]);
    final before = (await env.repo.loadPlaylist(uid))!;
    await env.repo.moveEntry(uid, before.entries.last.uid, afterEntryUid: null);
    final expected = [
      for (final e in (await env.repo.loadPlaylist(uid))!.entries) e.info.title,
    ];
    final entries = (await loadM3uExportEntries(env.db, uid))!;
    expect([for (final e in entries) e.title], expected);
    expect(expected.first, 'C');
  });

  test(
    'absolute and relative text, missing rows keep path and EXTINF',
    () async {
      final a = await addTrack(
        env.db,
        env.source,
        locator: 'd/a.mp3',
        title: 'A',
      );
      final m = await addTrack(
        env.db,
        env.source,
        locator: 'm.mp3',
        title: 'M',
        status: TrackStatus.missing,
      );
      await env.db.customStatement(
        "UPDATE tracks SET artist = 'Ann', duration_ms = 200500 WHERE id = ?",
        [m],
      );
      final uid = await playlist([a, m]);

      expect(
        ok(await service().exportPlaylist(uid, target(), relative: false)),
        isA<M3uExportResult>()
            .having((r) => r.written, 'written', 2)
            .having((r) => r.skipped, 'skipped', 0),
      );
      expect(
        env.picker.lastText,
        '#EXTM3U\n#EXTINF:-1,A\n${env.music}/d/a.mp3\n'
        '#EXTINF:200,Ann - M\n${env.music}/m.mp3\n',
      );

      await service().exportPlaylist(uid, target(), relative: true);
      expect(
        env.picker.lastText,
        '#EXTM3U\n#EXTINF:-1,A\n../music/d/a.mp3\n'
        '#EXTINF:200,Ann - M\n../music/m.mp3\n',
      );
    },
  );

  test('relative paths use the canonical target folder', () async {
    final a = await addTrack(env.db, env.source, locator: 'a.mp3');
    Link('${env.tmp}/lists-link').createSync('${env.tmp}/lists');
    await service().exportPlaylist(
      await playlist([a]),
      target(dir: '${env.tmp}/lists-link'),
      relative: true,
    );
    expect(env.picker.lastText, contains('\n../music/a.mp3\n'));
  });

  test('remote and cue rows are skipped and counted', () async {
    final a = await addTrack(env.db, env.source, locator: 'a.mp3');
    final cue = await addTrack(env.db, env.source, locator: 'c.flac#2');
    final remote = await addSource(env.db, kind: SourceKind.plugin, root: 'p');
    final r = await addTrack(env.db, remote, locator: 'id1');
    final uid = await playlist([a, cue, r]);
    final res = ok(
      await service().exportPlaylist(uid, target(), relative: false),
    );
    expect((res.written, res.skipped), (1, 2));
    expect(env.picker.lastText, isNot(contains('c.flac')));
  });

  test('written and skipped count distinct songs, repeats once', () async {
    final a = await addTrack(env.db, env.source, locator: 'a.mp3');
    final cue = await addTrack(env.db, env.source, locator: 'c.flac#2');
    final uid = await playlist([a, a, cue, cue, a]);
    final res = ok(
      await service().exportPlaylist(uid, target(), relative: false),
    );
    expect((res.written, res.skipped), (1, 1));
  });

  test('removed entries are left out, order kept', () async {
    final a = await addTrack(env.db, env.source, locator: 'a.mp3', title: 'A');
    final b = await addTrack(env.db, env.source, locator: 'b.mp3', title: 'B');
    final c = await addTrack(env.db, env.source, locator: 'c.mp3', title: 'C');
    final uid = await playlist([a, b, c]);
    final detail = (await env.repo.loadPlaylist(uid))!;
    await env.repo.removeEntries(uid, [detail.entries[1].uid]);
    final res = ok(
      await service().exportPlaylist(uid, target(), relative: false),
    );
    expect(res.written, 2);
    expect(env.picker.lastText, contains('${env.music}/a.mp3'));
    expect(env.picker.lastText, contains('${env.music}/c.mp3'));
    expect(env.picker.lastText, isNot(contains('b.mp3')));
  });

  group('a list of songs', () {
    test('is written in the order given, a repeat once', () async {
      final a = await addTrack(
        env.db,
        env.source,
        locator: 'a.mp3',
        title: 'A',
      );
      final b = await addTrack(
        env.db,
        env.source,
        locator: 'b.mp3',
        title: 'B',
      );
      final c = await addTrack(
        env.db,
        env.source,
        locator: 'c.mp3',
        title: 'C',
      );
      final res = ok(
        await service().exportTracks(
          [TrackId(c), TrackId(a), TrackId(c), TrackId(b)],
          target(),
          relative: false,
        ),
      );
      expect((res.written, res.skipped), (3, 0));
      expect(
        env.picker.lastText,
        '#EXTM3U\n#EXTINF:-1,C\n${env.music}/c.mp3\n'
        '#EXTINF:-1,A\n${env.music}/a.mp3\n'
        '#EXTINF:-1,B\n${env.music}/b.mp3\n',
      );
    });

    test(
      'relative paths, and remote or cue rows skipped as in a playlist',
      () async {
        final a = await addTrack(
          env.db,
          env.source,
          locator: 'd/a.mp3',
          title: 'A',
        );
        final cue = await addTrack(env.db, env.source, locator: 'c.flac#2');
        final remote = await addSource(
          env.db,
          kind: SourceKind.plugin,
          root: 'p',
        );
        final r = await addTrack(env.db, remote, locator: 'id1');
        final res = ok(
          await service().exportTracks(
            [TrackId(cue), TrackId(a), TrackId(r)],
            target(),
            relative: true,
          ),
        );
        expect((res.written, res.skipped), (1, 2));
        expect(
          env.picker.lastText,
          '#EXTM3U\n#EXTINF:-1,A\n../music/d/a.mp3\n',
        );
      },
    );

    test(
      'an id with no song is left out; an unknown folder is typed',
      () async {
        final a = await addTrack(
          env.db,
          env.source,
          locator: 'a.mp3',
          title: 'A',
        );
        final res = ok(
          await service().exportTracks(
            [TrackId(9999), TrackId(a)],
            target(),
            relative: false,
          ),
        );
        expect(res.written, 1);
        const unknown = SaveTarget(name: 'o.m3u', handle: 'content://x');
        final folder = await service().exportTracks(
          [TrackId(a)],
          unknown,
          relative: true,
        );
        expect((folder as Err).error, M3uExportError.folderUnknown);
        expect(env.picker.discarded, [unknown]);
      },
    );

    test('more songs than one query holds keep their order', () async {
      final ids = <int>[];
      for (var i = 0; i < 1100; i++) {
        ids.add(
          await addTrack(env.db, env.source, locator: 's$i.mp3', title: 'T$i'),
        );
      }
      final entries = await loadM3uExportEntriesByTracks(
        env.db,
        ids.reversed.toList(),
      );
      // Every song at its place, across the chunk boundaries.
      expect(
        [for (final e in entries) e.title],
        [for (var i = 1099; i >= 0; i--) 'T$i'],
      );
    });

    test('a song listed again after the first chunk counts once, at its '
        'first place', () async {
      final ids = <int>[];
      for (var i = 0; i < 1100; i++) {
        ids.add(
          await addTrack(env.db, env.source, locator: 's$i.mp3', title: 'T$i'),
        );
      }
      final entries = await loadM3uExportEntriesByTracks(env.db, [
        ...ids,
        ids[10],
      ]);
      expect(entries.length, 1100);
      expect(entries[10].title, 'T10');
      expect(entries.where((e) => e.title == 'T10').length, 1);
    });
  });

  test('a thrown write error discards the target and propagates', () async {
    final a = await addTrack(env.db, env.source, locator: 'a.mp3');
    final uid = await playlist([a]);
    final t = target();
    env.picker.writeThrows = StateError('disk');
    await expectLater(
      service().exportPlaylist(uid, t, relative: false),
      throwsStateError,
    );
    expect(env.picker.discarded, [t]);
  });

  test('a failed write never deletes an Android file that was there', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel('hilody/documents');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      throw PlatformException(code: 'io');
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final a = await addTrack(env.db, env.source, locator: 'a.mp3');
    final uid = await playlist([a]);
    final android = M3uExportService(
      env.db,
      AndroidDocumentPicker(channel: channel),
      realPath,
    );

    final result = await android.exportPlaylist(
      uid,
      const SaveTarget(name: 'o.m3u', handle: 'content://x', hadContent: true),
      relative: false,
    );
    expect((result as Err).error, M3uExportError.writeFailed);
    expect(calls, ['write']);
  });

  test('a tombstoned source still exports through its mount', () async {
    final a = await addTrack(env.db, env.source, locator: 'a.mp3');
    final uid = await playlist([a]);
    await env.db.customStatement('UPDATE sources SET deleted_at = 5');
    final res = ok(
      await service().exportPlaylist(uid, target(), relative: false),
    );
    expect(res.written, 1);
  });

  test(
    'a gone playlist, an unknown folder and a write error are typed',
    () async {
      final a = await addTrack(env.db, env.source, locator: 'a.mp3');
      final uid = await playlist([a]);
      final t = target();
      final gone = await service().exportPlaylist('nope', t, relative: false);
      expect((gone as Err).error, M3uExportError.playlistGone);

      const unknown = SaveTarget(name: 'o.m3u', handle: 'content://x');
      final folder = await service().exportPlaylist(
        uid,
        unknown,
        relative: true,
      );
      expect((folder as Err).error, M3uExportError.folderUnknown);
      // An absolute export does not need the folder.
      expect(
        await service().exportPlaylist(uid, unknown, relative: false),
        isA<Ok<M3uExportResult, M3uExportError>>(),
      );

      env.picker.writeResult = const Err(DocumentError.unwritable);
      final bad = await service().exportPlaylist(uid, t, relative: false);
      expect((bad as Err).error, M3uExportError.writeFailed);
      expect(env.picker.discarded, [t, unknown, t]);
    },
  );

  test('Favorites leaves hidden duplicates out, like its page', () async {
    final a = await addTrack(env.db, env.source, locator: 'a.mp3', title: 'A');
    final b = await addTrack(env.db, env.source, locator: 'b.mp3', title: 'B');
    await env.repo.addToPlaylists(
      playlistUids: [PlaylistUids.favorites],
      tracks: [TrackId(a), TrackId(b)],
    );
    await env.db.customStatement(
      'UPDATE tracks SET dup_hidden = 1 WHERE id = ?',
      [b],
    );
    final entries = (await loadM3uExportEntries(
      env.db,
      PlaylistUids.favorites,
    ))!;
    expect([for (final e in entries) e.title], ['A']);
  });

  test('Favorites without a row exports an empty file', () async {
    final res = ok(
      await service().exportPlaylist(
        PlaylistUids.favorites,
        target(),
        relative: false,
      ),
    );
    expect((res.written, res.skipped), (0, 0));
    expect(env.picker.lastText, '#EXTM3U\n');
  });

  for (final relative in [false, true]) {
    test('round trip keeps the track ids (relative: $relative)', () async {
      final ids = [
        for (final n in ['a', 'd/b', 'c']) ...[
          await addTrack(env.db, env.source, locator: '$n.mp3', title: n),
        ],
      ];
      for (final n in ['a', 'd/b', 'c']) {
        env.file('$n.mp3');
      }
      final uid = await playlist([ids[2], ids[0], ids[1], ids[0]]);
      final t = target();
      await service().exportPlaylist(uid, t, relative: relative);
      final doc = PickedDocument(
        name: 'out.m3u',
        handle: t.handle,
        localPath: t.localPath,
      );
      env.picker.put(t.handle, env.picker.lastText!);
      final res = await env.service().importDocument(doc, fallbackName: 'x');
      final done = (res as Ok<M3uImportResult, M3uImportError>).value;
      final back = (await env.repo.loadPlaylist(done.playlistUid))!;
      expect(
        [for (final e in back.entries) e.info.id.value],
        [ids[2], ids[0], ids[1], ids[0]],
      );
    });
  }
}
