import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/library/domain/playlists/playlist_ids.dart';
import 'package:hilody/src/library/ui/library_locations.dart';
import 'package:hilody/src/online/data/link/link_pattern_match.dart';
import 'package:hilody/src/online/data/run/online_browse_client.dart';
import 'package:hilody/src/online/domain/contract/declared_scripts.dart';
import 'package:hilody/src/online/domain/contract/online_capabilities.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/domain/contract/source_scripts.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody/src/online/domain/link/pasted_link.dart';
import 'package:hilody/src/online/state/link/link_pattern_provider.dart';
import 'package:hilody/src/online/state/search/online_play.dart';
import 'package:hilody/src/online/ui/rows/online_card_row.dart';
import 'package:hilody/src/online/ui/rows/online_card_tile.dart';
import 'package:hilody/src/online/ui/search/online_link_page.dart';
import 'package:hilody/src/online/ui/search/online_locations.dart';
import 'package:hilody/src/online/ui/search/open_results.dart';
import 'package:hilody/src/online/ui/states/results_skeleton.dart';
import 'package:hilody/src/playback/state/now_playing_panel.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/plugins/data/run/run_cancel.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:material_ui/material_ui.dart';

import '../library/ui/support/ui_harness.dart' show unmountApp;
import '../online/state/browse/browse_test_support.dart' show testScripts;
import '../online/ui/results_test_support.dart' show FakePlay;
import '../support/bottom_bar_finders.dart';
import 'online_over_tabs_support.dart';

const _url = 'https://music.example.com/x';
final _favorites = LibraryLocations.playlist(PlaylistUids.favorites);

/// Holds `resolve` until a test lets it answer.
class _LinkBrowse extends InstantBrowse {
  final answers = <Completer<OnlineResult<OnlineCard>>>[];

  @override
  Future<OnlineResult<OnlineCard>> resolve(
    DeclaredScripts scripts,
    CheckedLink link, {
    required RunCancel cancel,
    AiRunOptions? aiOptions,
  }) {
    final answer = Completer<OnlineResult<OnlineCard>>();
    answers.add(answer);
    return answer.future;
  }
}

/// Answers [end] once a test opens [gate].
class _SlowPlay extends FakePlay {
  _SlowPlay([this.end = OnlinePlayResult.failed]);

  final OnlinePlayResult end;
  final gate = Completer<void>();

  @override
  Future<OnlinePlayResult> playFrom(
    String installId,
    String sourceName,
    List<OnlineCard> cards,
    int? tapped, {
    bool shuffle = false,
    OnlinePlayPage? page,
    void Function(Map<String, TrackId> idsByCard)? onUpserted,
    bool Function()? cancelled,
  }) async {
    await gate.future;
    return end;
  }
}

/// Whether the player has a song.
class _HasTrack extends Notifier<bool> {
  @override
  bool build() => false;
  void set(bool value) => state = value;
}

final _hasTrack = NotifierProvider<_HasTrack, bool>(_HasTrack.new);

typedef _Rig = ({OverTabsRig tabs, _LinkBrowse browse, FakePlay play});

/// The app on Favorites (a tab other than Trực tuyến).
Future<_Rig> _pump(
  WidgetTester tester, {
  OnlineCapabilities? capabilities,
  bool wide = false,
  FakePlay? player,
}) async {
  final browse = _LinkBrowse();
  final play = player ?? FakePlay();
  final tabs = await pumpOverTabs(
    tester,
    wide: wide,
    browse: browse,
    capabilities:
        capabilities ??
        const OnlineCapabilities(
          album: true,
          artist: true,
          playlist: true,
          resolve: true,
        ),
    overrides: [
      linkPatternProvider(sourceId).overrideWithValue('example'),
      linkMatcherProvider.overrideWithValue(
        (String p, String i, {LinkMatchHandle? handle}) async => true,
      ),
      onlinePlayActionProvider.overrideWithValue(play),
      hasCurrentTrackProvider.overrideWith((ref) => ref.watch(_hasTrack)),
    ],
  );
  await tabs.go(_favorites);
  return (tabs: tabs, browse: browse, play: play);
}

