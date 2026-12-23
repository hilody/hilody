import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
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
import 'package:hilody/src/library/ui/edit/song_lookup_compare.dart';
import 'package:hilody/src/library/ui/edit/song_lookup_sheet.dart';
import 'package:hilody/src/library/ui/edit/tag_editor.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/plugins/data/run/plugin_runner.dart';
import 'package:hilody/src/plugins/data/store/plugin_rows.dart';
import 'package:hilody/src/plugins/domain/package/manifest_parser.dart';
import 'package:hilody/src/plugins/domain/package/plugin_manifest.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';
import 'package:hilody/src/plugins/domain/run/run_request.dart';
import 'package:hilody/src/plugins/state/plugin_run_provider.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody/src/screens/settings/ui/library/organise_block.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../database/support/test_db.dart';
import '../../../support/async_settle.dart';
import '../../../support/memory_settings_store.dart';
import '../support/library_harness.dart';

const _mobile = 412.0;
const _desktop = 1440.0;

class _Runner implements PluginRunner {
  final requests = <PluginRunRequest>[];
  final cancels = <RunCancel>[];
  final _answers = <Completer<RunOutcome>>[];

  Map<String, Object?> get input => (requests.last.input! as Map).cast();

  @override
  Future<RunOutcome> run(PluginRunRequest request, {RunCancel? cancel}) {
    requests.add(request);
    cancels.add(cancel!);
    _answers.add(Completer());
    return _answers.last.future;
  }

  void answer(RunOutcome outcome) => _answers.last.complete(outcome);

