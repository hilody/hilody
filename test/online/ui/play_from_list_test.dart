import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/media/domain/play_context.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/domain/contract/online_capabilities.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/domain/contract/online_page.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody/src/online/domain/match/play_result.dart';
import 'package:hilody/src/online/state/actions/online_fetch_play.dart';
import 'package:hilody/src/online/state/match/list_feeder.dart';
import 'package:hilody/src/online/state/match/match_states.dart';
import 'package:hilody/src/online/state/search/online_play.dart';
import 'package:hilody/src/online/state/search/online_search_state.dart';
import 'package:hilody/src/online/ui/menus/online_card_fetch.dart';
import 'package:hilody/src/online/ui/search/play_feedback.dart';
import 'package:hilody/src/playback/domain/queue_state.dart';
import 'package:hilody/src/plugins/data/run/run_cancel.dart';
import 'package:hilody/src/plugins/state/remote_sources_provider.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'detail/detail_support.dart' as detail;
import 'match/match_ui_support.dart'
    show
        FakeMatcher,
        FakePlaybackCommands,
        PlayTracksCall,
        matchOverrides,
        noPlayQueue,
        remoteYouTube,
        version;
import 'online_ui_support.dart';
import 'results_test_support.dart';

Future<FakePlay> _open(
  WidgetTester tester, {
  OnlinePlayResult result = OnlinePlayResult.played,
  Map<String, TrackId> upserted = const {},
}) async {
  final play = FakePlay()
    ..result = result
    ..upserted = upserted;
  await pumpOnline(
    tester,
    location: resultsLocation,
    search: FakeSearch(resultsOf(rows: 6), searchKey),
    overrides: resultsOverrides(play),
  );
  return play;
}

class _FakeLoader implements OnlineCardLoader {
  /// Holds the answer until completed.
  Completer<void>? gate;

  @override
  Future<OnlineResult<List<OnlineCard>>> load(
    String installId,
    OnlineCardKind kind,
    String id, {
    required RunCancel cancel,
  }) async {
    await gate?.future;
    return OnlineOk(songs(50));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeFeeder implements ListFeeder {
  final plays = <({List<String> ids, bool shuffle, OnlinePlayPage? page})>[];

  final follows = <({PlayContext owner, List<String> ids})>[];

  @override
  void follow(PlayContext owner, List<MatchSong> rest) =>
      follows.add((owner: owner, ids: [for (final s in rest) s.key.itemId]));

  @override
  Future<MatchOutcome> playAll(
    List<MatchSong> songs, {
    required String sourceName,
    OnlinePlayPage? page,
    bool shuffle = false,
  }) async {
    plays.add((
      ids: [for (final s in songs) s.key.itemId],
      shuffle: shuffle,
      page: page,
    ));
    return const MatchPlayed(true);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A page over a view-only source, to call [playViewOnlyCards] from.
Future<BuildContext> _viewOnlyPage(
  WidgetTester tester,
  _FakeFeeder feeder,
  FakeMatcher matcher,
  FakePlaybackCommands commands, {
  PlayQueue? queue,
  List<Override> overrides = const [],
}) async {
  late BuildContext page;
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        ...matchOverrides(matcher, commands, queue: queue),
        listFeederProvider.overrideWithValue(feeder),
        ...overrides,
      ],
      child: MaterialApp(
        theme: buildHilodyTheme(brightness: Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) {
              page = context;
              return const SizedBox();
            },
          ),
        ),
      ),
    ),
  );
  return page;
}

Future<bool> _play(BuildContext page, {int? tapped}) => playViewOnlyCards(
  page,
  installId: 'audius',
  cards: songs(50),
  tapped: tapped,
  sourceName: 'Apple Music',
  mounted: () => page.mounted,
);

