import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/library/data/edits/track_edits_service.dart';
import 'package:hilody/src/library/data/edits/track_rebuilder.dart';
import 'package:hilody/src/library/data/scan/library_passes.dart';
import 'package:hilody/src/library/data/scan/scan_writer.dart';
import 'package:hilody/src/library/data/song_lookup/song_lookup_client.dart';
import 'package:hilody/src/library/domain/scan/album_grouping.dart';
import 'package:hilody/src/library/domain/scan/read_rules.dart';
import 'package:hilody/src/library/domain/scan/scan_versions.dart';
import 'package:hilody/src/library/domain/scan/tag_read.dart';
import 'package:hilody/src/library/domain/tags/track_edit_op.dart';
import 'package:hilody/src/library/domain/tags/track_edits.dart';
import 'package:hilody/src/library/state/edit/track_edits_providers.dart';
import 'package:hilody/src/library/state/song_lookup/song_lookup_providers.dart';
import 'package:hilody/src/library/state/song_lookup/song_sources_providers.dart';
import 'package:hilody/src/library/ui/covers/song_source_cover.dart';
import 'package:hilody/src/library/ui/edit/song_lookup_sheet.dart';
import 'package:hilody/src/library/ui/edit/tag_editor.dart';
import 'package:hilody/src/media/domain/remote_covers.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/media/state/remote_covers_provider.dart';
import 'package:hilody/src/plugins/data/run/plugin_runner.dart';
import 'package:hilody/src/plugins/data/run/run_cancel.dart';
import 'package:hilody/src/plugins/data/store/plugin_rows.dart';
import 'package:hilody/src/plugins/domain/package/manifest_parser.dart';
import 'package:hilody/src/plugins/domain/package/plugin_manifest.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';
import 'package:hilody/src/plugins/domain/run/run_request.dart';
import 'package:hilody/src/plugins/state/plugin_run_provider.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody/src/plugins/state/store_ops.dart';
import 'package:hilody/src/screens/settings/ui/library/song_sources_section.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../database/support/test_db.dart';
import '../../../support/async_settle.dart';
import '../../../support/fake_remote_covers.dart';
import '../../../support/memory_settings_store.dart';
import '../support/library_harness.dart';
import '../../../support/test_cloud_connections.dart';

/// A 1x1 picture that decodes.
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

RemoteCoverFiles _picture() {
  final dir = Directory.systemTemp.createTempSync('song_cover');
  addTearDown(() => dir.deleteSync(recursive: true));
  final path = (File('${dir.path}/c.png')..writeAsBytesSync(_png)).path;
  return RemoteCoverFiles(thumbPath: path, fullPath: path);
}

Finder _inRow(_Env e, String album, Type type) => find.descendant(
  of: find.ancestor(of: e.row(album), matching: find.byType(InkWell)),
  matching: find.byType(type),
);

/// One release of each album, with a picture link naming [source].
RunOutcome _linked(String source, List<String> albums) => _ok([
  _candidate(
    releases: [
      for (final a in albums)
        {..._release(a), 'artworkUrl': 'https://img.example/$source-$a.jpg'},
    ],
  ),
]);

List<String> _asked(FakeRemoteCovers covers) => [
  for (final l in covers.loads)
    l.ref.itemId.replaceAll(RegExp(r'^.*/|\.jpg$'), ''),
];

/// The details line of a row; `\uFFFC` stands for the length difference.
Finder _line(String text) => find.byWidgetPredicate(
  (w) => w is RichText && w.text.toPlainText() == text,
);

Finder _rowOf(Finder line) =>
    find.ancestor(of: line, matching: find.byType(InkWell));

const _mobile = 412.0;
const _desktop = 1440.0;

/// Answers each plugin when the test says so.
class _Runner implements PluginRunner {
  final requests = <PluginRunRequest>[];
  final cancels = <String, RunCancel>{};
  final _answers = <String, Completer<RunOutcome>>{};

  List<String> get asked => [for (final r in requests) r.installId];

  @override
  Future<RunOutcome> run(PluginRunRequest request, {RunCancel? cancel}) {
    requests.add(request);
    cancels[request.installId] = cancel!;
    return (_answers[request.installId] = Completer()).future;
  }

  void answer(String id, RunOutcome outcome) => _answers[id]!.complete(outcome);

