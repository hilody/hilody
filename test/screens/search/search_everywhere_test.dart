import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/library/ui/covers/source_mark.dart';
import 'package:hilody/src/library/ui/songs/song_tile.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/data/tracks/online_track_writer.dart';
import 'package:hilody/src/online/state/results/search_place_setting.dart';
import 'package:hilody/src/online/state/online_data_providers.dart';
import 'package:hilody/src/online/ui/results/ask_row.dart';
import 'package:hilody/src/online/ui/rows/online_card_row.dart';
import 'package:hilody/src/online/ui/rows/online_card_tile.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/plugins/data/store/plugin_row_types.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../lyrics/support/fake_plugin_runner.dart';
import '../../online/tracks/tracks_test_support.dart';
import '../../plugins/data/store_test_support.dart' show testInstallId;
import '../../support/fake_playback_commands.dart';
import '../../support/icon_button_finders.dart';
import '../settings/ai/ai_skills_host.dart' show loadAppFont;
import 'search_source_support.dart';
import 'search_test_support.dart';

const _offline = RunScriptError(
  RunErrorKind.network,
  'm',
  fetchFailure: FetchFailureInfo(kind: FetchFailureKind.network),
);
const _down = RunScriptError(RunErrorKind.server, 'm');
const _nothing = RunOk('{"items": []}');

Future<void> _enter(SearchHost h) async {
  await h.tester.showKeyboard(h.field);
  await h.tester.testTextInput.receiveAction(TextInputAction.search);
  await h.tester.pumpAndSettle();
}

/// The "every place" screen with the two sources answering [yt] and [au].
Future<(SearchHost, FakePluginRunner)> _pump(
  WidgetTester tester, {
  RunOutcome? yt,
  RunOutcome? au,
  String? place,
  double width = 412,
  int songs = 1,
}) async {
  final (h, runner) = await pumpSourceSearch(
    tester,
    place: place,
    width: width,
    songs: songs,
  );
  runner.answer(
    youtube,
    'search',
    yt ?? sourceAnswer(rows: 2, title: 'Shivers'),
  );
  runner.answer(audius, 'search', au ?? sourceAnswer(rows: 2, title: 'Galway'));
  return (h, runner);
}

/// The titles of the song rows, top to bottom.
List<String> _songRows(WidgetTester tester) {
  final rows = [
    for (final e in find.byType(SongTile).evaluate())
      (e, (e.widget as SongTile).info.title),
    for (final e in find.byType(OnlineCardRow).evaluate())
      (e, (e.widget as OnlineCardRow).card.title),
  ];
  double top(Element e) =>
      (e.renderObject! as RenderBox).localToGlobal(Offset.zero).dy;
  rows.sort((a, b) => top(a.$1).compareTo(top(b.$1)));
  return [for (final r in rows) r.$2];
}

Finder get _onlyResults => find.text('Có kết quả');

