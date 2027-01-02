import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:hilody/src/media/domain/remote_sources.dart';
import 'package:hilody/src/online/domain/contract/online_capabilities.dart';
import 'package:hilody/src/online/domain/match/play_result.dart';
import 'package:hilody/src/online/state/match/match_states.dart';
import 'package:hilody/src/online/state/source/playing_sources_provider.dart';
import 'package:hilody/src/plugins/state/remote_sources_provider.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/domain/contract/source_scripts.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody/src/online/domain/paging/card_page_merge.dart'
    show maxPagedPages;
import 'package:hilody/src/online/state/actions/online_save_playlist.dart';
import 'package:hilody/src/online/state/search/online_play.dart';
import 'package:hilody/src/online/ui/match/playable_ids.dart' show matchAll;
import 'package:hilody/src/online/ui/menus/online_save_flow.dart';
import 'package:hilody/src/online/ui/rows/online_card_tile.dart';
import 'package:material_ui/material_ui.dart' show TextButton;

import '../../match/match_fakes.dart' show playingRow;
import '../../match/song_matcher.dart';
import '../../state/browse/browse_test_support.dart' show testScripts;
import '../../state/detail/detail_support.dart'
    show albumKey, artistKey, detailOk, song;
import '../online_ui_support.dart' show sourceId;
import 'menu_support.dart';
import 'save_support.dart';

const _listKey = SearchListKey((installId: sourceId, query: 'q'));

AppLocalizations get _en => lookupAppLocalizations(const Locale('en'));

const _total = 350;

SaveSnapshot _snapshot({
  String? next = 'p2',
  int? total = _total,
  Set<String>? seenNext,
  int pages = 1,
}) => SaveSnapshot(
  key: albumKey,
  title: 'After Hours',
  sourceName: 'Audius',
  cards: [song('t0')],
  next: next,
  seenNext: seenNext ?? {?next},
  pages: pages,
  total: total,
);

class _Rig {
  _Rig([MenuRig? rig]) : saver = FakeSavePlaylist(), rig = rig ?? MenuRig();

  final FakeSavePlaylist saver;
  final MenuRig rig;
  int pops = 0;

  Future<void> pump(
    WidgetTester tester, {
    SaveSnapshot? snapshot,
    double width = 412,
    double textScale = 1.0,
    List<Override> extra = const [],
  }) async {
    await rig.pump(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => unawaited(
            saveAsNewPlaylist(
              ProviderScope.containerOf(context, listen: false),
              Navigator.of(context, rootNavigator: true).context,
              snapshot ?? _snapshot(),
            ),
          ),
          child: const Text('open'),
        ),
      ),
      width: width,
      textScale: textScale,
      extra: [onlineSavePlaylistProvider.overrideWithValue(saver), ...extra],
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }
}