  @override
  void reportRejectedOutput(String installId, String script, String reason) {}

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Rows implements PluginRows {
  @override
  PluginManifest? manifestOf(PluginRow row) =>
      parseManifest(row.manifestJson).fold((m) => m, (_) => null);

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _names = {
  'itunes': 'iTunes',
  'mb': 'MusicBrainz',
  'kugou': 'Kugou',
  'bugs': 'Bugs',
};

PluginRow _plugin(String id, {int updatedAt = 1}) => PluginRow(
  installId: id,
  kind: 'metadata',
  name: _names[id] ?? id,
  version: 1,
  apiVersion: 1,
  manifestJson: jsonEncode({
    'metadata': {
      'apiVersion': 1,
      'type': 'metadata',
      'name': _names[id] ?? id,
      'version': 1,
      'hosts': ['musicbrainz.org'],
    },
    'script': {'song': 'song.js'},
  }),
  packageSha256: 'x',
  origin: 'file',
  consentedHostsJson: '[]',
  installedAt: 1,
  updatedAt: updatedAt,
);

Map<String, Object?> _release(String album, {int track = 6}) => {
  'album': album,
  'albumArtists': ['Taylor Swift'],
  'date': '2014-10-27',
  'trackNo': track,
  'trackTotal': 13,
};

Map<String, Object?> _candidate({
  String id = '1',
  String title = 'Shake It Off',
  int durationMs = 219000,
  String? version,
  List<Map<String, Object?>>? releases,
}) => {
  'id': id,
  'title': title,
  'artists': ['Taylor Swift'],
  'durationMs': durationMs,
  'version': ?version,
  'releases': releases ?? [_release('1989')],
};

RunOk _ok([List<Map<String, Object?>>? candidates]) =>
    RunOk(jsonEncode(candidates ?? [_candidate()]));

const _offline = RunOk(
  '[]',
  fetchFailure: FetchFailureInfo(kind: FetchFailureKind.network),
);

/// A song whose title is its file name and that has nothing else.
const _bare = TagFields(
  title: 'shake it off',
  artists: ['Taylor Swift'],
  durationMs: 219000,
);

const _mix = TagFields(
  title: 'Shake It Off',
  artists: ['Taylor Swift'],
  album: 'My Mix',
  albumArtists: ['Various Artists'],
  year: 2019,
  trackNo: 3,
  trackTotal: 20,
  discNo: 2,
  discTotal: 2,
  durationMs: 219000,
);

class _Env {
  _Env(this.tester, this.h, this.runner, this.plugins, this.service);

  final WidgetTester tester;
  final LibraryHarness h;
  final _Runner runner;
  final StreamController<List<PluginRow>> plugins;
  final _Recording Function() service;
  late int id;

  Future<void> io() =>
      settleIo(tester, rounds: 8, step: const Duration(milliseconds: 100));

  Future<void> open() async {
    unawaited(
      openTagEditor(
        h.router.routerDelegate.navigatorKey.currentContext!,
        trackIds: [TrackId(id)],
      ),
    );
    await io();
  }

  Finder get button => find.widgetWithText(FilledButton, 'Find info');

  Finder get sheet => find.text('Find song info');

  Future<void> look() async {
    await tester.ensureVisible(button);
    await tester.tap(button);
    await io();
  }

  Future<void> tap(Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pump();
    await tester.tap(finder);
    await io();
  }

  Future<void> answer(String source, [RunOutcome? outcome]) async {
    runner.answer(source, outcome ?? _ok());
    await io();
  }

  /// The rows of the list, by their album line.
  /// Not `find.text`: that also finds the editor's Album field.
  Finder row(String album) =>
      find.byWidgetPredicate((w) => w is Text && w.data == album);

  String field(TrackEditField f) => tester
      .widget<TextField>(
        find.descendant(
          of: find.byKey(ValueKey(f)),
          matching: find.byType(TextField),
          matchRoot: true,
        ),
      )
      .controller!
      .text;

  Future<void> type(TrackEditField f, String text) async {
    await tester.enterText(
      find.descendant(
        of: find.byKey(ValueKey(f)),
        matching: find.byType(TextField),
        matchRoot: true,
      ),
      text,
    );
    await tester.pump();
  }

  Future<void> sources() => tap(find.widgetWithText(KChip, 'All sources').last);
}

Future<_Env> _env(
  WidgetTester tester, {
  double width = _mobile,
  double height = 915,
  TagFields fields = _bare,
  String path = 'shake it off.mp3',
  List<String> installed = const ['itunes', 'mb'],
  Set<String> off = const {},
  FakeRemoteCovers? covers,
}) async {
  final runner = _Runner();
  final plugins = StreamController<List<PluginRow>>.broadcast();
  addTearDown(() => unawaited(plugins.close()));
  var rows = [for (final id in installed) _plugin(id)];
  plugins.stream.listen((next) => rows = next);
  late LibraryHarness h;
  h = await pumpLibrary(
    tester,
    width: width,
    height: height,
    rootScaffold: false,
    overrides: [
      pluginRunnerProvider.overrideWithValue(runner),
      remoteCoversProvider.overrideWithValue(
        covers ?? FakeRemoteCovers(answer: const RemoteCoverNone()),
      ),
      pluginRowsProvider.overrideWithValue(_Rows()),
      pluginIconProvider.overrideWith((ref, id) async => null),
      installedPluginsProvider.overrideWith((ref) async* {
        yield rows;
        yield* plugins.stream;
      }),
      songLookupPacerProvider.overrideWithValue(
        SongLookupPacer(now: tester.binding.clock.now),
      ),
      trackEditsServiceProvider.overrideWith(
        (ref) => _Recording(
          [],
          TrackEditsService(
            db: h.db,
            rebuilderOf: (_) =>
                TagTrackRebuilder(() => LibraryReadRules.defaults),
            traitsOf: testTraitsOf,
            grouping: () => AlbumGrouping.defaults,
            runLibraryPasses: (titles) => runLibraryPasses(
              h.db,
              grouping: AlbumGrouping.defaults,
              baseTitleKeys: titles,
            ),
          ),
        ),
      ),
    ],
  );
  if (off.isNotEmpty) {
    final watch = h.container.listen(songSourcesProvider, (_, _) {});
    await settleIo(tester);
    for (final id in off) {
      unawaited(
        h.container.read(songSourceActionsProvider).setEnabled(id, false),
      );
      await settleIo(tester);
    }
    watch.close();
  }
  final env = _Env(
    tester,
    h,
    runner,
    plugins,
    () => h.container.read(trackEditsServiceProvider) as _Recording,
  );
  env.id = await _add(tester, h, path, fields);
  return env;
}

class _Recording implements TrackEditsService {
  _Recording(this.saved, this.real);

  final List<List<TrackEditOp>> saved;
  final TrackEditsService real;
  Completer<void>? hold;

  @override
  Future<TrackEditsSaved> save(
    List<TrackEditOp> ops, {
    Map<Object?, String?> albums = const {},
  }) async {
    saved.add(ops);
    await hold?.future;
    return real.save(ops, albums: albums.cast());
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<int> _add(
  WidgetTester tester,
  LibraryHarness h,
  String path,
  TagFields fields,
) async {
  final source = await (h.db.select(
    h.db.sources,
  )..where((s) => s.id.equals(h.sourceId))).getSingle();
  final mounts = await (h.db.select(
    h.db.sourceMounts,
  )..where((m) => m.sourceId.equals(source.id))).get();
  if (mounts.isEmpty) await addMount(h.db, source.id, root: '/music');
  final out = await writeBatch(h.db, source.id, [
    PendingSnapshotWrite(
      PendingTrackSnapshot(
        sourceId: source.id,
        sourceUid: source.uid,
        locator: path,
        relPath: path,
        mtimeMs: 10,
        sizeBytes: 100,
        revision: '10:100',
        read: TagRead(path: path, fields: fields),
        now: 1000,
        tagsVersion: tagsPassVersion,
      ),
    ),
  ]);
  await pumpFuture(
    tester,
    runLibraryPasses(h.db, grouping: AlbumGrouping.defaults),
  );
  return out.snapshotIds.single;
}

void main() {
  for (final width in [_mobile, _desktop]) {
    final shell = width == _mobile ? 'mobile' : 'desktop';

    testWidgets('$shell: the button asks every source that is on, at once', (
      tester,
    ) async {
      final e = await _env(
        tester,
        width: width,
        installed: ['itunes', 'mb', 'bugs'],
        off: {'bugs'},
        fields: const TagFields(
          title: 'Shake It Off (feat. Someone)',
          artists: ['Taylor Swift', 'Someone'],
        ),
      );
      await e.open();
      await tester.pump(const Duration(seconds: 10));
      expect(e.runner.requests, isEmpty);
      await e.look();
      expect(e.runner.asked, ['itunes', 'mb']);
      for (final r in e.runner.requests) {
        expect(r.input, {'title': 'Shake It Off', 'artist': 'Taylor Swift'});
      }
      expect(find.text('Shake It Off · Taylor Swift'), findsOneWidget);
      expect(find.text('Searching…'), findsOneWidget);
      expect(find.byType(TextField, skipOffstage: false), findsWidgets);
    });

    testWidgets('$shell: the list shows once every source has answered', (
      tester,
    ) async {
      final e = await _env(tester, width: width);
      await e.open();
      await e.look();
      await e.answer(
        'mb',
        _ok([
          _candidate(releases: [_release('1989'), _release('Single Only')]),
          _candidate(id: '2', version: 'live', durationMs: 235000),
        ]),
      );
      expect(e.row('1989'), findsNothing);
      expect(find.text('Searching…'), findsOneWidget);
      await e.answer('itunes');
      // The same album at both is one row, named after the first source.
      expect(e.row('1989'), findsNWidgets(2));
      // No name is written; a screen reader still hears the source.
      expect(find.textContaining('iTunes', findRichText: true), findsNothing);
      expect(find.bySemanticsLabel(RegExp('iTunes')), findsOneWidget);
      expect(find.text('May be another version'), findsOneWidget);
      expect(find.text('Shake It Off · live'), findsOneWidget);
      expect(
        _line('3:55 \uFFFC · 2014 · track 6/13 · Taylor Swift'),
        findsOneWidget,
      );
      expect(find.text('+16 s'), findsOneWidget);
      expect(find.text('Searching…'), findsNothing);
    });

    testWidgets('$shell: after five seconds the rows there are show, and a '
        'late source moves none', (tester) async {
      final e = await _env(tester, width: width);
      await e.open();
      await e.look();
      await e.answer(
        'mb',
        _ok([
          _candidate(),
          _candidate(id: '2', version: 'live', releases: [_release('Tour')]),
        ]),
      );
      await tester.pump(songLookupShowAfter);
      await e.io();
      expect(e.row('1989'), findsOneWidget);
      expect(find.text('Searching…'), findsOneWidget);
      expect(find.text('More results'), findsNothing);
      final first = tester.getTopLeft(e.row('1989'));
      final tour = tester.getTopLeft(e.row('Tour'));
      // The count said when the list showed, never again.
      expect(find.bySemanticsLabel(RegExp('^2 results')), findsOneWidget);
      // A new album of the main group, and the one already shown.
      await e.answer(
        'itunes',
        _ok([
          _candidate(releases: [_release('Deluxe'), _release('1989')]),
        ]),
      );
      expect(tester.getTopLeft(e.row('1989')), first);
      expect(tester.getTopLeft(e.row('Tour')), tour);
      final more = tester.getTopLeft(find.text('More results')).dy;
      expect(more, greaterThan(tour.dy));
      expect(tester.getTopLeft(e.row('Deluxe')).dy, greaterThan(more));
      expect(find.bySemanticsLabel(RegExp('^2 results')), findsOneWidget);
      // The shared row still fills from the source it named.
      await e.tap(e.row('1989'));
      expect(
        find.text('Filled in from MusicBrainz, not saved yet'),
        findsOneWidget,
      );
    });

    testWidgets('$shell: a tap fills, closes, and says so with Undo', (
      tester,
    ) async {
      final e = await _env(tester, width: width);
      await e.open();
      await e.look();
      await e.answer('itunes');
      await e.answer('mb', _ok([]));
      await e.tap(e.row('1989'));
      expect(e.sheet, findsNothing);
      expect(e.field(.title), 'Shake It Off');
      expect(e.field(.album), '1989');
      expect(e.field(.trackNo), '6');
      expect(
        find.text('Filled in from iTunes, not saved yet').hitTestable(),
        findsOneWidget,
      );
      await tester.tap(find.text('Undo').hitTestable());
      await e.io();
      expect(e.field(.title), 'shake it off');
      expect(e.field(.album), '');
      expect(e.service().saved, isEmpty);
    });

    testWidgets('$shell: emptied fields are named; the same says so', (
      tester,
    ) async {
      final e = await _env(tester, width: width, fields: _mix);
      await e.open();
      await e.look();
      final bare = _ok([
        _candidate(
          releases: [
            {'album': '1989'},
          ],
        ),
      ]);
      await e.answer('itunes', bare);
      await e.answer('mb', _ok([]));
      await e.tap(e.row('1989'));
      expect(
        find.text(
          'Filled in from iTunes, not saved yet, cleared Album artist, Year, '
          'Track, Disc',
        ),
        findsOneWidget,
      );
      await e.look();
      await e.answer('itunes', bare);
      await e.answer('mb', _ok([]));
      await e.tap(e.row('1989'));
      expect(find.text('The info is already the same'), findsOneWidget);
    });

    testWidgets('$shell: Undo does nothing while saving', (tester) async {
      final e = await _env(tester, width: width);
      await e.open();
      await e.look();
      await e.answer('itunes');
      await e.answer('mb', _ok([]));
      await e.tap(e.row('1989'));
      e.service().hold = Completer();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pump();
      await tester.tap(find.text('Undo'), warnIfMissed: false);
      await tester.pump();
      expect(e.field(.album), '1989');
    });

    testWidgets('$shell: one source alone lists and fills from it; a source '
        'that is off is asked only by its button', (tester) async {
      final e = await _env(
        tester,
        width: width,
        installed: ['itunes', 'mb', 'bugs'],
        off: {'bugs'},
      );
      await e.open();
      await e.look();
      await e.answer('itunes');
      await e.answer(
        'mb',
        _ok([
          _candidate(releases: [_release('1989', track: 6)]),
        ]),
      );
      await e.sources();
      expect(find.text('Search sources'), findsOneWidget);
      expect(find.text('1 result'), findsNWidgets(3));
      expect(find.text('Not searched'), findsOneWidget);
      await e.tap(find.text('Search'));
      expect(e.runner.asked, ['itunes', 'mb', 'bugs']);
      await e.answer(
        'bugs',
        _ok([
          _candidate(releases: [_release('Only Bugs')]),
        ]),
      );
      await e.tap(find.text('MusicBrainz').last);
      expect(find.widgetWithText(KChip, 'MusicBrainz'), findsOneWidget);
      expect(e.row('Only Bugs'), findsNothing);
      expect(
        find.textContaining('MusicBrainz', findRichText: true),
        findsWidgets,
      );
      await e.tap(e.row('1989'));
      expect(
        find.text('Filled in from MusicBrainz, not saved yet'),
        findsOneWidget,
      );
      // The setting is as it was.
      expect(e.h.container.read(songSourcesProvider)!.map((s) => s.enabled), [
        true,
        true,
        false,
      ]);
    });

    testWidgets('$shell: nothing found says so', (tester) async {
      final e = await _env(tester, width: width);
      await e.open();
      await e.look();
      await e.answer('itunes', _ok([]));
      await e.answer('mb', _ok([]));
      expect(
        find.text(
          'This song was not found. Edit the title or artist and search again.',
        ),
        findsOneWidget,
      );
      expect(find.byType(KChip), findsNothing);
    });

    testWidgets('$shell: nothing found still offers a source that is off', (
      tester,
    ) async {
      final e = await _env(tester, width: width, off: {'mb'});
      await e.open();
      await e.look();
      // Not while the first search runs.
      expect(find.byType(KChip), findsNothing);
      await e.answer('itunes', _ok([]));
      expect(find.textContaining('was not found'), findsOneWidget);
      await e.sources();
      await e.tap(find.text('Search'));
      expect(e.runner.asked, ['itunes', 'mb']);
    });

    testWidgets('$shell: with every source off a second one can be tried', (
      tester,
    ) async {
      final e = await _env(tester, width: width, off: {'itunes', 'mb'});
      await e.open();
      await e.look();
      await e.sources();
      await e.tap(find.text('Search').first);
      await e.answer('itunes', _ok([]));
      await tester.binding.handlePopRoute();
      await e.io();
      await e.sources();
      await e.tap(find.text('Search'));
      expect(e.runner.asked, ['itunes', 'mb']);
    });

    testWidgets('$shell: a source that timed out is not a lost network', (
      tester,
    ) async {
      final e = await _env(tester, width: width, installed: ['itunes']);
      await e.open();
      await e.look();
      await e.answer(
        'itunes',
        const RunOk(
          '[]',
          fetchFailure: FetchFailureInfo(kind: FetchFailureKind.abandoned),
        ),
      );
      expect(find.text('No network connection.'), findsNothing);
      expect(
        find.textContaining("Can't connect to iTunes.", findRichText: true),
        findsOneWidget,
      );
    });

    for (final (what, outcome) in <(String, RunOutcome)>[
      ('removed', const RunUnavailable(RunUnavailableReason.notInstalled)),
      ('updated', const RunCancelled(RunCancelReason.pluginChanged)),
    ]) {
      testWidgets('$shell: the source list says a $what source failed', (
        tester,
      ) async {
        final e = await _env(tester, width: width);
        await e.open();
        await e.look();
        await e.answer('itunes', outcome);
        await e.answer('mb');
        await e.sources();
        expect(find.text('Could not search'), findsOneWidget);
      });
    }

    testWidgets('$shell: one source alone shows only its own lines, and an '
        'empty one cannot be picked', (tester) async {
      final e = await _env(
        tester,
        width: width,
        installed: ['itunes', 'mb', 'bugs'],
      );
      await e.open();
      await e.look();
      await e.answer('itunes');
      await e.answer('mb', const RunFailed(RunFailReason.memory));
      await tester.pump(songLookupShowAfter);
      await e.io();
      final failed = find.textContaining('ran into', findRichText: true);
      expect(failed, findsOneWidget);
      expect(find.text('Searching…'), findsOneWidget);
      await e.sources();
      await e.tap(find.text('MusicBrainz').last);
      // Nothing to list there, so the sheet stays.
      expect(find.text('Search sources'), findsOneWidget);
      await e.tap(find.text('iTunes').last);
      expect(find.widgetWithText(KChip, 'iTunes'), findsOneWidget);
      expect(failed, findsNothing);
      expect(find.text('Searching…'), findsNothing);
    });

    testWidgets('$shell: picking a source goes to the top of its list', (
      tester,
    ) async {
      final e = await _env(tester, width: width);
      await e.open();
      await e.look();
      await e.answer('itunes');
      await e.answer(
        'mb',
        _ok([
          for (var i = 0; i < 6; i++)
            _candidate(
              id: '$i',
              releases: [for (var j = 0; j < 5; j++) _release('Other $i-$j')],
            ),
        ]),
      );
      await tester.drag(e.row('Other 0-0'), const Offset(0, -2000));
      await tester.pumpAndSettle();
      expect(e.row('Other 0-0'), findsNothing);
      await e.sources();
      await e.tap(find.text('MusicBrainz').last);
      expect(e.row('Other 0-0'), findsOneWidget);
    });

    testWidgets('$shell: a result is a button to a screen reader', (
      tester,
    ) async {
      final e = await _env(tester, width: width, installed: ['itunes']);
      await e.open();
      await e.look();
      await e.answer('itunes');
      expect(
        tester.getSemantics(e.row('1989')),
        isSemantics(isButton: true, hasTapAction: true),
      );
    });

    testWidgets('$shell: copying the file path says so', (tester) async {
      final e = await _env(tester, width: width);
      await e.open();
      await e.tap(find.byIcon(KIcons.copy));
      expect(tester.takeException(), isNull);
      expect(find.text('Path copied').hitTestable(), findsOneWidget);
    });

    testWidgets('$shell: every source offline is one card, and Try again '
        'asks all', (tester) async {
      final e = await _env(tester, width: width);
      await e.open();
      await e.look();
      await e.answer('itunes', _offline);
      await e.answer('mb', _offline);
      expect(find.text('No network connection.'), findsOneWidget);
      await tester.pump(songLookupGap);
      await e.tap(find.text('Try again'));
      await tester.pump(songLookupGap);
      await e.io();
      expect(e.runner.asked, ['itunes', 'mb', 'itunes', 'mb']);
    });

    for (final (what, outcome, line, retry)
        in <(String, RunOutcome, String, bool)>[
          ('busy', RunPaused(DateTime(2030)), 'iTunes is busy', true),
          (
            'failing',
            const RunFailed(RunFailReason.memory),
            'iTunes ran into an error.',
            true,
          ),
          ('offline', _offline, "Can't connect to iTunes.", true),
          (
            'removed',
            const RunUnavailable(RunUnavailableReason.notInstalled),
            'The iTunes plugin was removed.',
            false,
          ),
          (
            'updated',
            const RunCancelled(RunCancelReason.pluginChanged),
            'The iTunes plugin was just updated. You can search again.',
            true,
          ),
          (
            'refused by the app',
            const RunBusy(),
            'Hilody is running many other plugins. Try again in a moment.',
            true,
          ),
        ]) {
      testWidgets('$shell: a $what source is a line under the rows', (
        tester,
      ) async {
        final e = await _env(tester, width: width);
        await e.open();
        await e.look();
        await e.answer('itunes', outcome);
        await e.answer('mb');
        expect(e.row('1989'), findsOneWidget);
        final said = find.textContaining(line, findRichText: true);
        expect(said, findsOneWidget);
        expect(
          tester.getTopLeft(said).dy,
          greaterThan(tester.getTopLeft(e.row('1989')).dy),
        );
        expect(
          find.widgetWithText(KErrorAction, 'Try again'),
          retry ? findsOneWidget : findsNothing,
        );
        if (!retry) return;
        await tester.pump(songLookupGap);
        await e.tap(find.text('Try again'));
        await tester.pump(songLookupGap);
        await e.io();
        expect(e.runner.asked, ['itunes', 'mb', 'itunes']);
      });
    }

    testWidgets('$shell: with every source off nothing is sent', (
      tester,
    ) async {
      final e = await _env(tester, width: width, off: {'itunes', 'mb'});
      await e.open();
      await e.look();
      await tester.pump(const Duration(seconds: 10));
      expect(e.runner.requests, isEmpty);
      expect(find.textContaining('Every source is off.'), findsOneWidget);
      await e.sources();
      await e.tap(find.text('Search').first);
      expect(e.runner.asked, ['itunes']);
    });

    testWidgets('$shell: without a title nothing is sent', (tester) async {
      final e = await _env(tester, width: width);
      await e.open();
      await e.type(.title, ' ');
      await e.look();
      expect(find.text('Enter a title to search.'), findsOneWidget);
      expect(e.runner.requests, isEmpty);
    });

    for (final (how, close) in <(String, Future<void> Function(_Env))>[
      ('Close', (e) => e.tap(find.text('Close'))),
      (
        'Esc',
        (e) async {
          await e.tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await e.io();
        },
      ),
      (
        'Back',
        (e) async {
          await e.tester.binding.handlePopRoute();
          await e.io();
        },
      ),
      (
        'the scrim',
        (e) async {
          await e.tester.tapAt(const Offset(4, 4));
          await e.io();
        },
      ),
    ]) {
      testWidgets('$shell: $how closes the sheet and sends nothing more', (
        tester,
      ) async {
        final e = await _env(
          tester,
          width: width,
          installed: ['itunes', 'mb', 'kugou', 'bugs'],
        );
        await e.open();
        await e.look();
        expect(e.runner.asked, ['itunes', 'mb', 'kugou']);
        await close(e);
        expect(e.sheet, findsNothing);
        expect(e.button, findsOneWidget);
        expect(e.runner.cancels.values.map((c) => c.isCancelled), [
          true,
          true,
          true,
        ]);
        await e.answer('itunes');
        await tester.pump(const Duration(seconds: 10));
        expect(e.runner.requests, hasLength(3));
        expect(e.field(.album), '');
      });
    }

    testWidgets('$shell: 300 rows are built as they come into view', (
      tester,
    ) async {
      final covers = FakeRemoteCovers(answer: const RemoteCoverNone());
      final e = await _env(tester, covers: covers, width: width);
      await e.open();
      await e.look();
      await e.answer(
        'itunes',
        _ok([
          for (var i = 0; i < 20; i++)
            _candidate(
              id: '$i',
              title: 'Shake It Off',
              releases: [
                for (var j = 0; j < 5; j++)
                  {
                    ..._release('Album $i-$j'),
                    'artworkUrl': 'https://img.example/$i-$j.jpg',
                  },
              ],
            ),
        ]),
      );
      await e.answer(
        'mb',
        _ok([
          for (var i = 0; i < 40; i++)
            _candidate(
              id: '$i',
              releases: [for (var j = 0; j < 5; j++) _release('Other $i-$j')],
            ),
        ]),
      );
      expect(find.textContaining('track 6/13').evaluate().length, lessThan(40));
      // A picture is asked for only once its row is built.
      expect(covers.loads.length, inInclusiveRange(1, 39));
      expect(tester.takeException(), isNull);
    });

    testWidgets('$shell: a row shows its picture; without one, or when it '
        'fails, the source icon alone', (tester) async {
      final covers = FakeRemoteCovers();
      final e = await _env(tester, width: width, covers: covers);
      await e.open();
      await e.look();
      await e.answer(
        'itunes',
        _ok([
          _candidate(
            releases: [
              {..._release('Has'), 'artworkUrl': 'https://img.example/h.jpg'},
              {..._release('Fails'), 'artworkUrl': 'https://img.example/f.jpg'},
              {
                ..._release('Broken'),
                'artworkUrl': 'https://img.example/b.jpg',
              },
              _release('None'),
            ],
          ),
        ]),
      );
      await e.answer('mb', _ok([]));
      // The link is the cache item, and the row waits its turn.
      expect(
        [for (final l in covers.loads) (l.ref.itemId, l.urgent)],
        [
          ('https://img.example/h.jpg', false),
          ('https://img.example/f.jpg', false),
          ('https://img.example/b.jpg', false),
        ],
      );
      Finder inRow(String album, Type type) => find.descendant(
        of: find.ancestor(of: e.row(album), matching: find.byType(InkWell)),
        matching: find.byType(type),
      );
      RemoteCoverFiles files(String path) =>
          RemoteCoverFiles(thumbPath: path, fullPath: path);
      covers.loads[1].complete(const RemoteCoverNone());
      covers.loads[0].complete(files('test/support/missing-but-unread.jpg'));
      await tester.pump();
      await tester.pump();
      expect(inRow('Has', KCover), findsOneWidget);
      // The corner icon is the small one.
      expect(tester.getSize(inRow('Has', KSourceAvatar)).width, 18);
      for (final album in ['Fails', 'None']) {
        expect(inRow(album, KCover), findsNothing);
        expect(inRow(album, KSourceAvatar), findsOneWidget);
        expect(tester.getSize(inRow(album, KSourceAvatar)).width, 32);
        expect(tester.getSize(inRow(album, SongSourceCover)).width, 56);
      }
      // A file that does not decode leaves the icon alone too.
      covers.loads[2].complete(files('no/such/file.jpg'));
      await tester.pump();
      await e.io();
      expect(inRow('Broken', KCover), findsNothing);
      expect(inRow('Broken', KSourceAvatar), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('$shell: 200 % text and a very long name do not overflow', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final long = 'Shake It Off ' * 20;
      final e = await _env(
        tester,
        width: width == _mobile ? 360 : width,
        height: 800,
        fields: TagFields(title: long, artists: const ['Taylor Swift']),
      );
      await e.open();
      expect(tester.takeException(), isNull);
      await e.look();
      await e.answer('itunes', _ok([_candidate(title: long)]));
      await e.answer('mb', const RunFailed(RunFailReason.memory));
      expect(tester.takeException(), isNull);
      await e.sources();
      expect(tester.takeException(), isNull);
      await tester.binding.handlePopRoute();
      await e.io();
      await e.tap(e.row('1989'));
      expect(find.text('Undo').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a row is title, album, then length, year, track and artist', (
    tester,
  ) async {
    final e = await _env(tester, height: 2000, installed: ['itunes']);
    await e.open();
    await e.look();
    await e.answer(
      'itunes',
      _ok([
        _candidate(releases: [_release('Same')]),
        _candidate(id: '2', durationMs: 216000, releases: [_release('Near')]),
        _candidate(id: '3', durationMs: 235000, releases: [_release('Far')]),
        _candidate(
          id: '4',
          releases: [
            {..._release('Undated'), 'date': null},
          ],
        ),
        {
          ..._candidate(id: '5', releases: [_release('Untimed')]),
          'durationMs': null,
        },
        _candidate(id: '6', title: 'Shake It Off Again', releases: []),
      ]),
    );
    Finder inRow(String album, Finder what) =>
        find.descendant(of: _rowOf(find.text(album)), matching: what);
    const tail = ' · 2014 · track 6/13 · Taylor Swift';
    expect(inRow('Same', _line('3:39 \uFFFC$tail')), findsOneWidget);
    expect(inRow('Same', find.text('±0 s')), findsOneWidget);
    expect(inRow('Near', _line('3:36 \uFFFC$tail')), findsOneWidget);
    expect(inRow('Near', find.text('−3 s')), findsOneWidget);
    // The size of the text around it.
    expect(
      tester
          .renderObject<RenderParagraph>(
            find.descendant(
              of: find.text('−3 s'),
              matching: find.byType(RichText),
            ),
          )
          .text
          .style!
          .fontSize,
      Theme.of(tester.element(find.text('−3 s'))).textTheme.bodySmall!.fontSize,
    );
    expect(inRow('Far', find.text('+16 s')), findsOneWidget);
    final far = find.text('+16 s');
    final scheme = Theme.of(tester.element(far)).colorScheme;
    expect(tester.widget<Text>(far).style!.color, scheme.error);
    expect(
      tester.widget<Text>(find.text('−3 s')).style!.color,
      scheme.onSurfaceVariant,
    );
    expect(
      inRow('Undated', _line('3:39 \uFFFC · track 6/13 · Taylor Swift')),
      findsOneWidget,
    );
    expect(
      inRow('Untimed', _line('2014 · track 6/13 · Taylor Swift')),
      findsOneWidget,
    );
    // No release: the title, then the details.
    final bare = _rowOf(find.text('Shake It Off Again'));
    expect(
      find.descendant(of: bare, matching: _line('3:39 \uFFFC · Taylor Swift')),
      findsOneWidget,
    );
    final title = inRow('Same', find.text('Shake It Off'));
    final album = tester.getTopLeft(find.text('Same')).dy;
    expect(tester.getTopLeft(title).dy, lessThan(album));
    expect(
      tester.getTopLeft(inRow('Same', _line('3:39 \uFFFC$tail'))).dy,
      greaterThan(album),
    );
  });

  testWidgets('a screen reader hears the difference as a sentence, and a tap '
      'on it fills', (tester) async {
    final e = await _env(tester, installed: ['itunes']);
    await e.open();
    await e.look();
    await e.answer('itunes', _ok([_candidate(durationMs: 216000)]));
    expect(tester.getSemantics(e.row('1989')).tooltip, isEmpty);
    final spoken = tester.getSemantics(e.row('1989')).label;
    for (final part in [
      'iTunes',
      'Shake It Off',
      '1989',
      'Taylor Swift',
      '3:36',
      '3 s shorter than the song',
    ]) {
      expect(spoken, contains(part));
    }
    expect(spoken, isNot(contains('−3 s')));
    await e.tap(find.text('−3 s'));
    expect(e.sheet, findsNothing);
    expect(e.field(.album), '1989');
  });

  // 1.2999999: what Android 14 gives for its 130 % step.
  for (final scale in [1.0, 1.2999999, 1.3, 2.0]) {
    testWidgets('a long album takes two lines; the details are cut only below '
        '130 % ($scale)', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final album = ('The Very Long Album ' * 12).trim();
      final artist = ('A Very Long Artist Name ' * 6).trim();
      final e = await _env(tester, width: 360, installed: ['itunes']);
      await e.open();
      await e.look();
      await e.answer(
        'itunes',
        _ok([
          {
            ..._candidate(releases: [_release(album)]),
            'artists': ['Taylor Swift', artist],
          },
        ]),
      );
      final albumText = tester.renderObject<RenderParagraph>(
        find.descendant(of: find.text(album), matching: find.byType(RichText)),
      );
      expect(albumText.maxLines, 2);
      expect(albumText.didExceedMaxLines, isTrue);
      final details = tester.renderObject<RenderParagraph>(
        find.byWidgetPredicate(
          (w) =>
              w is RichText && w.text.toPlainText().startsWith('3:39 \uFFFC'),
        ),
      );
      expect(details.maxLines, scale < 1.2 ? 1 : null);
      expect(details.didExceedMaxLines, scale < 1.2);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the next source of a row is asked only when the picture before '
      'it cannot be had', (tester) async {
    final covers = FakeRemoteCovers();
    final e = await _env(tester, covers: covers);
    const albums = ['Gone', 'Has', 'Bad', 'Neither', 'Later'];
    await e.open();
    await e.look();
    await e.answer('itunes', _linked('a', albums));
    await e.answer('mb', _linked('b', albums));
    expect(_asked(covers), [for (final a in albums) 'a-$a']);

    final picture = _picture();
    const none = RemoteCoverNone();
    covers.loads[0].complete(none);
    covers.loads[1].complete(picture);
    covers.loads[2].complete(
      const RemoteCoverFiles(thumbPath: 'no/file', fullPath: 'no/file'),
    );
    covers.loads[3].complete(none);
    // A miss that may pass keeps its link.
    covers.loads[4].complete(
      RemoteCoverNone(retryAt: DateTime.now().add(const Duration(hours: 1))),
    );
    await e.io();
    await e.io();
    expect(
      _asked(covers).skip(5),
      unorderedEquals(['b-Gone', 'b-Bad', 'b-Neither']),
    );
    for (final l in covers.loads.skip(5)) {
      l.complete(l.ref.itemId.endsWith('Neither.jpg') ? none : picture);
    }
    await e.io();
    for (final album in ['Gone', 'Has', 'Bad']) {
      expect(_inRow(e, album, KCover), findsOneWidget, reason: album);
    }
    expect(_inRow(e, 'Neither', KCover), findsNothing);
    expect(_inRow(e, 'Neither', KSourceAvatar), findsOneWidget);
    expect(_inRow(e, 'Later', KCover), findsNothing);
    // At its time the same link is asked again, not the next source's.
    await tester.pump(const Duration(hours: 1, seconds: 1));
    expect(_asked(covers).skip(8), ['a-Later']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a source that answers late does not change the picture shown', (
    tester,
  ) async {
    final covers = FakeRemoteCovers();
    final e = await _env(
      tester,
      covers: covers,
      installed: const ['itunes', 'mb', 'zz'],
    );
    await e.open();
    await e.look();
    await e.answer(
      'itunes',
      _ok([
        _candidate(releases: [_release('Has')]),
      ]),
    );
    await e.answer('zz', _linked('z', ['Has']));
    await tester.pump(const Duration(seconds: 5));
    await e.io();
    covers.loads.single.complete(_picture());
    await e.io();
    expect(_inRow(e, 'Has', KCover), findsOneWidget);

    // Before 'zz' in the user's order, so it goes before it in the row.
    await e.answer('mb', _linked('m', ['Has']));
    expect(_asked(covers), ['z-Has']);
    expect(_inRow(e, 'Has', KCover), findsOneWidget);
  });

  testWidgets('a result with a picture is a button, not an image', (
    tester,
  ) async {
    final covers = FakeRemoteCovers(answer: _picture());
    final e = await _env(tester, covers: covers, installed: ['itunes']);
    await e.open();
    await e.look();
    await e.answer('itunes', _linked('a', ['Has']));
    // The file is read and decoded outside the fake clock.
    RawImage raw() => tester.widget(_inRow(e, 'Has', RawImage));
    await pumpUntil(tester, () => raw().image != null, what: 'picture');
    await e.io();
    expect(
      tester.getSemantics(e.row('Has')),
      isSemantics(isButton: true, isImage: false),
    );
  });

  testWidgets('mobile: on its side the header scrolls with the rows', (
    tester,
  ) async {
    final e = await _env(tester, width: 800, height: 390);
    await e.open();
    expect(tester.takeException(), isNull);
    await e.look();
    await e.answer(
      'itunes',
      _ok([
        _candidate(releases: [for (var i = 0; i < 5; i++) _release('A $i')]),
      ]),
    );
    await e.answer('mb', _ok([]));
    expect(tester.takeException(), isNull);
    final title = tester.getTopLeft(e.sheet).dy;
    await tester.drag(e.row('A 0'), const Offset(0, -200));
    await e.io();
    // The title went with the rows: gone, or higher up.
    expect(
      e.sheet.evaluate().isEmpty || tester.getTopLeft(e.sheet).dy < title,
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('mobile: dragging the sheet down closes it', (tester) async {
    final e = await _env(tester);
    await e.open();
    await e.look();
    await tester.drag(e.sheet, const Offset(0, 700));
    await e.io();
    expect(e.sheet, findsNothing);
    expect(e.runner.cancels.values.every((c) => c.isCancelled), isTrue);
  });

  testWidgets('no button for several songs or without a source', (
    tester,
  ) async {
    final e = await _env(tester, installed: const []);
    await e.open();
    expect(e.button, findsNothing);
    final second = await _add(tester, e.h, 'two.mp3', _bare);
    e.plugins.add([_plugin('itunes')]);
    await e.io();
    expect(e.button, findsOneWidget);
    await tester.binding.handlePopRoute();
    await e.io();
    unawaited(
      openTagEditor(
        e.h.router.routerDelegate.navigatorKey.currentContext!,
        trackIds: [TrackId(e.id), TrackId(second)],
      ),
    );
    await e.io();
    expect(e.button, findsNothing);
  });

  testWidgets('closing the screen takes its Undo with it', (tester) async {
    final e = await _env(tester);
    await e.open();
    await e.look();
    await e.answer('itunes');
    await e.answer('mb', _ok([]));
    await e.tap(e.row('1989'));
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await e.io();
    expect(find.text('Undo'), findsNothing);
  });

  testWidgets('settings: the sources in order, each with its switch', (
    tester,
  ) async {
    final store = MemorySettingsStore();
    final plugins = StreamController<List<PluginRow>>.broadcast();
    addTearDown(() => unawaited(plugins.close()));
    await pumpLibrary(
      tester,
      settings: store,
      header: (page) => Overlay.wrap(
        child: const Material(
          child: SingleChildScrollView(child: SongSourcesSection()),
        ),
      ),
      overrides: [
        pluginRowsProvider.overrideWithValue(_Rows()),
        pluginIconProvider.overrideWith((ref, id) async => null),
        installedPluginsProvider.overrideWith((ref) async* {
          yield [_plugin('itunes'), _plugin('mb')];
          yield* plugins.stream;
        }),
      ],
    );
    await settleIo(tester);
    expect(find.text('Song info sources'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('iTunes')).dy,
      lessThan(tester.getTopLeft(find.text('MusicBrainz')).dy),
    );
    await tester.tap(find.text('iTunes'));
    await settleIo(tester);
    expect(store.read('library.song_sources'), [
      {'id': 'itunes', 'on': false},
      {'id': 'mb', 'on': true},
    ]);
    tester
        .widget<ReorderableToggleList<String>>(
          find.byType(ReorderableToggleList<String>),
        )
        .onReorder(0, 1);
    await settleIo(tester);
    expect(
      tester.getTopLeft(find.text('MusicBrainz')).dy,
      lessThan(tester.getTopLeft(find.text('iTunes')).dy),
    );
    plugins.add([]);
    await settleIo(tester);
    expect(find.text('Song info sources'), findsNothing);
  });
}