void main() {
  final all = [for (final c in songs(50)) c.id];

  for (final unsure in [false, true]) {
    testWidgets('a tapped song${unsure ? ', picked in the sheet,' : ''} is '
        'followed by the rows after it', (tester) async {
      final feeder = _FakeFeeder();
      final matcher = FakeMatcher();
      final commands = FakePlaybackCommands();
      final page = await _viewOnlyPage(tester, feeder, matcher, commands);
      final done = _play(page, tapped: 5);
      await tester.pump();
      matcher.lookups.single.answer(
        unsure
            ? Unsure([version('yt', 'Hello', ms: 260000)])
            : const Matched(TrackId(7)),
      );
      await tester.pumpAndSettle();
      if (unsure) {
        await tester.tap(find.text('Hello'));
        await tester.pumpAndSettle();
      }
      expect(await done, isTrue);
      expect(feeder.follows.single.ids, all.sublist(6));
      // Appended to exactly the queue the tapped song started.
      final started = commands.calls.single as PlayTracksCall;
      expect(feeder.follows.single.owner, same(started.context));
    });
  }

  for (final tapped in [null, 5]) {
    testWidgets(
      'with the player shuffling, ${tapped == null ? 'Play all' : 'a '
                'tap'} keeps its first song and mixes all the others',
      (tester) async {
        final feeder = _FakeFeeder();
        final matcher = FakeMatcher();
        final page = await _viewOnlyPage(
          tester,
          feeder,
          matcher,
          FakePlaybackCommands(),
          queue: (
            context: () => null,
            state: () => const QueueState(shuffled: true),
            changes: () => const Stream.empty(),
            pauses: () => 0,
          ),
        );
        final done = _play(page, tapped: tapped);
        await tester.pump();
        if (tapped != null) {
          matcher.lookups.single.answer(const Matched(TrackId(7)));
          await tester.pumpAndSettle();
        }
        await done;
        final first = all[tapped ?? 0];
        final others = [...all]..remove(first);
        final got = tapped == null
            ? feeder.plays.single.ids
            : [matcher.lookups.single.key.itemId, ...feeder.follows.single.ids];
        expect(got.first, first);
        expect(got.sublist(1), unorderedEquals(others));
        expect(got.sublist(1), isNot(others));
      },
    );
  }

  testWidgets('▶ on an album page feeds the list', (tester) async {
    final feeder = _FakeFeeder();
    final h = await detail.pumpDetail(
      tester,
      capabilities: const OnlineCapabilities(plays: false, album: true),
      overrides: [
        listFeederProvider.overrideWithValue(feeder),
        playQueueProvider.overrideWithValue(noPlayQueue),
        matchedTracksProvider(sourceId)
            .overrideWith((ref) => Stream.value(const {})),
        remoteSourcesProvider.overrideWithValue(remoteYouTube),
      ],
    );
    await h.answer(
      tester,
      detail.answerWith(tracks: [detail.albumSong(0), detail.albumSong(1)]),
    );
    await tester.tap(find.byIcon(KIcons.play));
    await tester.pumpAndSettle();
    expect(feeder.plays.single.ids, ['t0', 't1']);
    expect(feeder.plays.single.page?.kind, OnlineCardKind.album);
    expect(h.play.calls, isEmpty);
  });

  for (final shuffle in [false, true]) {
    testWidgets('▶ of a view-only playlist card feeds the list, '
        'shuffle $shuffle', (tester) async {
      final feeder = _FakeFeeder();
      final commands = FakePlaybackCommands();
      final action = FakePlay();
      late ProviderContainer container;
      late BuildContext page;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...matchOverrides(FakeMatcher(), commands),
            listFeederProvider.overrideWithValue(feeder),
            onlineCardLoaderProvider.overrideWithValue(_FakeLoader()),
            onlinePlayActionProvider.overrideWithValue(action),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Builder(
                builder: (context) {
                  page = context;
                  container = ProviderScope.containerOf(context);
                  return const SizedBox();
                },
              ),
            ),
          ),
        ),
      );
      await playDetailCard(
        container,
        page,
        installId: 'audius',
        sourceName: 'Apple Music',
        card: const OnlineCard(
          kind: OnlineCardKind.playlist,
          id: 'p1',
          title: 'Top 50',
        ),
        cancel: RunCancel(),
        shuffle: shuffle,
      );

      final play = feeder.plays.single;
      expect(play.shuffle, shuffle);
      expect(play.page, (kind: OnlineCardKind.playlist, title: 'Top 50'));
      final inOrder = [for (final c in songs(50)) c.id];
      expect(play.ids, unorderedEquals(inOrder));
      expect(play.ids, shuffle ? isNot(inOrder) : inOrder);
      // Nothing of a view-only source is written or played as a row.
      expect(action.calls, isEmpty);
      expect(commands.calls, isEmpty);
    });
  }

  testWidgets('a pause while a card is fetched gives its list up', (
    tester,
  ) async {
    var pauses = 0;
    final feeder = _FakeFeeder();
    final loader = _FakeLoader()..gate = Completer<void>();
    final page = await _viewOnlyPage(
      tester,
      feeder,
      FakeMatcher(),
      FakePlaybackCommands(),
      queue: (
        context: () => null,
        state: () => const QueueState(),
        changes: () => const Stream.empty(),
        pauses: () => pauses,
      ),
      overrides: [
        onlineCardLoaderProvider.overrideWithValue(loader),
        onlinePlayActionProvider.overrideWithValue(FakePlay()),
      ],
    );
    final done = playDetailCard(
      ProviderScope.containerOf(page),
      page,
      installId: 'audius',
      sourceName: 'Apple Music',
      card: const OnlineCard(
        kind: OnlineCardKind.playlist,
        id: 'p1',
        title: 'Top 50',
      ),
      cancel: RunCancel(),
    );
    pauses++;
    loader.gate!.complete();
    await tester.pump();
    await done;
    expect(feeder.plays, isEmpty);
  });

  testWidgets('a row plays the page from that row, top card first', (
    tester,
  ) async {
    final play = await _open(tester);
    await tester.tap(find.text('Shape of You 3'));
    await tester.pumpAndSettle();
    final call = play.calls.single;
    expect(call.installId, sourceId);
    expect(call.source, 'Audius');
    expect(call.cards.map((c) => c.id), [
      'top',
      // "Tất cả" lists five of the six songs: only those are queued.
      for (var i = 0; i < 5; i++) 's$i',
    ]);
    // The top card is the first of the queue, so row 3 is at 4.
    expect(call.tapped, 4);
    // A search list is the plugin's, not an album's.
    expect(call.page, isNull);
  });

  testWidgets('the top card Phát plays from the top', (tester) async {
    final play = await _open(tester);
    await tester.tap(find.text('Phát'));
    await tester.pumpAndSettle();
    expect(play.calls.single.tapped, 0);
  });

  testWidgets('a refused or failed play says so', (tester) async {
    for (final result in [OnlinePlayResult.refused, OnlinePlayResult.failed]) {
      final play = await _open(tester, result: result);
      await tester.tap(find.text('Starboy 2'));
      await tester.pumpAndSettle();
      expect(play.calls, hasLength(1));
      expect(find.text('Không phát được'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a played row is remembered for the playing mark', (
    tester,
  ) async {
    final play = await _open(tester, upserted: {'s2': const TrackId(5)});
    await tester.tap(find.text('Starboy 2'));
    await tester.pumpAndSettle();
    expect(play.calls, hasLength(1));
    expect(find.text('Không phát được'), findsNothing);
    final container = ProviderScope.containerOf(
      tester.element(find.text('Starboy 2')),
    );
    expect(container.read(playedIdsProvider(const SearchListKey(searchKey))), {
      's2': const TrackId(5),
    });
  });

  testWidgets('an id in the top card and the list counts once, first wins', (
    tester,
  ) async {
    final play = FakePlay();
    final base = resultsOf(rows: 2);
    final view = SearchResults(
      sections: [
        base.sections[0],
        PageSection(
          title: 'Tracks',
          layout: SectionLayout.list,
          cards: [topSong, ...songs(2)],
        ),
      ],
      pagingSection: 1,
      rowsLoaded: 3,
    );
    await pumpOnline(
      tester,
      location: resultsLocation,
      search: FakeSearch(view, searchKey),
      overrides: resultsOverrides(play),
    );
    // The top card's song is not listed again under it.
    await tester.tap(find.text('Blinding Lights'));
    await tester.pumpAndSettle();
    expect(play.calls.single.cards.map((c) => c.id), ['top', 's0', 's1']);
    expect(play.calls.single.tapped, 0);
  });
}