  void answerFirst(RunOutcome outcome) => _answers.first.complete(outcome);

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

class _FailingStore extends MemorySettingsStore {
  @override
  Future<void> write(String key, Object? value) async {
    if (key == 'library.song_lookup') throw StateError('disk full');
    await super.write(key, value);
  }
}

PluginRow _plugin({int updatedAt = 1}) => PluginRow(
  installId: 'mb',
  kind: 'metadata',
  name: 'MusicBrainz',
  version: 1,
  apiVersion: 1,
  manifestJson: jsonEncode({
    'metadata': {
      'apiVersion': 1,
      'type': 'metadata',
      'name': 'MusicBrainz',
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

const _release = {
  'album': '1989',
  'albumArtists': ['Taylor Swift'],
  'date': '2014-10-27',
  'trackNo': 6,
  'trackTotal': 13,
};

Map<String, Object?> _candidate({
  String id = '1',
  String title = 'Shake It Off',
  List<String> artists = const ['Taylor Swift'],
  int durationMs = 219000,
  String? version,
  List<Map<String, Object?>> releases = const [_release],
}) => {
  'id': id,
  'title': title,
  'artists': artists,
  'durationMs': durationMs,
  'version': ?version,
  'releases': releases,
};

RunOk _ok(List<Map<String, Object?>> candidates) =>
    RunOk(jsonEncode(candidates));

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
  _Env(this.tester, this.h, this.runner, this.plugins, this.saved);

  final WidgetTester tester;
  final LibraryHarness h;
  final _Runner runner;
  final StreamController<List<PluginRow>> plugins;

  /// The operations of every save.
  final List<List<TrackEditOp>> saved;
  late int id;

  bool get enabled => h.container.read(songLookupEnabledProvider);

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

  Finder get button => find.widgetWithText(FilledButton, 'Find info online');

  Future<void> openSheet() async {
    await tester.ensureVisible(button);
    await tester.tap(button);
    await io();
  }

  Finder filled(String label) => find.widgetWithText(FilledButton, label);

  bool can(String label) =>
      tester.widget<FilledButton>(filled(label)).onPressed != null;

  Future<void> tap(Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await io();
  }

  Future<void> answer(RunOutcome outcome) async {
    runner.answer(outcome);
    await io();
  }

  /// Presses Search and answers; the gap between runs passes first.
  Future<void> search(RunOutcome outcome, {String button = 'Search'}) async {
    await tap(filled(button));
    await tester.pump(songLookupGap);
    await answer(outcome);
  }

  /// Opens a result of the list.
  Future<void> result([String title = 'Shake It Off']) => tap(
    find
        .descendant(
          of: find.byType(SongResultList),
          matching: find.textContaining(title),
        )
        .first,
  );

  Finder row(String label) => find.ancestor(
    of: find.text(label),
    matching: find.byWidgetPredicate(
      (w) =>
          w is Semantics &&
          w.properties.checked != null &&
          w.properties.label != null,
    ),
  );

  bool checked(String label) =>
      tester.widget<Semantics>(row(label).first).properties.checked!;

  String said(String label) =>
      tester.widget<Semantics>(row(label).first).properties.label!;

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

  Finder query(String label) => find.widgetWithText(TextField, label).last;
}

Future<_Env> _env(
  WidgetTester tester, {
  double width = _mobile,
  double height = 915,
  TagFields fields = _bare,
  String path = 'shake it off.mp3',
  bool enabled = true,
  bool plugin = true,
  MemorySettingsStore? settings,
}) async {
  final runner = _Runner();
  final plugins = StreamController<List<PluginRow>>.broadcast();
  addTearDown(() => unawaited(plugins.close()));
  final saved = <List<TrackEditOp>>[];
  var installed = plugin ? [_plugin()] : <PluginRow>[];
  plugins.stream.listen((rows) => installed = rows);
  late LibraryHarness h;
  h = await pumpLibrary(
    tester,
    width: width,
    height: height,
    settings: settings,
    rootScaffold: false,
    overrides: [
      pluginRunnerProvider.overrideWithValue(runner),
      pluginRowsProvider.overrideWithValue(_Rows()),
      installedPluginsProvider.overrideWith((ref) async* {
        yield installed;
        yield* plugins.stream;
      }),
      songLookupPacerProvider.overrideWithValue(
        SongLookupPacer(now: tester.binding.clock.now),
      ),
      trackEditsServiceProvider.overrideWith(
        (ref) => _Recording(
          saved,
          TrackEditsService(
            db: h.db,
            rebuilderOf: (_) =>
                TagTrackRebuilder(() => LibraryReadRules.defaults),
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
  if (enabled && settings == null) {
    await h.container.read(songLookupEnabledProvider.notifier).set(true);
  }
  final env = _Env(tester, h, runner, plugins, saved);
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

/// Opens the sheet and compares the one candidate of [candidates].
Future<void> _toCompare(
  _Env e, [
  List<Map<String, Object?>>? candidates,
]) async {
  await e.open();
  await e.openSheet();
  await e.search(_ok(candidates ?? [_candidate()]));
  await e.result();
}

void main() {
  for (final width in [_mobile, _desktop]) {
    final shell = width == _mobile ? 'mobile' : 'desktop';

    testWidgets('$shell: opening sends nothing; Search sends the two fields', (
      tester,
    ) async {
      final e = await _env(
        tester,
        width: width,
        fields: const TagFields(
          title: 'Shake It Off (feat. Someone)',
          artists: ['Taylor Swift', 'Someone'],
        ),
      );
      await e.open();
      await e.openSheet();
      await tester.pump(const Duration(seconds: 10));
      expect(e.runner.requests, isEmpty);
      expect(
        find.text(
          'Searches MusicBrainz (musicbrainz.org). Only the two fields above '
          'are sent, when you press Search.',
        ),
        findsOneWidget,
      );
      await e.search(_ok([_candidate()]));
      expect(e.runner.input, {
        'title': 'Shake It Off',
        'artist': 'Taylor Swift',
      });
      expect(find.text('1 result from MusicBrainz'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('$shell: every Back goes one step, never out of the editor', (
      tester,
    ) async {
      final e = await _env(tester, width: width);
      await _toCompare(e, [
        _candidate(
          releases: [
            _release,
            {'album': 'Now 52', 'compilation': true},
          ],
        ),
      ]);
      final ways = <Future<void> Function()>[
        () => e.tap(find.byIcon(KIcons.back).last),
        () => e.tap(find.widgetWithText(TextButton, 'Cancel').hitTestable()),
        () async {
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await e.io();
        },
        () async {
          await tester.binding.handlePopRoute();
          await e.io();
        },
        () async {
          await tester.tapAt(const Offset(4, 4));
          await e.io();
        },
      ];
      for (final (i, back) in ways.indexed) {
        await e.tap(find.text('Choose album (2)'));
        expect(find.text('Choose album'), findsOneWidget, reason: '$i');
        await back();
        expect(
          find.text('Choose what to fill in'),
          findsOneWidget,
          reason: '$i',
        );
        await back();
        expect(find.text('Find song info'), findsOneWidget, reason: '$i');
        // The results are still there: nothing is asked again.
        expect(find.text('1 result from MusicBrainz'), findsOneWidget);
        // At the first step the Cancel and Back of the steps are gone.
        if (i < 2) {
          await e.tap(find.widgetWithText(TextButton, 'Close'));
        } else {
          await back();
        }
        expect(find.text('Find song info'), findsNothing, reason: '$i');
        expect(find.text('Edit song info'), findsOneWidget, reason: '$i');
        await e.openSheet();
        await e.search(
          _ok([
            _candidate(
              releases: [
                _release,
                {'album': 'Now 52', 'compilation': true},
              ],
            ),
          ]),
        );
        await e.result();
      }
      expect(e.runner.requests, hasLength(ways.length + 1));
    });

    testWidgets('$shell: long text at 200 % does not overflow', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final long = 'A very long name ' * 5;
      final e = await _env(
        tester,
        width: width,
        height: width == _mobile ? 915 : 900,
        fields: TagFields(title: long, artists: [long], album: long),
      );
      await e.open();
      await e.openSheet();
      expect(tester.takeException(), isNull);
      await e.search(
        _ok([
          _candidate(
            title: long,
            artists: [long],
            releases: [
              {
                'album': '$long deluxe',
                'albumArtists': [long],
                'trackNo': 1,
              },
            ],
          ),
        ]),
      );
      expect(tester.takeException(), isNull);
      await e.result('A very long name');
      expect(tester.takeException(), isNull);
      await e.tap(find.text('Choose album (1)'));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('no button without a plugin or for several songs', (
    tester,
  ) async {
    final e = await _env(tester, plugin: false);
    await e.open();
    expect(e.button, findsNothing);
    Navigator.of(tester.element(find.text('Edit song info'))).pop();
    await e.io();
    e.plugins.add([_plugin()]);
    final other = await _add(tester, e.h, 'b.mp3', _mix);
    unawaited(
      openTagEditor(
        e.h.router.routerDelegate.navigatorKey.currentContext!,
        trackIds: [TrackId(e.id), TrackId(other)],
      ),
    );
    await e.io();
    expect(find.text('Edit 2 songs'), findsOneWidget);
    expect(e.button, findsNothing);
  });

  testWidgets('off: consent, Enter sends nothing, the button turns it on', (
    tester,
  ) async {
    final e = await _env(tester, enabled: false);
    await e.open();
    await e.openSheet();
    expect(
      find.textContaining(
        'Hilody will send the title and artist in the two fields below to '
        'MusicBrainz (musicbrainz.org)',
      ),
      findsOneWidget,
    );
    await tester.showKeyboard(e.query('Title'));
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await e.io();
    expect(e.runner.requests, isEmpty);
    expect(e.enabled, isFalse);
    await e.tap(e.filled('Turn on and search'));
    expect(e.enabled, isTrue);
    await tester.pump(songLookupGap);
    expect(e.runner.requests, hasLength(1));
    await e.answer(const RunOk('[]'));
  });

  for (final width in [_mobile, _desktop]) {
    testWidgets('a setting that cannot be written still searches and says so '
        '($width)', (tester) async {
      final e = await _env(
        tester,
        width: width,
        enabled: false,
        settings: _FailingStore(),
      );
      await e.open();
      await e.openSheet();
      await e.tap(e.filled('Turn on and search'));
      await tester.pump(songLookupGap);
      expect(e.runner.requests, hasLength(1));
      // Over the sheet, not under it.
      expect(
        find.textContaining("Couldn't save").hitTestable(),
        findsOneWidget,
      );
      await e.answer(const RunOk('[]'));
    });
  }

  testWidgets('Enter searches only while the button can be pressed', (
    tester,
  ) async {
    final e = await _env(tester);
    await e.open();
    await e.openSheet();
    Future<void> enter() async {
      await tester.showKeyboard(e.query('Title'));
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await e.io();
      await tester.pump(songLookupGap);
    }

    await tester.enterText(e.query('Title'), '  ');
    await tester.pump();
    expect(find.text('Enter a title to search.'), findsOneWidget);
    expect(e.can('Search'), isFalse);
    await enter();
    expect(e.runner.requests, isEmpty);
    await tester.enterText(e.query('Title'), 'x' * 400);
    await tester.pump();
    expect(
      tester.widget<TextField>(e.query('Title')).controller!.text,
      hasLength(300),
    );
    await enter();
    expect(e.runner.requests, hasLength(1));
    expect(e.can('Search'), isFalse);
    await enter();
    expect(e.runner.requests, hasLength(1));
    await e.answer(const RunOk('[]'));
  });

  testWidgets('a slow run says why; closing cancels and drops the answer', (
    tester,
  ) async {
    final e = await _env(tester);
    await e.open();
    await e.openSheet();
    await e.tap(e.filled('Search'));
    expect(find.text('Searching MusicBrainz…'), findsOneWidget);
    expect(find.textContaining('The server may be busy'), findsNothing);
    await tester.pump(songLookupSlowAfter);
    expect(find.textContaining('The server may be busy'), findsOneWidget);
    await e.tap(find.widgetWithText(TextButton, 'Close'));
    expect(e.runner.cancels.single.isCancelled, isTrue);
    await e.answer(_ok([_candidate()]));
    expect(find.text('Find song info'), findsNothing);
    expect(e.field(TrackEditField.title), 'shake it off');
    expect(tester.takeException(), isNull);
  });

  testWidgets('turning the setting off while searching shows the off state', (
    tester,
  ) async {
    final e = await _env(tester);
    await e.open();
    await e.openSheet();
    await e.tap(e.filled('Search'));
    await e.h.container.read(songLookupEnabledProvider.notifier).set(false);
    await e.io();
    expect(e.filled('Turn on and search'), findsOneWidget);
    expect(find.text('Searching MusicBrainz…'), findsNothing);
    expect(e.runner.cancels.single.isCancelled, isTrue);
  });

  testWidgets('turned off and on again: nothing found is left', (tester) async {
    final e = await _env(tester);
    await _toCompare(e);
    final setting = e.h.container.read(songLookupEnabledProvider.notifier);
    await setting.set(false);
    await e.io();
    expect(find.text('Find song info'), findsOneWidget);
    expect(e.filled('Turn on and search'), findsOneWidget);
    await setting.set(true);
    await e.io();
    expect(find.text('Match'), findsNothing);
  });

  testWidgets('with the keyboard up the fields scroll and keep focus', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(_mobile, 915);
    addTearDown(tester.view.reset);
    final keyboard = ValueNotifier(0.0);
    addTearDown(keyboard.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildHilodyTheme(brightness: Brightness.light),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: ValueListenableBuilder(
          valueListenable: keyboard,
          builder: (context, bottom, _) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(viewInsets: EdgeInsets.only(bottom: bottom)),
            child: const Material(
              child: SongLookupFrame(
                scrollKey: 'a',
                title: 'Find song info',
                top: TextField(),
                body: SizedBox(),
                actions: [],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(TextField));
    await tester.pump();
    final scrolled = find.ancestor(
      of: find.byType(TextField),
      matching: find.byType(SingleChildScrollView),
    );
    bool focused() => tester
        .widget<EditableText>(find.byType(EditableText))
        .focusNode
        .hasFocus;
    expect(scrolled, findsNothing);
    expect(focused(), isTrue);
    keyboard.value = 420;
    await tester.pump();
    expect(scrolled, findsOneWidget);
    expect(focused(), isTrue);
  });

  testWidgets('each failure says what it is', (tester) async {
    final e = await _env(tester);
    await e.open();
    await e.openSheet();
    const network = FetchFailureInfo(kind: FetchFailureKind.network);
    await e.search(const RunOk('[]', fetchFailure: network));
    expect(find.text("Can't connect to MusicBrainz."), findsOneWidget);
    expect(find.byIcon(KIcons.offlineNetwork), findsOneWidget);
    await e.search(const RunBusy(), button: 'Search');
    expect(find.textContaining('many other plugins'), findsOneWidget);
    // Try again is the button of the card.
    await e.tap(find.text('Try again'));
    await tester.pump(songLookupGap);
    await e.answer(const RunFailed(RunFailReason.memory));
    expect(find.text('MusicBrainz ran into an error.'), findsOneWidget);
    await e.search(const RunOk('[]'));
    expect(
      find.textContaining('This song was not found on MusicBrainz.'),
      findsOneWidget,
    );
    expect(find.textContaining('Use only'), findsNothing);
    await tester.enterText(e.query('Artist'), 'Mark Ronson & Bruno Mars');
    await tester.pump();
    await e.tap(find.text('Use only "Mark Ronson"'));
    expect(
      tester.widget<TextField>(e.query('Artist')).controller!.text,
      'Mark Ronson',
    );
    expect(e.runner.requests, hasLength(4));
  });

  testWidgets('a busy server counts down and reads the seconds once', (
    tester,
  ) async {
    final e = await _env(tester);
    await e.open();
    await e.openSheet();
    await e.tap(e.filled('Search'));
    e.runner.answer(
      const RunScriptError(
        RunErrorKind.rateLimited,
        'busy',
        retryAfter: Duration(seconds: 30),
      ),
    );
    await tester.pump();
    await tester.pump();
    const first = 'MusicBrainz is busy. Try again in 30 seconds.';
    expect(find.text(first), findsOneWidget);
    expect(e.can('Search'), isFalse);
    bool retryEnabled() =>
        tester
            .widget<ButtonStyleButton>(
              find.ancestor(
                of: find.text('Try again'),
                matching: find.bySubtype<ButtonStyleButton>(),
              ),
            )
            .onPressed !=
        null;
    expect(retryEnabled(), isFalse);
    await tester.pump(const Duration(seconds: 2));
    expect(find.textContaining('in 28 seconds'), findsOneWidget);
    final handle = tester.ensureSemantics();
    expect(find.bySemanticsLabel(RegExp('in 28 seconds')), findsNothing);
    expect(find.bySemanticsLabel(RegExp('in 30 seconds')), findsOneWidget);
    handle.dispose();
    await tester.pump(const Duration(seconds: 29));
    expect(
      find.text('MusicBrainz said it was busy. You can try again.'),
      findsOneWidget,
    );
    expect(retryEnabled(), isTrue);
    expect(e.can('Search'), isTrue);
  });

  testWidgets('closing while it counts leaves no timer', (tester) async {
    final e = await _env(tester);
    await e.open();
    await e.openSheet();
    await e.search(RunPaused(tester.binding.clock.now().add(Durations.long4)));
    await e.tap(find.widgetWithText(TextButton, 'Close'));
    expect(find.text('Find song info'), findsNothing);
    // The test fails on a pending timer by itself.
  });

  testWidgets('a removed or updated plugin is said, the sheet stays', (
    tester,
  ) async {
    final e = await _env(tester);
    await e.open();
    await e.openSheet();
    await e.search(_ok([_candidate()]));
    e.plugins.add([_plugin(updatedAt: 2)]);
    await e.io();
    expect(
      find.text(
        'The MusicBrainz plugin was just updated. You can search again.',
      ),
      findsOneWidget,
    );
    expect(find.text('Match'), findsNothing);
    await e.search(_ok([_candidate()]), button: 'Search');
    expect(find.text('Match'), findsOneWidget);
    await e.tap(e.filled('Search'));
    e.plugins.add(const []);
    await e.io();
    expect(find.text('The MusicBrainz plugin was removed.'), findsOneWidget);
    expect(e.filled('Search'), findsNothing);
    expect(find.byType(TextField).hitTestable(), findsNothing);
    expect(find.widgetWithText(TextButton, 'Close'), findsOneWidget);
    expect(e.runner.cancels.last.isCancelled, isTrue);
  });

  testWidgets('results stand under their level, with why', (tester) async {
    final e = await _env(
      tester,
      fields: const TagFields(
        title: 'Shake It Off',
        artists: ['Taylor Swift'],
        durationMs: 219000,
      ),
    );
    await e.open();
    await e.openSheet();
    await e.search(
      _ok([
        _candidate(
          releases: [
            _release,
            {'album': 'Other'},
          ],
        ),
        _candidate(id: '2', durationMs: 231000, version: 'live', releases: []),
        _candidate(id: '3', artists: ['Ryan Adams']),
      ]),
    );
    expect(find.text('3 results from MusicBrainz'), findsOneWidget);
    expect(find.text('Match'), findsOneWidget);
    expect(find.text('Possible match'), findsOneWidget);
    expect(find.text('Other results'), findsOneWidget);
    expect(
      find.text('3:39 · same length · 1989 and 1 other album'),
      findsOneWidget,
    );
    expect(find.text('3:51 · 12 seconds off · no album'), findsOneWidget);
    expect(find.text('live version'), findsOneWidget);
    expect(find.text('Shake It Off · live'), findsOneWidget);
    await e.tap(find.text('Shake It Off · live'));
    expect(
      find.text(
        'This result may be another version (live version). Hilody selects no '
        'field for you.',
      ),
      findsOneWidget,
    );
    expect(
      find.text('MusicBrainz has no album for this song.'),
      findsOneWidget,
    );
    expect(find.text('Fill'), findsOneWidget);
    expect(e.can('Fill'), isFalse);
  });

  testWidgets('an empty field is ticked, one cleared on purpose is not', (
    tester,
  ) async {
    final e = await _env(
      tester,
      fields: const TagFields(
        title: 'Shake It Off',
        artists: [],
        durationMs: 219000,
      ),
    );
    Future<void> compare() async {
      await e.openSheet();
      await tester.enterText(e.query('Artist'), 'Taylor Swift');
      await tester.pump();
      await e.search(_ok([_candidate()]));
      await e.result();
    }

    await e.open();
    await compare();
    expect(e.checked('Artist'), isTrue);
    expect(e.said('Artist'), 'Artist: empty, changes to Taylor Swift');
    expect(find.text('1 field already matches'), findsOneWidget);
  });

  testWidgets('a field cleared on purpose is not ticked', (tester) async {
    final e = await _env(
      tester,
      fields: const TagFields(
        title: 'Shake It Off',
        artists: ['Somebody'],
        durationMs: 219000,
      ),
    );
    await e.open();
    final artist = find.descendant(
      of: find.byKey(const ValueKey(TrackEditField.artist)),
      matching: find.byType(TextField),
      matchRoot: true,
    );
    await tester.enterText(artist, '');
    await tester.pump();
    await e.openSheet();
    await tester.enterText(e.query('Artist'), 'Taylor Swift');
    await tester.pump();
    await e.search(_ok([_candidate()]));
    await e.result();
    expect(e.checked('Artist'), isFalse);
  });

  testWidgets('another album: one tick, cleared fields shown, draft exact', (
    tester,
  ) async {
    final e = await _env(tester, fields: _mix);
    await _toCompare(e);
    expect(find.text('Album: “My Mix” → “1989”'), findsNothing);
    await e.tap(find.text('Choose album (1)'));
    await e.tap(find.text('1989'));
    expect(e.checked('Album and related fields'), isTrue);
    expect(
      e.said('Album and related fields'),
      'Album: My Mix, changes to 1989, with 4 related fields',
    );
    expect(find.text('Album: “My Mix” → “1989”'), findsOneWidget);
    expect(find.text('2/2 → (cleared)', findRichText: true), findsOneWidget);
    expect(find.text('3/20 → 6/13', findRichText: true), findsOneWidget);
    expect(find.textContaining('are cleared'), findsOneWidget);
    // Album, album artist, year, track and disc; the pairs count once.
    expect(e.filled('Fill 5 fields'), findsOneWidget);
    await e.tap(find.text('Album and related fields'));
    expect(e.checked('Album and related fields'), isFalse);
    expect(e.can('Fill'), isFalse);
    await e.tap(find.text('Album and related fields'));
    await e.tap(e.filled('Fill 5 fields'));
    expect(find.text('Find song info'), findsNothing);
    expect(e.field(TrackEditField.album), '1989');
    expect(e.field(TrackEditField.albumArtist), 'Taylor Swift');
    expect(e.field(TrackEditField.releaseDate), '2014-10-27');
    expect(e.field(TrackEditField.trackNo), '6');
    expect(e.field(TrackEditField.trackTotal), '13');
    expect(e.field(TrackEditField.discNo), '');
    expect(e.field(TrackEditField.discTotal), '');
    expect(e.field(TrackEditField.title), 'Shake It Off');
    expect(e.saved, isEmpty);
    await e.tap(e.filled('Save'));
    expect(e.saved, hasLength(1));
    expect(e.saved.single, hasLength(1));
  });

  testWidgets('Fill then Cancel writes nothing', (tester) async {
    final e = await _env(tester, width: _desktop);
    await _toCompare(e);
    expect(e.checked('Title'), isTrue);
    await e.tap(e.filled('Fill 1 field'));
    expect(e.field(TrackEditField.title), 'Shake It Off');
    await e.tap(find.widgetWithText(TextButton, 'Cancel').last);
    await e.tap(find.text('Discard'));
    expect(e.saved, isEmpty);
  });

  testWidgets('the song\'s own album: a tick per field', (tester) async {
    final e = await _env(
      tester,
      fields: const TagFields(
        durationMs: 219000,
        title: 'Shake It Off',
        artists: ['Taylor Swift'],
        album: '1989',
        albumArtists: ['Taylor Swift'],
      ),
    );
    await _toCompare(e);
    expect(find.text('Same album "1989"'), findsOneWidget);
    expect(e.checked('Year'), isFalse);
    expect(e.said('Track'), 'Track: empty, changes to 6 of 13');
    await e.tap(e.row('Year').first);
    expect(e.filled('Fill 1 field'), findsOneWidget);
    expect(find.text('Change album'), findsNothing);
  });

  testWidgets('a new artist warns when it may move the song', (tester) async {
    final e = await _env(
      tester,
      fields: const TagFields(
        durationMs: 219000,
        title: 'Shake It Off',
        artists: ['Somebody'],
        album: '1989',
      ),
    );
    await _toCompare(e);
    const warning =
        'This song has no album artist; changing Artist may change its album.';
    expect(find.text(warning), findsNothing);
    await e.tap(e.row('Artist').first);
    expect(find.text(warning), findsOneWidget);
  });

  testWidgets('nothing left to fill', (tester) async {
    final e = await _env(
      tester,
      fields: const TagFields(
        title: 'Shake It Off',
        artists: ['Taylor Swift'],
        album: '1989',
        albumArtists: ['Taylor Swift'],
        durationMs: 219000,
      ),
    );
    await _toCompare(e, [
      _candidate(
        releases: [
          {
            'album': '1989',
            'albumArtists': ['Taylor Swift'],
          },
        ],
      ),
    ]);
    expect(
      find.text('Everything already matches. Nothing to fill in.'),
      findsOneWidget,
    );
    expect(e.can('Fill'), isFalse);
  });

  testWidgets('an album of which there are several is still asked at Save', (
    tester,
  ) async {
    TagFields of(String title, String album, String id) => TagFields(
      title: title,
      artists: ['Taylor Swift'],
      albumArtists: ['Taylor Swift'],
      album: album,
      mbAlbumId: id,
      durationMs: 219000,
    );
    final e = await _env(tester, fields: of('Shake It Off', 'Other', 'm2'));
    await _add(tester, e.h, 'a.mp3', of('A', '1989', 'm1'));
    await _add(tester, e.h, 'c.mp3', of('C', '1989', 'm3'));
    await _toCompare(e, [
      _candidate(
        releases: [
          {
            'album': '1989',
            'albumArtists': ['Taylor Swift'],
          },
        ],
      ),
    ]);
    await e.tap(find.text('Choose album (1)'));
    await e.tap(find.text('1989').last);
    await e.tap(e.filled('Fill 1 field'));
    await e.tap(e.filled('Save'));
    expect(find.text('Choose an album'), findsOneWidget);
  });

  testWidgets('the button is off while saving', (tester) async {
    final e = await _env(tester);
    await e.open();
    final hold = Completer<void>();
    (e.h.container.read(trackEditsServiceProvider) as _Recording).hold = hold;
    await tester.enterText(
      find.descendant(
        of: find.byKey(const ValueKey(TrackEditField.title)),
        matching: find.byType(TextField),
        matchRoot: true,
      ),
      'Other',
    );
    await tester.pump();
    expect(tester.widget<FilledButton>(e.button).onPressed, isNotNull);
    await e.tap(e.filled('Save'));
    expect(tester.widget<FilledButton>(e.button).onPressed, isNull);
    hold.complete();
    await e.io();
  });

  testWidgets('dragging down does not skip the steps back', (tester) async {
    final e = await _env(tester);
    await _toCompare(e);
    await tester.drag(
      find.text('Choose what to fill in'),
      const Offset(0, 700),
    );
    await e.io();
    expect(find.text('Choose what to fill in'), findsOneWidget);
  });

  testWidgets('a title taken from the file name is said', (tester) async {
    final e = await _env(tester);
    await e.open();
    await e.openSheet();
    expect(
      find.textContaining('The title comes from the file name'),
      findsOneWidget,
    );
  });

  testWidgets('Settings shows the switch only with a plugin', (tester) async {
    final e = await _env(tester, plugin: false, enabled: false);
    unawaited(
      showKSheet<void>(
        e.h.router.routerDelegate.navigatorKey.currentContext!,
        builder: (_) => const SingleChildScrollView(child: OrganiseBlock()),
      ),
    );
    await e.io();
    expect(find.text('Find song info online'), findsNothing);
    e.plugins.add([_plugin()]);
    await e.io();
    expect(
      find.textContaining('Sends only the title and artist'),
      findsOneWidget,
    );
    await e.tap(find.text('Find song info online'));
    expect(e.enabled, isTrue);
    expect(e.runner.requests, isEmpty);
  });

  testWidgets('another release starts the album ticks over', (tester) async {
    final e = await _env(
      tester,
      fields: const TagFields(
        durationMs: 219000,
        title: 'Shake It Off',
        artists: ['Taylor Swift'],
        album: '1989',
        albumArtists: ['Taylor Swift'],
      ),
    );
    await _toCompare(e, [
      _candidate(
        releases: [
          _release,
          {..._release, 'date': '2015'},
        ],
      ),
    ]);
    Future<void> pick(int i) async {
      await e.tap(
        find.textContaining(RegExp('^(Change album|Choose album)')).first,
      );
      await e.tap(find.byType(SelectionRow).at(i));
    }

    await pick(0);
    await e.tap(e.row('Year').first);
    expect(e.checked('Year'), isTrue);
    await pick(1);
    expect(e.checked('Year'), isFalse);
    await pick(0);
    expect(e.checked('Year'), isFalse);
  });

  testWidgets('another release turns the group on again', (tester) async {
    final e = await _env(tester, fields: _mix);
    await _toCompare(e, [
      _candidate(
        releases: [
          _release,
          {'album': 'Now 52', 'compilation': true},
        ],
      ),
    ]);
    await e.tap(find.text('Choose album (2)'));
    await e.tap(find.text('1989'));
    await e.tap(find.text('Album and related fields'));
    expect(e.checked('Album and related fields'), isFalse);
    await e.tap(find.text('Change album'));
    await e.tap(find.text('Now 52'));
    expect(e.checked('Album and related fields'), isTrue);
  });

  testWidgets('answers are judged against what was sent', (tester) async {
    final e = await _env(tester);
    await e.open();
    await e.openSheet();
    await e.tap(e.filled('Search'));
    await tester.enterText(e.query('Title'), 'Something else');
    await tester.pump(songLookupGap);
    await e.answer(_ok([_candidate()]));
    expect(find.text('Match'), findsOneWidget);
    await e.result();
    expect(e.checked('Title'), isTrue);
  });

  testWidgets('an old run does not end the new one', (tester) async {
    final e = await _env(tester);
    await e.open();
    await e.openSheet();
    await e.tap(e.filled('Search'));
    await tester.pump(songLookupGap);
    final setting = e.h.container.read(songLookupEnabledProvider.notifier);
    await setting.set(false);
    await e.io();
    await setting.set(true);
    await e.io();
    await e.tap(e.filled('Search'));
    e.runner.answerFirst(_ok([_candidate()]));
    await e.io();
    expect(find.text('Searching MusicBrainz…'), findsOneWidget);
    expect(e.can('Search'), isFalse);
    await tester.pump(songLookupGap);
    await e.answer(const RunOk('[]'));
  });

  testWidgets('joined artists say the names they save as', (tester) async {
    final e = await _env(tester);
    await _toCompare(e, [
      _candidate(artists: ['Taylor Swift', 'Someone']),
    ]);
    expect(
      find.textContaining('2 artists: Taylor Swift · Someone'),
      findsOneWidget,
    );
  });

  testWidgets('both screens say the same seconds', (tester) async {
    final e = await _env(tester);
    await e.open();
    await e.openSheet();
    await e.search(_ok([_candidate(durationMs: 222400)]));
    expect(find.textContaining('4 seconds off'), findsOneWidget);
    await e.result();
    expect(find.textContaining('4 seconds off'), findsOneWidget);
  });

  testWidgets('a harmless note is never why it is another version', (
    tester,
  ) async {
    final e = await _env(tester);
    await e.open();
    await e.openSheet();
    await e.search(
      _ok([
        _candidate(
          version: 'explicit',
          releases: [
            {'album': '1989 (Live)'},
          ],
        ),
      ]),
    );
    await e.result();
    final notice = tester.widget<KInlineNotice>(find.byType(KInlineNotice));
    expect(notice.message, contains('1989 (Live)'));
    expect(notice.message, isNot(contains('explicit')));
  });

  testWidgets('a phone on its side shows the answer without scrolling', (
    tester,
  ) async {
    final e = await _env(tester, width: 800, height: 393);
    await e.open();
    await e.openSheet();
    expect(e.query('Title').hitTestable(), findsOneWidget);
    await e.search(const RunOk('[]'));
    await tester.pump();
    expect(
      find.textContaining('was not found on').hitTestable(),
      findsOneWidget,
    );
    await e.search(_ok([_candidate()]));
    await tester.pump();
    expect(
      find
          .descendant(
            of: find.byType(SongResultList),
            matching: find.text('Shake It Off'),
          )
          .hitTestable(),
      findsOneWidget,
    );
  });

  testWidgets('small phone, large text, keyboard: the button is reachable', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final e = await _env(tester, width: 360, height: 640, enabled: false);
    await e.open();
    await e.openSheet();
    await tester.showKeyboard(e.query('Title'));
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await e.io();
    expect(tester.takeException(), isNull);
    expect(e.filled('Turn on and search').hitTestable(), findsOneWidget);
    await e.h.container.read(songLookupEnabledProvider.notifier).set(true);
    await e.io();
    expect(tester.takeException(), isNull);
    expect(e.filled('Search').hitTestable(), findsOneWidget);
  });

  for (final width in [_mobile, _desktop]) {
    testWidgets('tick rows of both steps line up ($width)', (tester) async {
      final e = await _env(tester, width: width, fields: _mix);
      await _toCompare(e, [
        _candidate(
          releases: [
            _release,
            {'album': 'Bare'},
          ],
        ),
      ]);
      await e.tap(find.text('Choose album (2)'));
      Rect mark() => tester.getRect(find.byType(KCheckMark).first);
      final pick = mark();
      // Nothing to say under it: no empty line.
      expect(
        tester
            .widget<SelectionRow>(find.widgetWithText(SelectionRow, 'Bare'))
            .subtitle,
        isNull,
      );
      await e.tap(find.text('1989'));
      expect(mark().left, pick.left);
      expect(mark().size, pick.size);
      // The group's own rows start under its title.
      double x(String text) => tester
          .getTopLeft(
            find.descendant(
              of: find.byType(SongCompareBody),
              matching: find.text(text),
            ),
          )
          .dx;
      expect(x('Year'), x('Album and related fields'));
    });
  }

  testWidgets('Esc still works after a keyboard Search', (tester) async {
    final e = await _env(tester, width: _desktop);
    await e.open();
    await e.openSheet();
    Focus.of(tester.element(find.text('Search'))).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await e.io();
    expect(find.text('Searching MusicBrainz…'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await e.io();
    expect(find.text('Find song info'), findsNothing);
  });

  testWidgets('opening the sheet closes open suggestions', (tester) async {
    final e = await _env(
      tester,
      fields: const TagFields(title: 'Shake It Off', artists: []),
    );
    await _add(tester, e.h, 'b.mp3', _mix);
    await e.open();
    await tester.enterText(
      find.descendant(
        of: find.byKey(const ValueKey(TrackEditField.artist)),
        matching: find.byType(TextField),
        matchRoot: true,
      ),
      'Tay',
    );
    await tester.pump(const Duration(milliseconds: 200));
    await e.io();
    final list = find.descendant(
      of: find.byType(TextFieldTapRegion),
      matching: find.byType(ListView),
    );
    expect(list, findsOneWidget);
    // The list lies over the button: press it without a tap.
    tester.widget<FilledButton>(e.button).onPressed!();
    await e.io();
    expect(find.text('Find song info'), findsOneWidget);
    expect(list, findsNothing);
  });
}
