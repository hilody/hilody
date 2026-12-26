import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/l10n/gen/app_localizations_en.dart';
import 'package:hilody/src/extension/domain/local_copies.dart';
import 'package:hilody/src/library/ui/songs/song_tile.dart';
import 'package:hilody/src/media/domain/play_context.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/platform/domain/network_cost.dart';
import 'package:hilody/src/platform/state/network_cost_provider.dart';
import 'package:hilody/src/playback/domain/now_playing.dart';
import 'package:hilody/src/playback/state/playback_data_providers.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../library/ui/support/library_harness.dart';
import '../../online/proxy/support/scripted_network_cost.dart';
import '../../support/blocked_source_support.dart';
import '../../support/fake_playback_commands.dart';

final _en = AppLocalizationsEn();
const _line = 'Network required · Audius';

Future<(LibraryHarness, FakePlaybackCommands, ScriptedCost)> _pump(
  WidgetTester tester, {
  bool copy = false,
  bool current = false,
}) async {
  final cost = ScriptedCost(sync: true);
  final playback = FakePlaybackCommands();
  final h = await pumpLibrary(
    tester,
    initial: '/probe',
    playback: playback,
    overrides: [
      ...blockedSourceOverrides(),
      networkCostProvider.overrideWithValue(cost),
      if (copy)
        localCopiesReadyProvider.overrideWithValue(const {
          1: LocalCopyFile(fileName: '1.mp3', format: 'mp3'),
        }),
      if (current) hasCurrentTrackProvider.overrideWithValue(true),
    ],
  );
  if (current) {
    h.setNowPlaying(
      const NowPlaying(entryId: 1, trackId: TrackId(1), playing: true),
    );
  }
  final song = onlineSong();
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: h.container,
      child: MaterialApp(
        theme: buildHilodyTheme(brightness: Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Center(
            child: SongTile(
              info: song,
              index: 0,
              ids: [song.id],
              playContext: const PlayContext(PlayContextKind.songs),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  return (h, playback, cost);
}

Future<void> _emit(
  WidgetTester tester,
  ScriptedCost cost,
  NetworkCostLevel level,
) async {
  cost.current = level;
  cost.emit(level);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

KMediaCard _card(WidgetTester tester) =>
    tester.widget<KMediaCard>(find.byType(KMediaCard));

void main() {
  test('offline only when the system says so, and as it changes', () {
    final cost = ScriptedCost(sync: true);
    final container = ProviderContainer(
      overrides: [networkCostProvider.overrideWithValue(cost)],
    );
    addTearDown(container.dispose);
    final seen = <bool>[];
    container.listen(
      networkOfflineProvider,
      (_, next) => seen.add(next),
      fireImmediately: true,
    );
    for (final level in [
      NetworkCostLevel.unknown,
      NetworkCostLevel.offline,
      NetworkCostLevel.metered,
    ]) {
      cost.current = level;
      cost.emit(level);
      container.read(networkOfflineProvider);
    }
    expect(seen, [false, true, false]);
  });

  testWidgets('a plugin song dims while offline and comes back', (
    tester,
  ) async {
    final (_, _, cost) = await _pump(tester);
    expect(_card(tester).dimmed, isFalse);

    await _emit(tester, cost, NetworkCostLevel.unknown);
    expect(_card(tester).dimmed, isFalse);

    await _emit(tester, cost, NetworkCostLevel.offline);
    expect(_card(tester).dimmed, isTrue);
    expect(_card(tester).broken, isFalse);
    expect(find.text(_line), findsOneWidget);

    await _emit(tester, cost, NetworkCostLevel.unmetered);
    expect(_card(tester).dimmed, isFalse);
    expect(find.text(_line), findsNothing);
  });

  testWidgets('a tap does not play; Try again does', (tester) async {
    final (_, playback, cost) = await _pump(tester);
    await _emit(tester, cost, NetworkCostLevel.offline);

    await tester.tap(find.text('Shape of You'));
    await tester.pumpAndSettle();
    expect(playback.calls, isEmpty);
    expect(find.text(_en.playbackNoticePausedOffline), findsOneWidget);

    await tester.tap(find.text(_en.playbackNoticeRetry));
    await tester.pumpAndSettle();
    expect(playback.calls.single.tracks, const [TrackId(1)]);
  });

  testWidgets('a song with a local copy stays bright', (tester) async {
    final (_, _, cost) = await _pump(tester, copy: true);
    await _emit(tester, cost, NetworkCostLevel.offline);
    expect(_card(tester).dimmed, isFalse);
  });

  testWidgets('the song that is playing does not dim', (tester) async {
    final (_, _, cost) = await _pump(tester, current: true);
    await _emit(tester, cost, NetworkCostLevel.offline);
    expect(_card(tester).dimmed, isFalse);
    expect(find.text(_line), findsNothing);
  });
}
