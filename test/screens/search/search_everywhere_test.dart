import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/library/ui/collections/album_tile.dart';
import 'package:hilody/src/library/ui/covers/source_mark.dart';
import 'package:hilody/src/library/ui/songs/song_row_placeholder.dart';
import 'package:hilody/src/library/ui/songs/song_tile.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/data/tracks/online_track_writer.dart';
import 'package:hilody/src/online/state/results/search_place_setting.dart';
import 'package:hilody/src/online/state/online_data_providers.dart';
import 'package:hilody/src/online/ui/results/ask_row.dart';
import 'package:hilody/src/online/ui/rows/online_card_row.dart';
import 'package:hilody/src/online/ui/rows/online_card_tile.dart';
import 'package:hilody/src/online/ui/search/online_link_page.dart';
import 'package:hilody/src/online/ui/states/online_failure_band.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/plugins/data/store/plugin_row_types.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody/src/router/state/router_provider.dart';
import 'package:hilody/src/screens/search/ui/search_results_slivers.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../lyrics/support/fake_plugin_runner.dart';
import '../../online/ui/online_ui_fakes.dart' show configStatus;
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
    'music.search',
    yt ?? sourceAnswer(rows: 2, title: 'Shivers'),
  );
  runner.answer(
    audius,
    'music.search',
    au ?? sourceAnswer(rows: 2, title: 'Galway'),
  );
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