void main() {
  setUpAll(loadAppFont);

  testWidgets('typing sends nothing; Enter asks every source once', (
    tester,
  ) async {
    final (h, runner) = await _pump(tester);
    await h.type('so');
    await h.type('song');
    expect(runner.calls, isEmpty);
    expect(find.text('Tìm “song” ở mọi nơi'), findsOneWidget);
    expect(
      tester.getTopLeft(find.byType(AskRow)).dy,
      lessThan(tester.getTopLeft(find.text('Song 1')).dy),
    );

    await _enter(h);
    expect(runner.callsOf(youtube, 'search'), 1);
    expect(runner.callsOf(audius, 'search'), 1);
    expect(find.byType(AskRow), findsNothing);
    expect(h.history, ['song']);
    expect(_songRows(tester), [
      'Song 1',
      'Shivers 0',
      'Galway 0',
      'Shivers 1',
      'Galway 1',
    ]);
    // Only results of a source carry its picture; an artist says it instead.
    for (final row in find.byType(OnlineCardRow).evaluate()) {
      expect((row.widget as OnlineCardRow).mark, isNotNull);
    }
    expect(
      find.descendant(
        of: find.byType(SongTile),
        matching: find.byType(SourceCornerBadge),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: find.byType(OnlineCardTile),
        matching: find.byType(SourceCornerBadge),
      ),
      findsWidgets,
    );

    // Another text is not sent, and the old results give way.
    await h.type('songs');
    expect(find.byType(AskRow), findsOneWidget);
    expect(find.text('Shivers 0'), findsNothing);
    expect(runner.calls, hasLength(2));
    await h.end();
  });

  testWidgets('a chosen place is kept, not replaced by every place', (
    tester,
  ) async {
    final (h, runner) = await _pump(tester, place: 'library');
    expect(byIconButton('Nơi tìm: Thư viện'), findsOneWidget);
    await h.type('song');
    await _enter(h);
    expect(runner.calls, isEmpty);
    await h.end();
  });

  testWidgets('a late source joins the end and no shown row moves', (
    tester,
  ) async {
    final late = Completer<RunOutcome>();
    final (h, runner) = await _pump(tester);
    runner.on(audius, 'search', (_, _) => late.future);
    await h.type('song');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    await tester.pump(const Duration(seconds: 6));
    await tester.pump();
    final before = _songRows(tester);
    expect(before, ['Song 1', 'Shivers 0', 'Shivers 1']);
    final tops = {
      for (final t in before) t: tester.getTopLeft(find.text(t)).dy,
    };

    await tester.pump(const Duration(seconds: 1));
    late.complete(sourceAnswer(rows: 2, title: 'Galway'));
    await tester.pumpAndSettle();
    expect(_songRows(tester), [...before, 'Galway 0', 'Galway 1']);
    for (final title in before) {
      expect(tester.getTopLeft(find.text(title)).dy, tops[title]);
    }
    await h.end();
  });

  testWidgets('a chip asks its filter once and leaving it asks nothing', (
    tester,
  ) async {
    final (h, runner) = await _pump(tester);
    await h.type('song');
    await _enter(h);
    Finder chip(String name) => find.widgetWithText(KChip, name);
    expect(tester.widget<KChip>(chip('Playlist')).enabled, isFalse);
    await tester.tap(chip('Album'));
    await tester.pumpAndSettle();
    expect(runner.calls, hasLength(4));
    expect(find.text('Divide 0'), findsWidgets);
    expect(find.text('Shivers 0'), findsNothing);

    await tester.tap(chip('Tất cả'));
    await tester.pumpAndSettle();
    expect(find.text('Shivers 0'), findsOneWidget);
    await tester.tap(chip('Album'));
    await tester.pumpAndSettle();
    expect(runner.calls, hasLength(4));
    await h.end();
  });

  testWidgets('"Có kết quả" hides the card, asks nothing and is remembered', (
    tester,
  ) async {
    final (h, runner) = await _pump(tester, au: _down);
    await h.type('song');
    await _enter(h);
    expect(find.text('Không trả lời'), findsOneWidget);
    await tester.tap(_onlyResults);
    await tester.pumpAndSettle();
    expect(find.text('Không trả lời'), findsNothing);
    expect(find.text('Shivers 0'), findsOneWidget);
    expect(h.container.read(searchOnlyResultsProvider), isTrue);
    await tester.tap(_onlyResults);
    await tester.pumpAndSettle();
    expect(find.text('Không trả lời'), findsOneWidget);
    expect(runner.calls, hasLength(2));

    // The retry of a line asks that source alone.
    runner.answer(audius, 'search', sourceAnswer(rows: 1, title: 'Galway'));
    await tester.tap(byIconButton('Thử lại Audius'));
    await tester.pumpAndSettle();
    expect(runner.callsOf(audius, 'search'), 2);
    expect(runner.callsOf(youtube, 'search'), 1);
    expect(find.text('Không trả lời'), findsNothing);
    expect(find.text('Galway 0'), findsOneWidget);
    await h.end();
  });

  testWidgets('a stored "Có kết quả" hides the card from the start', (
    tester,
  ) async {
    final settings = await storedPlace('all');
    await settings.write('search.onlyResults', true);
    final (h, runner) = await pumpSourceSearch(tester, settings: settings);
    runner.answer(audius, 'search', _down);
    await h.type('song');
    await _enter(h);
    expect(find.text('Shivers 0'), findsOneWidget);
    expect(find.text('Không trả lời'), findsNothing);
    await h.end();
  });

  testWidgets('more than 3 places in the card fold behind one line', (
    tester,
  ) async {
    final (h, runner) = await _pump(tester);
    h.container.read(testPlaying.notifier).set(const {
      'p1': 'One',
      'p2': 'Two',
      'p3': 'Three',
      'p4': 'Four',
      'p5': 'Five',
    });
    for (var i = 1; i <= 5; i++) {
      runner.answer('p$i', 'search', i == 1 ? _nothing : _down);
    }
    await h.type('song');
    await _enter(h);
    expect(find.text('Không có kết quả'), findsOneWidget);
    expect(find.text('Không trả lời'), findsNWidgets(2));
    await tester.tap(find.text('Xem thêm 2 nguồn'));
    await tester.pumpAndSettle();
    expect(find.text('Không trả lời'), findsNWidgets(4));
    await h.end();
  });

  testWidgets('offline with library songs shows them and the card', (
    tester,
  ) async {
    final (h, _) = await _pump(tester, yt: _offline, au: _offline);
    await h.type('song');
    await _enter(h);
    expect(find.text('Song 1'), findsOneWidget);
    expect(find.text('Không trả lời'), findsNWidgets(2));
    expect(find.text('Không có mạng.'), findsNothing);
    await h.end();
  });

  testWidgets('offline without library songs is one message, retried', (
    tester,
  ) async {
    final (h, runner) = await _pump(tester, yt: _offline, au: _offline);
    h.search
      ..albumCount = 0
      ..ids.clear();
    await h.type('galway');
    await _enter(h);
    expect(find.text('Không có mạng.'), findsOneWidget);
    expect(find.text('Chọn Thư viện để tìm nhạc trong máy.'), findsOneWidget);
    expect(find.byType(KChip), findsNothing);
    await tester.tap(find.text('Thử lại'));
    await tester.pumpAndSettle();
    expect(runner.calls, hasLength(4));
    await h.end();
  });

  testWidgets('every place empty is one message', (tester) async {
    final (h, _) = await _pump(tester, yt: _nothing, au: _nothing);
    h.search.albumCount = 0;
    await h.type('none x');
    await _enter(h);
    expect(find.text('Không tìm thấy “none x” ở nơi nào.'), findsOneWidget);
    expect(find.byType(KChip), findsNothing);
    await h.end();
  });

  testWidgets('nothing found and a silent source says what hides it', (
    tester,
  ) async {
    final (h, _) = await _pump(tester, yt: _nothing, au: _down);
    h.search.albumCount = 0;
    await h.type('none x');
    await _enter(h);
    expect(find.text('Không có kết quả nào.'), findsOneWidget);
    const hidden = 'Có nguồn không trả lời. Bỏ chọn “Có kết quả” để xem.';
    expect(find.text(hidden), findsNothing);
    await tester.tap(_onlyResults);
    await tester.pumpAndSettle();
    expect(find.text(hidden), findsOneWidget);
    await h.end();
  });

  testWidgets('a tap plays every shown song from that row and marks it', (
    tester,
  ) async {
    final current = NotifierProvider<_Current, TrackId?>(_Current.new);
    final (h, runner) = await pumpSourceSearch(
      tester,
      place: null,
      songs: 1,
      overrides: [
        onlineTrackWriterProvider.overrideWith((ref) {
          final db = ref.watch(appDatabaseProvider);
          final rows = ref.watch(pluginRowsProvider);
          return OnlineTrackWriter(db, rows, configOf(db, rows), storageOf(db));
        }),
        isCurrentTrackProvider.overrideWith(
          (ref, id) => ref.watch(current) == id,
        ),
      ],
    );
    // Real install ids, to be written for; both sources use the same card
    // ids.
    final a = testInstallId();
    final b = testInstallId(2);
    final rows = h.container.read(pluginRowsProvider);
    await installStreaming(rows, installId: a);
    // One repository entry is one plugin: b is another entry.
    await installStreaming(
      rows,
      installId: b,
      source: const PluginSource.repo(
        'https://repo.example.com/plugins.json',
        'other',
      ),
    );
    h.container.read(testPlaying.notifier).set({a: 'YouTube', b: 'Audius'});
    runner
      ..answer(a, 'search', sourceAnswer(rows: 2, title: 'Shivers'))
      ..answer(b, 'search', sourceAnswer(rows: 2, title: 'Galway'));
    await h.type('song');
    await _enter(h);

    // The third row is the second source's.
    await tester.tap(find.text('Galway 0'));
    await tester.pumpAndSettle();
    final play = h.playback.calls.single as PlayTracksCall;
    expect(play.tracks, hasLength(5));
    expect(play.tracks.toSet(), hasLength(5));
    expect(play.startIndex, 2);

    h.container.read(current.notifier).set(play.tracks[2]);
    await tester.pumpAndSettle();
    final playing = [
      for (final row in tester.widgetList<OnlineCardRow>(
        find.byType(OnlineCardRow),
      ))
        if (row.playing ?? false) row.card.title,
    ];
    expect(playing, ['Galway 0']);
    await h.end();
  });

  testWidgets('desktop: ↓ steps through the card to the songs, ↑ returns', (
    tester,
  ) async {
    final (h, runner) = await _pump(tester, au: _down, width: 1280);
    await h.type('song');
    await _enter(h);
    Future<void> key(LogicalKeyboardKey k) async {
      await tester.sendKeyEvent(k);
      await tester.pumpAndSettle();
    }

    String? song() {
      final context = FocusManager.instance.primaryFocus?.context;
      return context?.findAncestorWidgetOfExactType<SongTile>()?.info.title ??
          context?.findAncestorWidgetOfExactType<OnlineCardRow>()?.card.title;
    }

    await key(LogicalKeyboardKey.arrowDown); // "Có kết quả"
    expect(song(), isNull);
    await key(LogicalKeyboardKey.arrowDown); // the failed source's retry
    expect(
      FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<KIconButton>()
          ?.tooltip,
      'Thử lại Audius',
    );
    await key(LogicalKeyboardKey.arrowDown);
    expect(song(), 'Song 1');
    await key(LogicalKeyboardKey.arrowDown);
    expect(song(), 'Shivers 0');
    await key(LogicalKeyboardKey.arrowUp);
    await key(LogicalKeyboardKey.arrowUp);
    await key(LogicalKeyboardKey.arrowUp);
    await key(LogicalKeyboardKey.arrowUp);
    expect(h.fieldFocus.hasFocus, isTrue);
    expect(runner.calls, hasLength(2));
    await h.end();
  });

  testWidgets('a screen reader hears the search and the failures once', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final late = Completer<RunOutcome>();
    final (h, runner) = await _pump(tester, au: _down);
    runner.on(youtube, 'search', (_, _) => late.future);
    tester.takeAnnouncements();
    await h.type('song');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    late.complete(sourceAnswer());
    await tester.pumpAndSettle();
    final said = [for (final a in tester.takeAnnouncements()) a.message];
    expect(said.where((m) => m == 'Đang tìm'), hasLength(1));
    expect(said.where((m) => m == '1 nguồn không trả lời'), hasLength(1));
    semantics.dispose();
    await h.end();
  });

  testWidgets('200 % text on a narrow phone with reduced motion fits', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final (h, _) = await _pump(tester, au: _down, width: 360);
    await h.type('song');
    await _enter(h);
    expect(tester.takeException(), isNull);
    expect(find.text('Không trả lời'), findsOneWidget);
    await h.end();
  });
}

class _Current extends Notifier<TrackId?> {
  @override
  TrackId? build() => null;

  void set(TrackId id) => state = id;
}