Future<void> _answerPage(
  WidgetTester tester,
  _Rig r,
  List<String> ids, {
  String? next,
}) async {
  r.rig.client.details
      .lastWhere((c) => !c.answered)
      .answer(detailOk(tracks: ids, next: next));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

const _unanswered = NotFound(
  failed: {'yt': OnlineFailure(OnlineFailureKind.timeout)},
);

/// A save of [count] songs of a view-only source, the lookups answered by hand.
Future<(_Rig, SongMatcher)> _viewOnly(
  WidgetTester tester, {
  int count = 20,
  double width = 412,
  double textScale = 1.0,
  bool held = true,
  PlayMatchResult Function(String itemId)? answer,
}) async {
  final matcher = SongMatcher(answer)..hold = (_) => held;
  final r = _Rig(
    MenuRig(capabilities: const OnlineCapabilities(plays: false, album: true)),
  );
  await r.pump(
    tester,
    snapshot: SaveSnapshot(
      key: albumKey,
      title: 'After Hours',
      sourceName: 'Apple Music',
      cards: [for (var i = 0; i < count; i++) song('t$i')],
      next: null,
      total: count,
    ),
    width: width,
    textScale: textScale,
    extra: [
      playMatcherProvider.overrideWithValue(matcher),
      playingSourcesProvider.overrideWithValue(AsyncData([playingRow('yt')])),
      remoteSourcesProvider.overrideWithValue(RemoteSources.unknown),
    ],
  );
  return (r, matcher);
}

/// Answers the lookup that waits.
Future<void> _found(
  WidgetTester tester,
  SongMatcher matcher, [
  PlayMatchResult? result,
]) async {
  matcher.lookups.last.answer(
    result ?? Matched(SongMatcher.trackOf(matcher.songs.last.id)),
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('a view-only list counts the songs looked up, and a screen '
      'reader hears every tenth', (tester) async {
    final (_, matcher) = await _viewOnly(tester);
    expect(find.text(_en.onlineMatchProgress(0, 20)), findsOneWidget);
    for (var i = 1; i <= 11; i++) {
      await _found(tester, matcher);
      expect(find.text(_en.onlineMatchProgress(i, 20)), findsOneWidget);
      expect(
        find.bySemanticsLabel(_en.onlineMatchProgress(i < 10 ? 0 : 10, 20)),
        findsOneWidget,
      );
    }
  });

  testWidgets('a view-only list is saved as its versions, says how many are '
      'left out, and undoes', (tester) async {
    final (r, matcher) = await _viewOnly(tester, count: 5);
    for (var i = 0; i < 5; i++) {
      await _found(tester, matcher, switch (i) {
        1 => const NotFound(),
        3 => _unanswered,
        _ => null,
      });
    }
    await tester.pumpAndSettle();

    expect(r.saver.saved, isEmpty);
    expect(r.saver.savedTracks.single.ids, [
      for (final i in [0, 2, 4]) SongMatcher.trackOf('$i'),
    ]);
    expect(
      find.text(
        '${_en.onlineMatchSaved(3)} ${_en.onlineMatchSkipped(1)} '
        '${_en.onlineMatchUnreached(1)}',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text(_en.libraryMenuUndo));
    await tester.pumpAndSettle();
    expect(r.saver.undone, hasLength(1));
  });

  testWidgets('no song has a version: nothing is saved', (tester) async {
    final (r, matcher) = await _viewOnly(tester, count: 2);
    await _found(tester, matcher, const NotFound());
    await _found(tester, matcher, const NotFound());
    await tester.pumpAndSettle();
    expect(r.saver.savedTracks, isEmpty);
    expect(find.text(_en.onlineSaveNothing), findsOneWidget);
  });

  testWidgets(
    'Cancel saves nothing and says so; a late answer writes nothing',
    (tester) async {
      final (r, matcher) = await _viewOnly(tester, count: 3);
      await _found(tester, matcher);
      await tester.tap(find.text(_en.onlineSaveCancel));
      await tester.pumpAndSettle();
      expect(matcher.lookups.last.cancelled, isTrue);
      await _found(tester, matcher);
      await tester.pumpAndSettle();
      expect(matcher.songs, hasLength(2));
      expect(r.saver.savedTracks, isEmpty);
      expect(find.text(_en.onlineSaveCancelled), findsOneWidget);
    },
  );

  testWidgets('a failure shows why, and Try again goes on from that song', (
    tester,
  ) async {
    final (r, matcher) = await _viewOnly(tester, count: 2);
    await _found(tester, matcher);
    await _found(tester, matcher, const Offline());
    expect(find.text(_en.onlineOfflineTitle), findsOneWidget);
    await tester.tap(find.text(_en.onlineRetry));
    await tester.pump();
    await tester.pump();
    expect(matcher.ids, ['t0', 't1', 't1']);
    await _found(tester, matcher);
    await tester.pumpAndSettle();
    expect(r.saver.savedTracks.single.ids, hasLength(2));
  });

  testWidgets('the view-only dialog fits a narrow phone at 200 % text', (
    tester,
  ) async {
    final (_, matcher) = await _viewOnly(tester, width: 360, textScale: 2);
    expect(find.text(_en.onlineMatchBody('After Hours')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _found(tester, matcher, const Offline());
    expect(tester.takeException(), isNull);
  });

  for (final how in ['esc', 'back', 'scrim']) {
    testWidgets('$how on the view-only dialog stops the lookups', (
      tester,
    ) async {
      final (r, matcher) = await _viewOnly(tester, count: 3);
      switch (how) {
        case 'esc':
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        case 'back':
          await tester.binding.handlePopRoute();
        default:
          await tester.tapAt(const Offset(4, 4));
      }
      await tester.pumpAndSettle();
      expect(matcher.lookups.single.cancelled, isTrue);
      await _found(tester, matcher);
      expect(matcher.songs, hasLength(1));
      expect(r.saver.savedTracks, isEmpty);
      expect(find.text(_en.onlineSaveCancelled), findsOneWidget);
    });
  }

  testWidgets('a wait for a resting source is said, and no longer once the '
      'lookups go on', (tester) async {
    final (_, matcher) = await _viewOnly(tester, count: 3);
    await _found(
      tester,
      matcher,
      NotFound(
        failed: {
          'yt': OnlineFailure(
            OnlineFailureKind.rateLimited,
            until: DateTime.now().add(const Duration(seconds: 60)),
          ),
        },
      ),
    );
    expect(find.text(_en.onlineMatchWaiting(1)), findsOneWidget);
    await tester.pump(const Duration(seconds: 61));
    expect(find.text(_en.onlineMatchWaiting(1)), findsNothing);
    expect(matcher.ids, ['t0', 't0']);
  });

  testWidgets('5 songs nobody answered for stop as a source error', (
    tester,
  ) async {
    final (_, matcher) = await _viewOnly(tester, count: 8);
    for (var i = 0; i < 5; i++) {
      await _found(tester, matcher, _unanswered);
    }
    expect(find.text(_en.onlineMatchSourceError), findsOneWidget);
    await tester.tap(find.text(_en.onlineRetry));
    await tester.pump();
    await tester.pump();
    expect(matcher.ids.last, 't0');
  });

  testWidgets('nothing taken because the source failed says so', (
    tester,
  ) async {
    final (r, matcher) = await _viewOnly(tester, count: 2);
    await _found(tester, matcher, _unanswered);
    await _found(tester, matcher, _unanswered);
    await tester.pumpAndSettle();
    expect(r.saver.savedTracks, isEmpty);
    expect(
      find.text('${_en.onlineSaveNothing}. ${_en.onlineMatchUnreached(2)}'),
      findsOneWidget,
    );
  });

  testWidgets(
    'a view-only list over 200 songs takes 200 and says how many were saved',
    (tester) async {
      final (r, _) = await _viewOnly(
        tester,
        count: 201,
        held: false,
        answer: (id) =>
            id == 't0' ? const NotFound() : Matched(SongMatcher.trackOf(id)),
      );
      await tester.pumpAndSettle();
      expect(r.saver.savedTracks.single.ids, hasLength(199));
      expect(
        find.text(
          '${_en.onlineMatchSaved(199)} ${_en.onlineMatchCapped(200)} '
          '${_en.onlineMatchSkipped(1)}',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets('no source that plays opens its own dialog', (tester) async {
    await _viewOnly(
      tester,
      count: 2,
      held: false,
      answer: (_) => const NoPlayer(),
    );
    await tester.pumpAndSettle();
    expect(find.text(_en.onlineMatchNoPlayerTitle), findsOneWidget);
    expect(find.text(_en.onlineSaveNothing), findsNothing);
  });

  testWidgets('a second run while one is open does nothing', (tester) async {
    final matcher = SongMatcher()..hold = (_) => true;
    final answers = <Object?>[];
    await MenuRig().pump(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () {
            for (var i = 0; i < 2; i++) {
              unawaited(
                matchAll(
                  context,
                  ProviderScope.containerOf(context, listen: false),
                  sourceId,
                  [song('t0')],
                  title: 'run $i',
                  name: 'After Hours',
                ).then(answers.add),
              );
            }
          },
          child: const Text('twice'),
        ),
      ),
      extra: [
        playMatcherProvider.overrideWithValue(matcher),
        playingSourcesProvider.overrideWithValue(AsyncData([playingRow('yt')])),
        remoteSourcesProvider.overrideWithValue(RemoteSources.unknown),
      ],
    );
    await tester.tap(find.text('twice'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('run 0'), findsOneWidget);
    expect(find.text('run 1'), findsNothing);
    expect(answers, [null]);
    expect(matcher.songs, hasLength(1));
  });

  testWidgets('progress counts songs against the total', (tester) async {
    final r = _Rig();
    await r.pump(tester);
    expect(find.text(_en.onlineSaveAsNewPlaylist), findsOneWidget);
    expect(
      find.text(_en.onlineSaveBody('After Hours', 'Audius')),
      findsOneWidget,
    );
    expect(find.text(_en.onlineSaveProgress(1, _total)), findsOneWidget);
    final bar = find.bySemanticsLabel(_en.onlineSaveBarLabel);
    expect(bar, findsOneWidget);
    expect(tester.getSemantics(bar).value, '0%');
    await _answerPage(tester, r, ['a', 'b'], next: 'p3');
    expect(find.text(_en.onlineSaveProgress(3, _total)), findsOneWidget);
    expect(tester.getSemantics(bar).value, '1%');
    expect(r.saver.saved, isEmpty);
  });

  testWidgets('a total over 1000 shows the cap line', (tester) async {
    final r = _Rig();
    await r.pump(tester, snapshot: _snapshot(total: 2400));
    expect(find.text(_en.onlineSaveCap(2400, 1000)), findsOneWidget);
    expect(find.text(_en.onlineSaveProgress(1, 1000)), findsOneWidget);
  });

  testWidgets('an unknown total says how many songs are loaded', (
    tester,
  ) async {
    final r = _Rig();
    await r.pump(tester, snapshot: _snapshot(total: null));
    expect(find.text(_en.onlineSaveProgressUnknown(1)), findsOneWidget);
    expect(find.textContaining('/'), findsNothing);
  });

  testWidgets('the last page closes the dialog and saves everything once', (
    tester,
  ) async {
    final r = _Rig();
    await r.pump(tester);
    await _answerPage(tester, r, ['a', 'b']);
    await tester.pumpAndSettle();
    expect(find.text(_en.onlineSaveAsNewPlaylist), findsNothing);
    expect(r.saver.saved.single.ids, ['t0', 'a', 'b']);
    // The name a title that cleans to nothing falls back to.
    expect(r.saver.saved.single.fallback, 'Album · Audius');
    expect(find.text(_en.onlineSaved('After Hours', 3)), findsOneWidget);
  });

  testWidgets('a source that stops early says there was more', (tester) async {
    final r = _Rig();
    await r.pump(tester, snapshot: _snapshot(pages: maxPagedPages - 1));
    await _answerPage(tester, r, ['a'], next: 'p51');
    await tester.pumpAndSettle();
    expect(
      find.text(_en.onlineSavedCutShort('After Hours', 2)),
      findsOneWidget,
    );
  });

  testWidgets('a save cut at the cap says so and keeps the undo', (
    tester,
  ) async {
    final r = _Rig();
    await r.pump(
      tester,
      snapshot: SaveSnapshot(
        key: albumKey,
        title: 'After Hours',
        sourceName: 'Audius',
        cards: [for (var i = 0; i < 1001; i++) song('t$i')],
        total: 1500,
      ),
    );
    await tester.pumpAndSettle();
    expect(r.saver.saved.single.ids.length, 1000);
    expect(
      find.text(_en.onlineSavedCapped('After Hours', 1000)),
      findsOneWidget,
    );
    expect(find.text(_en.onlineSaved('After Hours', 1000)), findsNothing);
    await tester.tap(find.text(_en.libraryMenuUndo));
    await tester.pumpAndSettle();
    expect(r.saver.undone, hasLength(1));
    expect(r.saver.undone.single.uid, 'uid-1');
    expect(r.saver.undone.single.addedToLibrary, const [TrackId(1)]);
    expect(find.text(_en.onlineSaveUndone), findsOneWidget);
  });

  testWidgets('undo returning false announces failure instead of deleted', (
    tester,
  ) async {
    final r = _Rig();
    r.saver.undoReturns = false;
    await r.pump(
      tester,
      snapshot: SaveSnapshot(
        key: albumKey,
        title: 'After Hours',
        sourceName: 'Audius',
        cards: [song('t0'), song('t1')],
        total: 2,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(_en.libraryMenuUndo));
    await tester.pumpAndSettle();
    expect(r.saver.undone, hasLength(1));
    expect(r.saver.undone.single.addedToLibrary, const [TrackId(1)]);
    expect(find.text(_en.plScreensDeleteFailed), findsOneWidget);
    expect(find.text(_en.onlineSaveUndone), findsNothing);
  });

  testWidgets('a list that fits at the cap keeps the plain text', (
    tester,
  ) async {
    final r = _Rig();
    await r.pump(
      tester,
      snapshot: SaveSnapshot(
        key: albumKey,
        title: 'After Hours',
        sourceName: 'Audius',
        cards: [for (var i = 0; i < 1000; i++) song('t$i')],
        total: 1000,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(_en.onlineSaved('After Hours', 1000)), findsOneWidget);
  });

  testWidgets('paging stopped at the cap with more offered says so, whatever '
      'the total', (tester) async {
    final r = _Rig();
    await r.pump(tester, snapshot: _snapshot(total: 1000));
    await _answerPage(tester, r, [
      for (var i = 1; i < 1000; i++) 't$i',
    ], next: 'p3');
    await tester.pumpAndSettle();
    expect(
      find.text(_en.onlineSavedCapped('After Hours', 1000)),
      findsOneWidget,
    );
  });

  testWidgets('an artist save pages its rows first, then adds the section '
      'tracks the pages did not bring', (tester) async {
    final r = _Rig();
    await r.pump(
      tester,
      snapshot: SaveSnapshot(
        key: artistKey,
        title: 'The Weeknd',
        sourceName: 'Audius',
        cards: [song('t0')],
        next: 'p2',
        seenNext: {'p2'},
        // `s1` also comes on page 2: it must not end paging.
        tail: [song('s1'), song('x'), song('t0')],
      ),
    );
    await _answerPage(tester, r, ['s1', 'a'], next: 'p3');
    expect(r.rig.client.details.where((c) => !c.answered), hasLength(1));
    await _answerPage(tester, r, ['b']);
    await tester.pumpAndSettle();
    expect(r.saver.saved.single.ids, ['t0', 's1', 'a', 'b', 'x']);
  });

  testWidgets('Cancel writes nothing, cancels the run and says so', (
    tester,
  ) async {
    final r = _Rig();
    await r.pump(tester);
    await tester.tap(find.text(_en.onlineSaveCancel));
    await tester.pumpAndSettle();
    expect(r.rig.client.details.single.cancel.isCancelled, isTrue);
    expect(r.saver.saved, isEmpty);
    expect(find.text(_en.onlineSaveCancelled), findsOneWidget);
  });

  testWidgets('Esc, Back and the scrim each close it without saving', (
    tester,
  ) async {
    for (final how in ['esc', 'back', 'scrim']) {
      final r = _Rig();
      await r.pump(tester);
      switch (how) {
        case 'esc':
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        case 'back':
          await tester.binding.handlePopRoute();
        default:
          await tester.tapAt(const Offset(4, 4));
      }
      await tester.pumpAndSettle();
      expect(find.text(_en.onlineSaveAsNewPlaylist), findsNothing, reason: how);
      expect(r.rig.client.details.single.cancel.isCancelled, isTrue);
      expect(r.saver.saved, isEmpty, reason: how);
      expect(find.text(_en.onlineSaveCancelled), findsOneWidget, reason: how);
      // The page under the dialog stays.
      expect(find.text('open'), findsOneWidget, reason: how);
    }
  });

  testWidgets('Cancel and the last page in one frame pop the dialog once and '
      'save nothing', (tester) async {
    final r = _Rig();
    await r.pump(tester);
    await tester.tap(find.text(_en.onlineSaveCancel));
    r.rig.client.details.single.answer(detailOk(tracks: ['a']));
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget, reason: 'the page stays');
    expect(find.text(_en.onlineSaveAsNewPlaylist), findsNothing);
    expect(r.saver.saved, isEmpty);
    expect(find.text(_en.onlineSaveCancelled), findsOneWidget);
  });

  testWidgets('a 429 shows its text and Stopped at, Retry starts again from '
      'the rows loaded at open', (tester) async {
    final r = _Rig();
    await r.pump(tester);
    await _answerPage(tester, r, ['a'], next: 'p3');
    r.rig.client.details
        .lastWhere((c) => !c.answered)
        .answer(
          const OnlineFailed(OnlineFailure(OnlineFailureKind.rateLimited)),
        );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text(_en.onlineSaveRateLimited('Audius')), findsOneWidget);
    expect(find.text(_en.onlineSaveStopped(2, _total)), findsOneWidget);
    expect(find.text(_en.onlineSaveClose), findsOneWidget);
    await tester.tap(find.text(_en.onlineRetry));
    await tester.pump();
    expect(r.rig.client.details.last.next, 'p2');
    expect(find.text(_en.onlineSaveProgress(1, _total)), findsOneWidget);
    await _answerPage(tester, r, ['z']);
    await tester.pumpAndSettle();
    expect(r.saver.saved.single.ids, ['t0', 'z']);
  });

  testWidgets('another failure uses the plain text; closing it keeps nothing', (
    tester,
  ) async {
    final r = _Rig();
    await r.pump(tester, snapshot: _snapshot(total: null));
    r.rig.client.details.single.answer(
      const OnlineFailed(OnlineFailure(OnlineFailureKind.server)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text(_en.onlineSaveFailed('Audius')), findsOneWidget);
    expect(find.text(_en.onlineSaveStoppedUnknown(1)), findsOneWidget);
    await tester.tap(find.text(_en.onlineSaveClose));
    await tester.pumpAndSettle();
    expect(r.saver.saved, isEmpty);
    expect(find.text(_en.onlineSaveNothing), findsOneWidget);
  });

  testWidgets('Esc after a failure also says nothing was saved', (
    tester,
  ) async {
    final r = _Rig();
    await r.pump(tester);
    r.rig.client.details.single.answer(
      const OnlineFailed(OnlineFailure(OnlineFailureKind.server)),
    );
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text(_en.onlineSaveNothing), findsOneWidget);
    expect(r.saver.saved, isEmpty);
  });

  testWidgets('the error layout fits 320 dp at 200 % text', (tester) async {
    final r = _Rig();
    await r.pump(tester, width: 320, textScale: 2.0);
    r.rig.client.details.single.answer(
      const OnlineFailed(OnlineFailure(OnlineFailureKind.rateLimited)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
    final closeBtn = find.text(_en.onlineSaveClose);
    final retryBtn = find.text(_en.onlineRetry);
    expect(closeBtn, findsOneWidget);
    expect(retryBtn, findsOneWidget);
    expect(closeBtn.hitTestable(), findsOneWidget);
    expect(retryBtn.hitTestable(), findsOneWidget);
  });

  testWidgets('a plugin that is locked while loading fails the save', (
    tester,
  ) async {
    final r = _Rig();
    await r.pump(tester);
    final container = ProviderScope.containerOf(
      tester.element(find.text('open')),
    );
    container.read(testScripts.notifier).set(const SourceLocked());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(r.rig.client.details.single.cancel.isCancelled, isTrue);
    expect(find.text(_en.onlineSaveFailed('Audius')), findsOneWidget);
    expect(r.saver.saved, isEmpty);
  });

  group('album card', () {
    const album = OnlineCard(
      kind: OnlineCardKind.album,
      id: 'alb-1',
      title: 'After Hours',
    );

    Future<_Rig> open(WidgetTester tester) async {
      final r = _Rig();
      await r.rig.pump(
        tester,
        Center(
          child: SizedBox(
            width: 180,
            height: 260,
            child: OnlineCardTile(card: album, listKey: _listKey),
          ),
        ),
        extra: [onlineSavePlaylistProvider.overrideWithValue(r.saver)],
      );
      await tester.longPress(find.text(album.title));
      await settleMenu(tester);
      await tester.tap(find.text(_en.onlineSaveAsPlaylist));
      await tester.pump();
      return r;
    }

    testWidgets('one run, then saves at once when there is no next page', (
      tester,
    ) async {
      final r = await open(tester);
      expect(r.rig.client.details.single.role, 'album');
      r.rig.client.details.single.answer(detailOk(tracks: ['a', 'b']));
      await tester.pumpAndSettle();
      expect(r.saver.saved.single.ids, ['a', 'b']);
      expect(find.text(_en.onlineSaved('After Hours', 2)), findsOneWidget);
    });

    testWidgets('a next page opens the dialog seeded with that answer', (
      tester,
    ) async {
      final r = await open(tester);
      r.rig.client.details.single.answer(
        detailOk(tracks: ['a', 'b'], next: 'p2'),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text(_en.onlineSaveAsNewPlaylist), findsOneWidget);
      expect(find.text(_en.onlineSaveProgressUnknown(2)), findsOneWidget);
      expect(r.rig.client.details.last.next, 'p2');
      await _answerPage(tester, r, ['c']);
      await tester.pumpAndSettle();
      expect(r.saver.saved.single.ids, ['a', 'b', 'c']);
    });

    testWidgets('a failed album run says it could not save', (tester) async {
      final r = await open(tester);
      r.rig.client.details.single.answer(
        const OnlineFailed(OnlineFailure(OnlineFailureKind.server)),
      );
      await tester.pumpAndSettle();
      expect(find.text(_en.playlistSaveFailed), findsOneWidget);
      expect(r.saver.saved, isEmpty);
    });
  });

  group('saveToLibrary paged dialog', () {
    Future<_Rig> openLib(
      WidgetTester tester, {
      SaveSnapshot? snapshot,
      double width = 412,
      double textScale = 1.0,
    }) async {
      final r = _Rig();
      await r.rig.pump(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => unawaited(
              saveToLibrary(
                ProviderScope.containerOf(context, listen: false),
                Navigator.of(context, rootNavigator: true).context,
                snapshot ?? _snapshot(),
              ),
            ),
            child: const Text('open-lib'),
          ),
        ),
        width: width,
        textScale: textScale,
      );
      await tester.tap(find.text('open-lib'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      return r;
    }

    testWidgets(
      'shows Add to library title, body, cap line, and saves uncapped',
      (tester) async {
        final r = await openLib(tester, snapshot: _snapshot(total: 2400));
        expect(find.text(_en.libraryMenuAddToLibrary), findsOneWidget);
        expect(
          find.text(_en.onlineAddToLibraryBody('After Hours', 'Audius')),
          findsOneWidget,
        );
        expect(
          find.text(_en.onlineAddToLibraryCap(2400, 1000)),
          findsOneWidget,
        );

        await _answerPage(tester, r, ['a', 'b']);
        await tester.pumpAndSettle();
        expect(r.rig.writer.savedItems.single.ids, ['t0', 'a', 'b']);
        expect(r.rig.writer.savedItems.single.complete, isTrue);
        expect(r.rig.writer.savedItems.single.capped, isFalse);
        expect(
          find.text(_en.libraryAddedPagedToLibrary(3, 'After Hours')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'hitting 1000 cap saves with capped=true, complete=false, and capped toast',
      (tester) async {
        final r = await openLib(tester, snapshot: _snapshot(total: 1500));
        await _answerPage(tester, r, [
          for (var i = 1; i <= 1100; i++) 't$i',
        ], next: 'p3');
        await tester.pumpAndSettle();
        final call = r.rig.writer.savedItems.single;
        expect(call.ids, hasLength(1000));
        expect(call.capped, isTrue);
        expect(call.complete, isFalse);
        expect(
          find.text(_en.libraryAddedCappedToLibrary('After Hours', 1000)),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'early stop on repeated token passes complete=false to saveItem',
      (tester) async {
        final r = await openLib(
          tester,
          snapshot: _snapshot(seenNext: const {'p2'}),
        );
        await _answerPage(tester, r, ['a', 'b'], next: 'p2');
        await tester.pumpAndSettle();
        final call = r.rig.writer.savedItems.single;
        expect(call.ids, ['t0', 'a', 'b']);
        expect(call.capped, isFalse);
        expect(call.complete, isFalse);
      },
    );

    testWidgets('early stop on page limit passes complete=false to saveItem', (
      tester,
    ) async {
      final r = await openLib(
        tester,
        snapshot: _snapshot(pages: maxPagedPages - 1),
      );
      await _answerPage(tester, r, ['a'], next: 'p51');
      await tester.pumpAndSettle();
      final call = r.rig.writer.savedItems.single;
      expect(call.ids, ['t0', 'a']);
      expect(call.capped, isFalse);
      expect(call.complete, isFalse);
    });

    testWidgets('Cancel writes nothing and shows library cancelled toast', (
      tester,
    ) async {
      final r = await openLib(tester);
      await tester.tap(find.text(_en.onlineSaveCancel));
      await tester.pumpAndSettle();
      expect(r.rig.writer.savedItems, isEmpty);
      expect(find.text(_en.onlineAddToLibraryCancelled), findsOneWidget);
    });

    testWidgets(
      'failure shows library error text, fits 320 dp at 200 % text, Close shows nothing added',
      (tester) async {
        final r = await openLib(tester, width: 320, textScale: 2.0);
        r.rig.client.details.single.answer(
          const OnlineFailed(OnlineFailure(OnlineFailureKind.rateLimited)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(tester.takeException(), isNull);
        expect(
          find.text(_en.onlineAddToLibraryRateLimited('Audius')),
          findsOneWidget,
        );
        expect(find.text(_en.onlineSaveClose).hitTestable(), findsOneWidget);
        expect(find.text(_en.onlineRetry).hitTestable(), findsOneWidget);
        await tester.tap(find.text(_en.onlineSaveClose));
        await tester.pumpAndSettle();
        expect(r.rig.writer.savedItems, isEmpty);
        expect(find.text(_en.onlineAddToLibraryNothing), findsOneWidget);
      },
    );
  });
}