const _withPlaylist = RunOk(
  '{"sections": [{"layout": "list", "items": ['
  '{"id": "s0", "title": "Shivers 0"}, {"id": "s1", "title": "Shivers 1"}]}, '
  '{"layout": "shelf", "title": "Playlists", "items": '
  '[{"id": "p1", "title": "Mix 0", "kind": "playlist"}]}]}',
);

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
    expect(runner.callsOf(youtube, 'music.search'), 1);
    expect(runner.callsOf(audius, 'music.search'), 1);
    expect(find.byType(AskRow), findsNothing);
    expect(h.history, ['song']);
    expect(_songRows(tester), [
      'Song 1',
      'Shivers 0',
      'Galway 0',
      'Shivers 1',
      'Galway 1',
    ]);
    // Only results of a source carry its picture, and each its own; a screen
    // reader is told the same.
    final rows = find.byType(OnlineCardRow);
    expect(rows, findsNWidgets(4));
    for (var i = 0; i < 4; i++) {
      final row = rows.at(i);
      final title = tester.widget<OnlineCardRow>(row).card.title;
      final name = title.startsWith('Shivers') ? 'YouTube' : 'Audius';
      Finder inRow(Type type) =>
          find.descendant(of: row, matching: find.byType(type));
      expect(inRow(SourceCornerBadge), findsOneWidget);
      expect(tester.widget<SourceMark>(inRow(SourceMark)).name, name);
      expect(
        tester.widget<KMediaCard>(inRow(KMediaCard)).semanticsNote,
        'Nguồn: $name',
      );
    }
    expect(
      find.descendant(
        of: find.byType(SongTile),
        matching: find.byType(SourceCornerBadge),
      ),
      findsNothing,
    );
    final tile = find.byType(OnlineCardTile).first;
    final badge = tester.widget<SourceCornerBadge>(
      find.descendant(of: tile, matching: find.byType(SourceCornerBadge)),
    );
    expect(badge.size, 24);
    expect(badge.inset, greaterThan(0));
    expect(
      tester
          .widget<KGridCard>(
            find.descendant(of: tile, matching: find.byType(KGridCard)),
          )
          .semanticsNote,
      startsWith('Nguồn: '),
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

  testWidgets('Enter on the same text asks only the source that failed', (
    tester,
  ) async {
    final (h, runner) = await _pump(tester, au: _down);
    await h.type('song');
    await _enter(h);
    runner.answer(
      audius,
      'music.search',
      sourceAnswer(rows: 2, title: 'Galway'),
    );
    await _enter(h);
    expect(runner.callsOf(audius, 'music.search'), 2);
    expect(runner.callsOf(youtube, 'music.search'), 1);
    expect(_songRows(tester), [
      'Song 1',
      'Shivers 0',
      'Galway 0',
      'Shivers 1',
      'Galway 1',
    ]);
    await h.end();
  });

  ScrollPosition list(WidgetTester tester) => tester
      .state<ScrollableState>(
        find
            .descendant(
              of: find.byType(CustomScrollView),
              matching: find.byType(Scrollable),
            )
            .first,
      )
      .position;

  for (final (turn, before, after)
      in <
        (
          String,
          Future<void> Function(WidgetTester),
          Future<void> Function(WidgetTester),
        )
      >[
        (
          'the list was scrolled before Enter',
          (t) async => list(t).jumpTo(40),
          (t) async {},
        ),
        (
          'the list was scrolled after it',
          (t) async {},
          (t) async => list(t).jumpTo(40),
        ),
        (
          'the list was touched after it',
          (t) async {},
          (t) async =>
              (await t.startGesture(t.getCenter(find.byType(CustomScrollView))))
                  .cancel(),
        ),
      ]) {
    testWidgets('Enter again moves no row once $turn', (tester) async {
      final late = Completer<RunOutcome>();
      final (h, runner) = await _pump(tester, au: _down);
      tester.view.physicalSize = const Size(412, 560);
      await h.type('song');
      await _enter(h);
      runner.on(audius, 'music.search', (_, _) => late.future);
      await before(tester);
      await tester.pump();
      await tester.showKeyboard(h.field);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
      await after(tester);
      await tester.pump();
      final shown = _songRows(tester);

      late.complete(sourceAnswer(rows: 2, title: 'Galway'));
      await tester.pumpAndSettle();
      expect(_songRows(tester), [...shown, 'Galway 0', 'Galway 1']);
      await h.end();
    });
  }

  testWidgets('a late source joins the end and no shown row moves', (
    tester,
  ) async {
    final late = Completer<RunOutcome>();
    final (h, runner) = await _pump(tester);
    runner.on(audius, 'music.search', (_, _) => late.future);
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
    expect(find.byIcon(KIcons.errorCircleFilled), findsOneWidget);
    final card = find
        .ancestor(
          of: find.text('Không trả lời'),
          matching: find.byType(Material),
        )
        .first;
    final button = find.ancestor(
      of: _onlyResults,
      matching: find.byType(KPressable),
    );
    expect(
      tester.getTopLeft(card).dy - tester.getBottomLeft(button).dy,
      greaterThanOrEqualTo(KSpace.x2),
    );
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
    runner.answer(
      audius,
      'music.search',
      sourceAnswer(rows: 1, title: 'Galway'),
    );
    await tester.tap(byIconButton('Thử lại Audius'));
    await tester.pumpAndSettle();
    expect(runner.callsOf(audius, 'music.search'), 2);
    expect(runner.callsOf(youtube, 'music.search'), 1);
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
    runner.answer(audius, 'music.search', _down);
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
      runner.answer('p$i', 'music.search', i == 1 ? _nothing : _down);
    }
    await h.type('song');
    await _enter(h);
    expect(find.text('Không có kết quả'), findsOneWidget);
    expect(find.text('Không trả lời'), findsNWidgets(2));
    await tester.tap(find.text('Xem thêm 2 nguồn'));
    await tester.pumpAndSettle();
    expect(find.text('Không trả lời'), findsNWidgets(4));
    // The line that was tapped is gone: its focus went to what it showed.
    expect(
      FocusManager.instance.primaryFocus?.debugLabel,
      'first revealed search place',
    );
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
    expect(find.widgetWithText(KChip, 'Tất cả'), findsOneWidget);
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
    const hidden = 'Có nguồn gặp lỗi. Bỏ chọn “Có kết quả” để xem.';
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
      ..answer(a, 'music.search', sourceAnswer(rows: 2, title: 'Shivers'))
      ..answer(b, 'music.search', sourceAnswer(rows: 2, title: 'Galway'));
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
      for (final card in tester.widgetList<KMediaCard>(
        find.descendant(
          of: find.byType(OnlineCardRow),
          matching: find.byType(KMediaCard),
        ),
      ))
        if (card.current) card.title,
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
    // The row itself, not a button inside it.
    expect(
      FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<KIconButton>(),
      isNull,
    );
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
    final failing = Completer<RunOutcome>();
    final (h, runner) = await _pump(tester);
    runner
      ..on(youtube, 'music.search', (_, _) => late.future)
      ..on(audius, 'music.search', (_, _) => failing.future);
    tester.takeAnnouncements();
    await h.type('song');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    // The page is built again while a source is still asked.
    failing.complete(_down);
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

  testWidgets('what no place has yet keeps its room past 5 seconds', (
    tester,
  ) async {
    final late = Completer<RunOutcome>();
    final (h, runner) = await _pump(tester);
    for (final id in [youtube, audius]) {
      runner.on(id, 'music.search', (_, _) => late.future);
    }
    h.search
      ..albumCount = 0
      ..ids.clear();
    await h.type('galway');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    await tester.pump(const Duration(seconds: 6));
    await tester.pump();
    expect(find.byType(SongRowPlaceholder), findsNWidgets(6));
    late.complete(_nothing);
    await tester.pumpAndSettle();
    expect(find.byType(SongRowPlaceholder), findsNothing);
    await h.end();
  });

  testWidgets('a retry with nothing on screen waits on grey rows', (
    tester,
  ) async {
    final (h, runner) = await _pump(tester, yt: _offline, au: _offline);
    h.search
      ..albumCount = 0
      ..ids.clear();
    await h.type('galway');
    await _enter(h);
    final again = Completer<RunOutcome>();
    for (final id in [youtube, audius]) {
      runner.on(id, 'music.search', (_, _) => again.future);
    }
    await tester.tap(find.text('Thử lại'));
    await tester.pump();
    await tester.pump();
    expect(find.byType(SongRowPlaceholder), findsNWidgets(6));
    expect(find.byType(KSpinner), findsNWidgets(2));
    again.complete(_offline);
    await tester.pumpAndSettle();
    expect(find.text('Không có mạng.'), findsOneWidget);
    await h.end();
  });

  testWidgets('the card waits for the answers to be in', (tester) async {
    final late = Completer<RunOutcome>();
    final (h, runner) = await _pump(tester, au: _down);
    runner.on(youtube, 'music.search', (_, _) => late.future);
    await h.type('song');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Không trả lời'), findsNothing);
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    expect(find.text('Không trả lời'), findsOneWidget);
    late.complete(sourceAnswer());
    await tester.pumpAndSettle();
    await h.end();
  });

  testWidgets('a late failure and its retry move no row under a scroll', (
    tester,
  ) async {
    final late = Completer<RunOutcome>();
    final (h, runner) = await _pump(tester, yt: sourceAnswer(rows: 30));
    runner.on(audius, 'music.search', (_, _) => late.future);
    await h.type('song');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    await tester.pump(const Duration(seconds: 6));
    await tester.tap(find.widgetWithText(KChip, 'Bài hát'));
    // The chip is a list of its own, with its own wait.
    await tester.pump(const Duration(seconds: 6));
    await tester.pump();
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -400));
    await tester.pump(const Duration(seconds: 1));
    double top() => tester.getTopLeft(find.text('Shivers 8')).dy;
    final before = top();

    late.complete(_down);
    await tester.pump();
    await tester.pump();
    expect(find.text('Không trả lời', skipOffstage: false), findsOneWidget);
    expect(top(), before);

    final again = Completer<RunOutcome>();
    runner.on(audius, 'music.search', (_, _) => again.future);
    final retry = find.byWidgetPredicate(
      (w) => w is KIconButton && w.tooltip == 'Thử lại Audius',
      skipOffstage: false,
    );
    tester.widget<KIconButton>(retry).onPressed!();
    await tester.pump();
    await tester.pump();
    expect(tester.widget<KIconButton>(retry).semanticLabel, 'Audius, Đang tìm');
    expect(find.byType(KSpinner, skipOffstage: false), findsOneWidget);
    expect(top(), before);
    again.complete(_down);
    await tester.pump();
    await tester.pump();
    expect(top(), before);
    await h.end();
  });

  testWidgets('a failed filter is a strip under the list, never hidden', (
    tester,
  ) async {
    final (h, runner) = await _pump(tester);
    runner.answerInOrder(audius, 'music.search', [
      sourceAnswer(rows: 2, title: 'Galway'),
      _down,
      sourceAnswer(rows: 2, title: 'Galway'),
    ]);
    await h.type('song');
    await _enter(h);
    await tester.tap(_onlyResults);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(KChip, 'Album'));
    await tester.pumpAndSettle();
    expect(find.byType(OnlineFailureBand), findsOneWidget);
    await tester.tap(_onlyResults);
    await tester.pumpAndSettle();
    expect(find.text('Không trả lời'), findsNothing);
    expect(find.byType(OnlineFailureBand), findsOneWidget);
    await tester.tap(find.text('Thử lại'));
    await tester.pumpAndSettle();
    expect(runner.callsOf(audius, 'music.search'), 3);
    expect(runner.callsOf(youtube, 'music.search'), 2);
    expect(find.byType(OnlineFailureBand), findsNothing);
    await h.end();
  });

  testWidgets('a pasted link is never sent to several sources', (tester) async {
    const link = 'https://example.com/watch';
    final (h, runner) = await _pump(tester);
    await h.type(link);
    expect(find.byType(AskRow), findsNothing);
    await _enter(h);
    expect(runner.calls, isEmpty);
    expect(h.history, isEmpty);

    h.container.read(testPlaying.notifier).set(const {youtube: 'YouTube'});
    await h.type('$link?v=1');
    expect(find.text('Tìm “$link?v=1” trên YouTube'), findsOneWidget);
    await _enter(h);
    expect(find.byType(OnlineLinkPage, skipOffstage: false), findsOneWidget);
    expect(runner.callsOf(audius), 0);
    await h.end();
  });

  testWidgets('an artist says where it is from', (tester) async {
    final (h, _) = await _pump(
      tester,
      yt: const RunOk(
        '{"sections": [{"layout": "shelf", "title": "Artists", "items": '
        '[{"id": "a1", "title": "Ed", "kind": "artist", '
        '"subtitle": "59.3M subscribers"}]}]}',
      ),
    );
    h.search.artistCount = 1;
    await h.type('song');
    await _enter(h);
    await tester.tap(find.widgetWithText(KChip, 'Nghệ sĩ'));
    await tester.pumpAndSettle();
    // The source first: a cut line loses the count, not the name.
    expect(find.textContaining('Thư viện · '), findsOneWidget);
    expect(find.text('YouTube · 59.3M subscribers'), findsOneWidget);
    await h.end();
  });

  testWidgets('a chip keeps the focus of the key that chose it', (
    tester,
  ) async {
    final (h, _) = await _pump(tester, width: 1280);
    await h.type('song');
    await _enter(h);
    final label = find.descendant(
      of: find.widgetWithText(KChip, 'Album'),
      matching: find.text('Album'),
    );
    Focus.of(tester.element(label)).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    final chip = FocusManager.instance.primaryFocus?.context
        ?.findAncestorWidgetOfExactType<KChip>();
    expect((chip?.label as Text?)?.data, 'Album');
    expect(chip?.selected, isTrue);
    await h.end();
  });

  testWidgets('a chip pages every place; a failed page is a strip', (
    tester,
  ) async {
    RunOk page(String title, {String? next}) => RunOk(
      jsonEncode({
        'sections': [
          {
            'layout': 'list',
            'items': [
              for (var i = 0; i < 10; i++)
                {'id': '$title$i', 'title': '$title $i'},
            ],
          },
        ],
        'next': ?next,
      }),
    );
    final (h, runner) = await _pump(tester);
    runner
      ..answerInOrder(youtube, 'music.search', [
        page('Shivers', next: 'n'),
        page('Next'),
      ])
      ..answerInOrder(audius, 'music.search', [
        page('Galway', next: 'n'),
        _down,
      ]);
    await h.type('song');
    await _enter(h);
    await tester.tap(find.widgetWithText(KChip, 'Bài hát'));
    await tester.pumpAndSettle();
    expect(runner.calls, hasLength(2));
    Future<void> toEnd() async {
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -4000));
      await tester.pumpAndSettle();
    }

    await toEnd();
    expect(runner.callsOf(youtube, 'music.search'), 2);
    expect(runner.callsOf(audius, 'music.search'), 2);
    await toEnd();
    expect(find.text('Next 9'), findsOneWidget);
    expect(find.byType(OnlineFailureBand), findsOneWidget);
    await h.end();
  });

  testWidgets('a library that cannot be read is said and retried', (
    tester,
  ) async {
    final (h, runner) = await _pump(tester);
    h.search.failSongs = true;
    await h.type('song');
    await _enter(h);
    expect(find.byType(SearchFailedNote), findsOneWidget);
    expect(find.text('Shivers 0'), findsOneWidget);
    h.search.failSongs = false;
    await tester.tap(find.text('Thử lại'));
    await tester.pumpAndSettle();
    expect(find.byType(SearchFailedNote), findsNothing);
    expect(find.text('Song 1'), findsOneWidget);
    expect(runner.calls, hasLength(2));
    await h.end();
  });

  testWidgets('a paused source says so with its own strip', (tester) async {
    final (h, _) = await _pump(
      tester,
      au: const RunScriptError(
        RunErrorKind.rateLimited,
        'm',
        retryAfter: Duration(seconds: 30),
      ),
    );
    await h.type('song');
    await _enter(h);
    expect(find.byType(OnlineFailureBand), findsOneWidget);
    expect(find.text('Không trả lời'), findsNothing);
    await h.end();
  });

  testWidgets('filled settings ask that source again, no other', (
    tester,
  ) async {
    final (h, runner) = await _pump(tester, au: _down);
    await h.type('song');
    await _enter(h);
    final config = h.container.read(testConfig.notifier);
    config.set(configStatus(missing: ['Key']));
    await tester.pumpAndSettle();
    runner.answer(
      audius,
      'music.search',
      sourceAnswer(rows: 1, title: 'Galway'),
    );
    config.set(configStatus());
    await tester.pumpAndSettle();
    expect(runner.callsOf(audius, 'music.search'), 2);
    expect(runner.callsOf(youtube, 'music.search'), 1);
    expect(find.text('Galway 0'), findsOneWidget);
    await h.end();
  });

  testWidgets('back from an album keeps the chip and the scroll', (
    tester,
  ) async {
    final (h, runner) = await _pump(tester);
    h.search.albumCount = 60;
    await h.type('song');
    await _enter(h);
    await tester.tap(find.widgetWithText(KChip, 'Album'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -300));
    await tester.pumpAndSettle();
    final asked = runner.calls.length;
    double offset() => tester
        .widget<CustomScrollView>(find.byType(CustomScrollView))
        .controller!
        .offset;
    final before = offset();
    expect(before, greaterThan(0));
    await tester.tap(find.byType(AlbumCard).hitTestable().first);
    await tester.pumpAndSettle();
    expect(find.byType(KChip), findsNothing);
    h.container.read(routerProvider).pop();
    await tester.pumpAndSettle();
    expect(offset(), before);
    expect(
      tester.widget<KChip>(find.widgetWithText(KChip, 'Album')).selected,
      isTrue,
    );
    expect(runner.calls, hasLength(asked));
    await h.end();
  });

  testWidgets('the same words sent again start on "Tất cả"', (tester) async {
    final (h, _) = await _pump(tester);
    await h.type('song');
    await _enter(h);
    await tester.tap(find.widgetWithText(KChip, 'Album'));
    await tester.pumpAndSettle();
    await _enter(h);
    expect(
      tester.widget<KChip>(find.widgetWithText(KChip, 'Tất cả')).selected,
      isTrue,
    );
    await h.end();
  });

  testWidgets('a library cut at 200 says how many match', (tester) async {
    final (h, _) = await _pump(tester);
    h.search
      ..albumCount = 230
      ..ids.addAll([for (var i = 0; i < 230; i++) TrackId(100000 + i)]);
    await h.type('song');
    await _enter(h);
    for (final (chip, text) in [
      ('Bài hát', 'Đang hiện 200 bài đầu trong 231 bài của Thư viện.'),
      ('Album', 'Đang hiện 200 album đầu trong 230 album.'),
    ]) {
      await tester.tap(find.widgetWithText(KChip, chip));
      await tester.pumpAndSettle();
      // The last thing of a lazy list: built once scrolled to.
      final controller = tester
          .widget<CustomScrollView>(find.byType(CustomScrollView))
          .controller!;
      for (var i = 0; i < 3; i++) {
        controller.jumpTo(controller.position.maxScrollExtent);
        await tester.pumpAndSettle();
      }
      expect(find.textContaining(text), findsOneWidget);
    }
    await h.end();
  });

  testWidgets('the row that sends stays above the library chips', (
    tester,
  ) async {
    final (h, _) = await _pump(tester);
    h.search
      ..albumCount = 0
      ..ids.clear();
    await h.type('song');
    // Nothing in the library is not "nothing found" before the text is sent.
    expect(find.byType(KEmpty), findsNothing);
    final alone = tester.getTopLeft(find.byType(AskRow));
    h.search
      ..albumCount = 1
      ..ids.add(TrackId(1));
    await h.type('song 1');
    expect(find.byType(KChip), findsWidgets);
    expect(tester.getTopLeft(find.byType(AskRow)), alone);
    await h.end();
  });

  testWidgets('a retry adds no grey rows among the results shown', (
    tester,
  ) async {
    final (h, runner) = await _pump(tester, yt: _withPlaylist, au: _down);
    tester.view.physicalSize = const Size(412, 1600);
    h.search.albumCount = 0;
    await h.type('song');
    await _enter(h);
    final top = tester.getTopLeft(find.text('Mix 0'));
    final again = Completer<RunOutcome>();
    runner.on(audius, 'music.search', (_, _) => again.future);
    await tester.tap(byIconButton('Thử lại Audius'));
    await tester.pump();
    await tester.pump();
    expect(find.byType(KShelfSkeletonTile), findsNothing);
    expect(tester.getTopLeft(find.text('Mix 0')), top);
    again.complete(_down);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('Mix 0')), top);
    await h.end();
  });

  testWidgets('grey parts that leave above move no row under a scroll', (
    tester,
  ) async {
    final late = Completer<RunOutcome>();
    final (h, runner) = await _pump(tester, yt: _withPlaylist);
    runner.on(audius, 'music.search', (_, _) => late.future);
    h.search.albumCount = 0;
    await h.type('song');
    tester.view.physicalSize = const Size(412, 420);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    await tester.pump(const Duration(seconds: 6));
    await tester.pump();
    expect(find.byType(KShelfSkeletonTile, skipOffstage: false), findsWidgets);
    final controller = tester
        .widget<CustomScrollView>(find.byType(CustomScrollView))
        .controller!;
    controller.jumpTo(controller.position.maxScrollExtent);
    await tester.pump();
    final top = tester.getTopLeft(find.text('Mix 0')).dy;
    late.complete(_nothing);
    await tester.pump();
    await tester.pump();
    expect(find.byType(KShelfSkeletonTile, skipOffstage: false), findsNothing);
    expect(tester.getTopLeft(find.text('Mix 0')).dy, moreOrLessEquals(top));
    await h.end();
  });

  testWidgets('songs that end above the scroll move no shelf', (tester) async {
    final late = Completer<RunOutcome>();
    final (h, runner) = await _pump(
      tester,
      songs: 0,
      yt: const RunOk(
        '{"sections": [{"layout": "shelf", "title": "P", '
        '"items": [{"id": "m", "title": "Mix 0", "kind": "playlist"}]}]}',
      ),
    );
    runner.on(audius, 'music.search', (_, _) => late.future);
    h.search.albumCount = 1;
    await h.type('song');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    await tester.pump(const Duration(seconds: 6));
    await tester.pump();
    expect(find.byType(SongRowPlaceholder), findsWidgets);
    final list = find.byType(CustomScrollView);
    final albums = find.byType(KShelf).first;
    final length = tester.getTopLeft(albums).dy - tester.getTopLeft(list).dy;
    tester.view.physicalSize = const Size(412, 420);
    await tester.pump();
    // The top of the view is in the last grey song.
    tester.widget<CustomScrollView>(list).controller!.jumpTo(length - 40);
    await tester.pump();
    final top = tester.getTopLeft(albums).dy;
    late.complete(sourceAnswer(rows: 1, title: 'Galway'));
    await tester.pump();
    await tester.pump();
    expect(find.byType(SongRowPlaceholder, skipOffstage: false), findsNothing);
    expect(tester.getTopLeft(albums).dy, moreOrLessEquals(top));
    await h.end();
  });

  testWidgets('a next page asked keeps the line of an empty source', (
    tester,
  ) async {
    final next = Completer<RunOutcome>();
    var asked = 0;
    final (h, runner) = await _pump(tester);
    runner.on(
      audius,
      'music.search',
      (_, _) => asked++ == 0
          ? Future.value(
              const RunOk(
                '{"sections": [{"layout": "list", "title": "Albums", '
                '"items": [{"id": "x", "title": "X", "kind": "album"}]}], '
                '"next": "n"}',
              ),
            )
          : next.future,
    );
    await h.type('song');
    await _enter(h);
    await tester.tap(find.widgetWithText(KChip, 'Bài hát'));
    await tester.pumpAndSettle();
    expect(find.text('Không có kết quả'), findsOneWidget);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -4000));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(asked, 2);
    expect(find.text('Không có kết quả', skipOffstage: false), findsOneWidget);
    next.complete(_nothing);
    await tester.pumpAndSettle();
    await h.end();
  });

  testWidgets('a filter retried in its chip waits on grey cards', (
    tester,
  ) async {
    final again = Completer<RunOutcome>();
    var asked = 0;
    final (h, runner) = await _pump(tester);
    runner.on(
      audius,
      'music.search',
      (_, _) => switch (asked++) {
        0 => Future.value(sourceAnswer(rows: 2, title: 'Galway')),
        1 => Future.value(_down),
        _ => again.future,
      },
    );
    await h.type('song');
    await _enter(h);
    await tester.tap(find.widgetWithText(KChip, 'Album'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Thử lại'));
    await tester.pump();
    await tester.pump();
    expect(find.byType(KShelfSkeletonTile), findsWidgets);
    again.complete(sourceAnswer());
    await tester.pumpAndSettle();
    await h.end();
  });

  testWidgets('grey playlists are as bare and as big as the real card', (
    tester,
  ) async {
    final late = Completer<RunOutcome>();
    final (h, runner) = await _pump(tester, yt: _withPlaylist);
    runner.on(audius, 'music.search', (_, _) => late.future);
    h.search.albumCount = 0;
    await h.type('song');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    await tester.pump(const Duration(seconds: 6));
    await tester.pump();
    await tester.tap(find.widgetWithText(KChip, 'Playlist'));
    await tester.pump();
    await tester.pump();
    final grey = find.byType(KShelfSkeletonTile).first;
    expect(
      tester.widget<KShelfSkeletonTile>(grey).kind,
      KShelfSkeletonKind.playlist,
    );
    final cell = tester.getSize(grey);
    late.complete(_nothing);
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(OnlineCardTile)), cell);
    await h.end();
  });

  testWidgets('↓ from the › of a shelf goes to its first card', (tester) async {
    final (h, _) = await _pump(tester, width: 1280);
    h.search.albumCount = 8;
    await h.type('song');
    await _enter(h);
    final more = find
        .descendant(of: find.byType(KShelf), matching: find.byType(KIconButton))
        .first;
    Focus.of(
      tester.element(find.descendant(of: more, matching: find.byType(Icon))),
    ).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    final card = FocusManager.instance.primaryFocus?.context
        ?.findAncestorWidgetOfExactType<AlbumCard>();
    expect(card?.album.title, 'Album song');

    // Scrolled sideways: the card it goes to is on screen.
    final cards = find
        .descendant(
          of: find.byType(KShelf).first,
          matching: find.byType(Scrollable),
        )
        .first;
    tester.state<ScrollableState>(cards).position.jumpTo(300);
    await tester.pump();
    Focus.of(
      tester.element(find.descendant(of: more, matching: find.byType(Icon))),
    ).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    final focus = FocusManager.instance.primaryFocus!;
    expect(
      focus.context?.findAncestorWidgetOfExactType<AlbumCard>(),
      isNotNull,
    );
    expect(focus.rect.left, greaterThanOrEqualTo(tester.getTopLeft(cards).dx));
    await h.end();
  });

  testWidgets('a low window with the field and library chips fits', (
    tester,
  ) async {
    final (h, _) = await _pump(tester);
    await h.type('song');
    final list = tester.getRect(find.byType(CustomScrollView));
    final below = tester.view.physicalSize.height - list.bottom;
    // Less than the row and the chips above the list need.
    tester.view.physicalSize = Size(412, list.top - 20 + below);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await h.end();
  });

  testWidgets('the results keep their ink inside the list', (tester) async {
    final (h, _) = await _pump(tester);
    Finder layers() => find.ancestor(
      of: find.byType(CustomScrollView),
      matching: find.byType(KScrollInkSurface),
    );
    await h.type('song');
    await _enter(h);
    // One around the body, one below the chips of every place.
    expect(layers(), findsNWidgets(2));
    await h.end();
  });

  testWidgets('the results of one source keep their ink too', (tester) async {
    final (h, _) = await _pump(tester, place: 'plugin:$youtube');
    await h.type('song');
    await _enter(h);
    expect(
      find.ancestor(
        of: find.byType(CustomScrollView),
        matching: find.byType(KScrollInkSurface),
      ),
      findsOneWidget,
    );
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
