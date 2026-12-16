import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/library/data/m3u/m3u_results.dart';
import 'package:hilody/src/library/domain/playlists/playlist_ids.dart';
import 'package:hilody/src/library/state/m3u/m3u_providers.dart';
import 'package:hilody/src/library/ui/m3u/m3u_export_flow.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/platform/domain/document_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../database/support/test_db.dart';
import 'support/m3u_flow_harness.dart';

void flowTest(String name, Future<void> Function(WidgetTester t) body) =>
    testWidgets(name, (t) async {
      await body(t);
      await t.pumpAndSettle(const Duration(seconds: 5));
    });

Future<String> _playlist(
  WidgetTester t,
  M3uFlowHarness h, {
  String name = 'Road',
  List<String> songs = const ['a.mp3'],
}) async {
  for (final s in songs) {
    h.env.file(s);
  }
  return (await t.runAsync(() async {
    final ids = [
      for (final s in songs)
        TrackId(await addTrack(h.env.db, h.env.source, locator: s)),
    ];
    return h.env.repo.createPlaylist(name: name, tracks: ids);
  }))!;
}

/// The picker answers with a file in `lists/` (existing or not).
SaveTarget _target(M3uFlowHarness h, String name, {bool local = true}) {
  final path = '${h.env.tmp}/lists/$name';
  return SaveTarget(
    name: name,
    handle: path,
    localPath: local ? path : null,
    exists: File(path).existsSync(),
  );
}

Future<void> _run(
  WidgetTester t,
  M3uFlowHarness h,
  String uid, {
  bool relative = false,
}) async {
  final flow = h.start(t, (c) => runM3uExport(c, uid, relative: relative));
  await h.untilDone(t, flow);
  await t.pump();
  await t.pump(const Duration(milliseconds: 400));
}