// Frames only, never settle: the skeleton may animate for ever.
Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _open(WidgetTester tester, _Rig rig) async {
  openOnlineLink(tester.element(rig.tabs.favoritesPage), sourceId, _url);
  await _frames(tester);
}

Future<void> _answer(
  WidgetTester tester,
  _Rig rig,
  OnlineCardKind kind, {
  String title = 'After Hours',
}) async {
  rig.browse.answers.last.complete(
    OnlineOk(OnlineCard(kind: kind, id: 'id-1', title: title)),
  );
  await _frames(tester);
}

/// Cards of the link page itself (the page it opens has rows of its own).
Finder get _cards => find.descendant(
  of: _linkPage,
  matching: find.byWidgetPredicate(
    (w) => w is OnlineCardTile || w is OnlineCardRow,
    skipOffstage: false,
  ),
  skipOffstage: false,
);

Finder get _linkPage => find.byType(OnlineLinkPage, skipOffstage: false);

void main() {
  for (final (kind, location) in [
    (OnlineCardKind.album, OnlineLocations.album(sourceId, 'id-1')),
    (OnlineCardKind.playlist, OnlineLocations.playlist(sourceId, 'id-1')),
    (OnlineCardKind.artist, OnlineLocations.artist(sourceId, 'id-1')),
  ]) {
    testWidgets('a ${kind.name} link becomes its page, with no card seen', (
      tester,
    ) async {
      final rig = await _pump(tester);
      await _open(tester, rig);
      expect(find.byType(ResultsSkeleton), findsOneWidget);

      rig.browse.answers.single.complete(
        OnlineOk(OnlineCard(kind: kind, id: 'id-1', title: 'After Hours')),
      );
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        expect(_cards, findsNothing);
      }
      expect(rig.tabs.pushed, [location]);
      expect(_linkPage, findsNothing);

      await rig.tabs.back();
      expect(rig.tabs.base, _favorites);
      expect(rig.tabs.pushed, isEmpty);
      await unmountApp(tester);
    });
  }

  testWidgets('wide: Back from the opened album skips the link page', (
    tester,
  ) async {
    final rig = await _pump(tester, wide: true);
    await _open(tester, rig);
    await _answer(tester, rig, OnlineCardKind.album);
    expect(rig.tabs.pushed, [OnlineLocations.album(sourceId, 'id-1')]);

    await rig.tabs.back();
    expect(rig.tabs.base, _favorites);
    expect(rig.tabs.pushed, isEmpty);
    expect(rig.browse.answers, hasLength(1));
    await unmountApp(tester);
  });

  testWidgets('a track link plays once and leaves', (tester) async {
    final rig = await _pump(tester);
    await _open(tester, rig);
    await _answer(tester, rig, OnlineCardKind.track);
    expect(rig.play.calls.single.cards.single.id, 'id-1');
    expect(_linkPage, findsNothing);
    expect(rig.tabs.pushed, isEmpty);
    expect(rig.tabs.base, _favorites);
    await unmountApp(tester);
  });

  testWidgets('a track that does not play says so after leaving', (
    tester,
  ) async {
    final player = _SlowPlay();
    final rig = await _pump(tester, player: player);
    await _open(tester, rig);
    await _answer(tester, rig, OnlineCardKind.track);
    expect(_linkPage, findsNothing);
    expect(find.byType(SnackBar), findsNothing);

    player.gate.complete();
    await _frames(tester);
    expect(find.byType(SnackBar), findsOneWidget);
    await unmountApp(tester);
  });

  testWidgets('a track that plays opens Now Playing over the page left', (
    tester,
  ) async {
    final player = _SlowPlay(OnlinePlayResult.played);
    final rig = await _pump(tester, player: player);
    final container = rig.tabs.container;
    bool open() => container.read(nowPlayingPanelProvider).open;
    await _open(tester, rig);
    await _answer(tester, rig, OnlineCardKind.track);
    expect(_linkPage, findsNothing);
    expect(open(), isFalse);

    // The first song ever: the player publishes it after the start.
    player.gate.complete();
    await _frames(tester);
    expect(open(), isFalse);
    container.read(_hasTrack.notifier).set(true);
    await _frames(tester);
    expect(open(), isTrue);
    expect(find.byType(MobileNowPlaying), findsOneWidget);

    await rig.tabs.back();
    await _frames(tester);
    expect(open(), isFalse);
    expect(rig.tabs.base, _favorites);
    await unmountApp(tester);
  });

  for (final end in OnlinePlayResult.values) {
    if (end == OnlinePlayResult.played) continue;
    testWidgets('a track whose start is ${end.name} opens nothing', (
      tester,
    ) async {
      final rig = await _pump(tester, player: FakePlay()..result = end);
      rig.tabs.container.read(_hasTrack.notifier).set(true);
      await _open(tester, rig);
      await _answer(tester, rig, OnlineCardKind.track);
      expect(_linkPage, findsNothing);
      expect(rig.tabs.container.read(nowPlayingPanelProvider).open, isFalse);
      await unmountApp(tester);
    });
  }

  testWidgets('a card with no page of its own stays', (tester) async {
    final rig = await _pump(
      tester,
      capabilities: const OnlineCapabilities(resolve: true),
    );
    await _open(tester, rig);
    await _answer(tester, rig, OnlineCardKind.album);
    expect(_linkPage, findsOneWidget);
    expect(find.text('After Hours'), findsOneWidget);
    await unmountApp(tester);
  });

  testWidgets('a pasted link without the flag keeps its card', (tester) async {
    final rig = await _pump(tester);
    unawaited(
      rig.tabs.router.push<void>(OnlineLocations.results(sourceId, _url)),
    );
    await _frames(tester);
    await _answer(tester, rig, OnlineCardKind.album);
    expect(_linkPage, findsOneWidget);
    expect(find.text('After Hours'), findsOneWidget);
    expect(rig.tabs.albumPage, findsNothing);
    await unmountApp(tester);
  });

  testWidgets('under a dialog it waits, then goes on', (tester) async {
    final rig = await _pump(tester);
    await _open(tester, rig);
    unawaited(
      showDialog<void>(
        context: tester.element(_linkPage),
        builder: (_) => const AlertDialog(content: Text('on top')),
      ),
    );
    await _frames(tester);
    await _answer(tester, rig, OnlineCardKind.album);
    expect(find.text('on top'), findsOneWidget);
    expect(rig.tabs.albumPage, findsNothing);
    expect(_cards, findsNothing);

    Navigator.of(tester.element(find.text('on top'))).pop();
    await _frames(tester);
    expect(rig.tabs.pushed, [OnlineLocations.album(sourceId, 'id-1')]);
    await unmountApp(tester);
  });

  testWidgets('leaving the tab and coming back still opens once', (
    tester,
  ) async {
    final rig = await _pump(tester);
    await _open(tester, rig);
    rig.tabs.router.go('/');
    await _frames(tester);
    await _answer(tester, rig, OnlineCardKind.album);
    expect(rig.tabs.base, '/');
    expect(rig.tabs.albumPage, findsNothing);

    await tester.tap(bottomBarButton('Playlists'));
    await _frames(tester);
    // The hidden page's `resolve` was dropped; it asks again.
    await _answer(tester, rig, OnlineCardKind.album);
    expect(rig.tabs.pushed, [OnlineLocations.album(sourceId, 'id-1')]);
    await unmountApp(tester);
  });

  testWidgets('a plugin updated during resolve still opens once', (
    tester,
  ) async {
    final rig = await _pump(tester);
    await _open(tester, rig);
    rig.tabs.container
        .read(testScripts.notifier)
        .set(
          SourceReady(
            DeclaredScripts(sourceId, {
              'music.link': 'r2.js',
              'music.search': 's.js',
            }),
          ),
        );
    await _frames(tester);
    expect(rig.browse.answers, hasLength(2));
    await _answer(tester, rig, OnlineCardKind.album);
    expect(rig.tabs.pushed, [OnlineLocations.album(sourceId, 'id-1')]);
    await unmountApp(tester);
  });
}