void main() {
  flowTest(
    'iOS writes external tracks as absolute paths beside Documents tracks',
    (t) async {
      final h = await M3uFlowHarness.pump(t);
      final env = h.env;
      final root = '${env.tmp}/external';
      final uid = (await t.runAsync(() async {
        final source = await addSource(env.db, uid: 'external', root: root);
        await addMount(env.db, source, root: root);
        return env.repo.createPlaylist(
          name: 'Mixed',
          tracks: [
            TrackId(await addTrack(env.db, env.source, locator: 'a.mp3')),
            TrackId(await addTrack(env.db, source, locator: 'b.mp3')),
          ],
        );
      }))!;
      late String text;
      h.picker.exportDocument = (name, bytes) async {
        text = utf8.decode(bytes);
        return name;
      };
      await _run(t, h, uid, relative: true);
      expect(text.split('\n'), containsAll(['a.mp3', '$root/b.mp3']));
    },
  );

  flowTest(
    'export copy uses Documents and the final name, then imports outside',
    (t) async {
      final h = await M3uFlowHarness.pump(t);
      final uid = await _playlist(t, h, songs: ['Album/a.mp3']);
      late String text;
      h.picker.exportDocument = (name, bytes) async {
        expect(name, 'Road.m3u8');
        text = utf8.decode(bytes);
        return 'Road 2.m3u8';
      };
      await _run(t, h, uid, relative: true);
      expect(text.split('\n'), contains('Album/a.mp3'));
      expect(h.env.picker.writes, isEmpty);
      expect(
        find.text(h.l10n(t).playlistM3uExported(1, 'Road 2.m3u8')),
        findsOneWidget,
      );
      final imported = await t.runAsync(
        () => h.env
            .service(ios: true)
            .importDocument(h.env.list(text), fallbackName: 'Imported'),
      );
      expect(
        (imported as Ok<M3uImportResult, M3uImportError>).value.notInLibrary,
        0,
      );
    },
  );

  flowTest('export copy cancelled silently and releases busy', (t) async {
    final h = await M3uFlowHarness.pump(t);
    final uid = await _playlist(t, h);
    h.picker.exportDocument = (_, _) async => null;
    await _run(t, h, uid);
    expect(find.byType(SnackBar), findsNothing);
    expect(h.container.read(m3uExportBusyProvider), isFalse);
    expect(h.env.picker.discarded, isEmpty);
  });

  flowTest('absolute paths: file written, toast names the returned name', (
    t,
  ) async {
    final h = await M3uFlowHarness.pump(t);
    final uid = await _playlist(t, h);
    h.picker.onCreate = (_) async => _target(h, 'Road (1).m3u8');
    await _run(t, h, uid);
    expect(h.picker.suggestedName, 'Road.m3u8');
    expect(h.picker.createFilter!.matchesName('x.m3u8'), isTrue);
    final text = File('${h.env.tmp}/lists/Road (1).m3u8').readAsStringSync();
    expect(text, contains('${h.env.music}/a.mp3'));
    expect(
      find.text(h.l10n(t).playlistM3uExported(1, 'Road (1).m3u8')),
      findsOneWidget,
    );
    expect(h.container.read(m3uExportBusyProvider), isFalse);
  });

  group('a list of songs', () {
    Future<List<TrackId>> songs(WidgetTester t, M3uFlowHarness h) async {
      h.env.file('a.mp3');
      h.env.file('b.mp3');
      return (await t.runAsync(
        () async => [
          TrackId(await addTrack(h.env.db, h.env.source, locator: 'b.mp3')),
          TrackId(await addTrack(h.env.db, h.env.source, locator: 'a.mp3')),
        ],
      ))!;
    }

    flowTest('file named after the list, songs in the order given', (t) async {
      final h = await M3uFlowHarness.pump(t);
      final ids = await songs(t, h);
      h.picker.onCreate = (_) async => _target(h, 'out.m3u8');
      final flow = h.start(
        t,
        (c) => runM3uTrackListExport(
          c,
          name: 'Nghe nhiều nhất · 30 ngày',
          fallback: 'Fallback',
          tracks: () async => ids,
          relative: false,
        ),
      );
      await h.untilDone(t, flow);
      await t.pump(const Duration(milliseconds: 400));
      expect(h.picker.suggestedName, 'Nghe nhiều nhất · 30 ngày.m3u8');
      final text = File('${h.env.tmp}/lists/out.m3u8').readAsStringSync();
      expect(
        text.indexOf('${h.env.music}/b.mp3'),
        lessThan(text.indexOf('${h.env.music}/a.mp3')),
      );
      expect(
        find.text(h.l10n(t).playlistM3uExported(2, 'out.m3u8')),
        findsOneWidget,
      );
      expect(h.container.read(m3uExportBusyProvider), isFalse);
    });

    for (final (name, fails) in [('no song', false), ('a failed read', true)]) {
      flowTest('$name: a toast says so, no dialog', (t) async {
        final h = await M3uFlowHarness.pump(t);
        final flow = h.start(
          t,
          (c) => runM3uTrackListExport(
            c,
            name: 'x',
            fallback: 'Fallback',
            tracks: fails
                ? () async => throw StateError('db')
                : () async => const <TrackId>[],
            relative: false,
          ),
        );
        await h.untilDone(t, flow);
        await t.pump();
        // An empty list is not an error: it says there is nothing to write.
        final toast = fails
            ? h.l10n(t).playlistM3uExportFailed
            : h.l10n(t).historyNothingToExport;
        expect(find.text(toast), findsOneWidget);
        expect(h.picker.suggestedName, isNull);
        await t.pump(const Duration(seconds: 6));
        expect(h.container.read(m3uExportBusyProvider), isFalse);
      });
    }

    flowTest('a name no file can hold falls back to the one given', (t) async {
      final h = await M3uFlowHarness.pump(t);
      final ids = await songs(t, h);
      h.picker.onCreate = (_) async => _target(h, 'out.m3u8');
      final flow = h.start(
        t,
        (c) => runM3uTrackListExport(
          c,
          name: '  ',
          fallback: 'Fallback',
          tracks: () async => ids,
          relative: false,
        ),
      );
      await h.untilDone(t, flow);
      await t.pump(const Duration(milliseconds: 400));
      expect(h.picker.suggestedName, 'Fallback.m3u8');
    });
  });

  flowTest('relative paths are written relative to the file folder', (t) async {
    final h = await M3uFlowHarness.pump(t);
    final uid = await _playlist(t, h);
    h.picker.onCreate = (_) async => _target(h, 'rel.m3u8');
    await _run(t, h, uid, relative: true);
    final text = File('${h.env.tmp}/lists/rel.m3u8').readAsStringSync();
    expect(text, contains('../music/a.mp3'));
    expect(text, isNot(contains(h.env.tmp)));
  });

  flowTest('cancelled save dialog: nothing written or shown', (t) async {
    final h = await M3uFlowHarness.pump(t);
    final uid = await _playlist(t, h);
    await _run(t, h, uid);
    expect(h.picker.inner.writes, isEmpty);
    expect(find.byType(SnackBar), findsNothing);
  });

  group('an existing file', () {
    Future<(M3uFlowHarness, String)> setUpExisting(WidgetTester t) async {
      final h = await M3uFlowHarness.pump(t);
      final uid = await _playlist(t, h);
      File('${h.env.tmp}/lists/old.m3u8').writeAsStringSync('OLD');
      h.picker.onCreate = (_) async => _target(h, 'old.m3u8');
      return (h, uid);
    }

    flowTest('Cancel keeps the file', (t) async {
      final (h, uid) = await setUpExisting(t);
      final l10n = h.l10n(t);
      final flow = h.start(t, (c) => runM3uExport(c, uid, relative: false));
      await h.untilFound(
        t,
        find.text(l10n.playlistM3uReplaceTitle('old.m3u8')),
      );
      await t.tap(
        find.text(MaterialLocalizations.of(h.hostContext(t)).cancelButtonLabel),
      );
      await h.untilDone(t, flow);
      expect(File('${h.env.tmp}/lists/old.m3u8').readAsStringSync(), 'OLD');
      expect(h.picker.inner.writes, isEmpty);
    });

    flowTest('Replace overwrites it', (t) async {
      final (h, uid) = await setUpExisting(t);
      final l10n = h.l10n(t);
      final flow = h.start(t, (c) => runM3uExport(c, uid, relative: false));
      await h.untilFound(t, find.text(l10n.m3uExportReplace));
      await t.tap(find.text(l10n.m3uExportReplace));
      await h.untilDone(t, flow);
      expect(
        File('${h.env.tmp}/lists/old.m3u8').readAsStringSync(),
        contains('a.mp3'),
      );
    });
  });

  flowTest('Favorites is named by its display name', (t) async {
    final h = await M3uFlowHarness.pump(t);
    await _playlist(t, h);
    h.picker.onCreate = (_) async => null;
    await _run(t, h, PlaylistUids.favorites);
    expect(h.picker.suggestedName, '${h.l10n(t).playlistFavoritesName}.m3u8');
  });

  flowTest('the suggested name is cleaned and cut to 100 characters', (
    t,
  ) async {
    final h = await M3uFlowHarness.pump(t);
    final uid = await _playlist(t, h, name: 'a/b\u202E${'x' * 150}');
    await _run(t, h, uid);
    final name = h.picker.suggestedName!;
    expect(name, endsWith('.m3u8'));
    expect(name.length, 105);
    expect(name, startsWith('a_b x'));
  });

  flowTest('relative export with an unknown folder: discard and toast', (
    t,
  ) async {
    final h = await M3uFlowHarness.pump(t);
    final uid = await _playlist(t, h);
    final target = _target(h, 'x.m3u8', local: false);
    h.picker.onCreate = (_) async => target;
    await _run(t, h, uid, relative: true);
    expect(h.picker.inner.discarded, [target]);
    expect(find.text(h.l10n(t).m3uExportFolderUnknown), findsOneWidget);
  });

  flowTest('a write failure: discard once and the failure toast', (t) async {
    final h = await M3uFlowHarness.pump(t);
    final uid = await _playlist(t, h);
    final target = _target(h, 'x.m3u8');
    h.picker.onCreate = (_) async => target;
    h.picker.inner.writeResult = const Err(DocumentError.unwritable);
    await _run(t, h, uid);
    expect(h.picker.inner.discarded, [target]);
    expect(find.text(h.l10n(t).playlistM3uExportFailed), findsOneWidget);
  });

  flowTest('an unknown playlist: failure toast, no dialog', (t) async {
    final h = await M3uFlowHarness.pump(t);
    await _run(t, h, 'no-such-uid');
    expect(h.picker.suggestedName, isNull);
    expect(find.text(h.l10n(t).playlistM3uExportFailed), findsOneWidget);
  });

  flowTest('songs without a file are counted in the toast', (t) async {
    final h = await M3uFlowHarness.pump(t);
    final uid = await _playlist(t, h);
    await t.runAsync(() async {
      final remote = await addSource(h.env.db, name: 'Remote');
      final id = await addTrack(h.env.db, remote, locator: 'r1');
      await h.env.repo.addToPlaylists(
        playlistUids: [uid],
        tracks: [TrackId(id)],
      );
    });
    h.picker.onCreate = (_) async => _target(h, 'mix.m3u8');
    await _run(t, h, uid);
    final l10n = h.l10n(t);
    expect(
      find.text(l10n.m3uExportedSkipped(1, 'mix.m3u8', 1)),
      findsOneWidget,
    );
  });
}
