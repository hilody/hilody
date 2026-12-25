import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/l10n/gen/app_localizations_en.dart';
import 'package:hilody/src/library/ui/songs/song_grid_card.dart';
import 'package:hilody/src/library/ui/songs/song_tile.dart';
import 'package:hilody/src/media/domain/cloud_account_states.dart';
import 'package:hilody/src/playback/ui/track_block.dart';
import 'package:hilody/src/media/domain/play_context.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody/src/playback/domain/now_playing.dart';
import 'package:hilody/src/playback/domain/play_failure.dart';
import 'package:hilody/src/playback/state/play_failure_providers.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/state/player_ready.dart';
import 'package:hilody/src/playback/ui/song_playing_overlay.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/blocked_source_support.dart';
import '../../../support/fake_playback_commands.dart';
import '../support/library_harness.dart';

final _en = AppLocalizationsEn();
const _missing = PlayFailure(PlayFailureKind.fileMissing);

/// A song row or grid card of song 1, over the library harness. [current]:
/// song 1 is the current one, paused.
Future<LibraryHarness> _pump(
  WidgetTester tester, {
  required bool current,
  bool grid = false,
  Brightness brightness = Brightness.light,
  PlayFailure? failure = _missing,
  CloudAvailability? cloud,
  double width = 390,
  double scale = 1,
  String title = 'Shape of You',
  List<Object> extra = const [],
}) async {
  final h = await pumpLibrary(
    tester,
    initial: '/library/songs',
    width: width,
    playback: FakePlaybackCommands(),
    overrides: [
      playFailuresProvider.overrideWithValue({const TrackId(1): ?failure}),
      if (current) hasCurrentTrackProvider.overrideWithValue(true),
      if (cloud != null)
        cloudAccountResolverProvider.overrideWithValue(
          (_, _) => (
            uid: 'u',
            kind: 'subsonic',
            name: 'Navi',
            availability: cloud,
            block: null,
            refreshesSongs: false,
          ),
        ),
      ...extra.cast(),
    ],
  );
  if (current) {
    h.setNowPlaying(const NowPlaying(entryId: 1, trackId: TrackId(1)));
  }
  final song = localSong(id: 1, title: title);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: h.container,
      child: MaterialApp(
        theme: buildHilodyTheme(brightness: brightness),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, app) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: app!,
        ),
        home: Scaffold(
          body: Center(child: _row(song, grid: grid)),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  return h;
}

Widget _row(TrackInfo song, {required bool grid}) {
  const playContext = PlayContext(PlayContextKind.home, ref: 'recent');
  return grid
      ? SizedBox(
          width: 150,
          height: 260,
          child: SongGridCard(
            info: song,
            index: 0,
            ids: [song.id],
            playContext: playContext,
          ),
        )
      : SongTile(
          info: song,
          index: 0,
          ids: [song.id],
          playContext: playContext,
        );
}

void main() {
  for (final brightness in Brightness.values) {
    testWidgets(
      'a failed row is dimmed, in the error colour (${brightness.name})',
      (t) async {
        await _pump(t, current: false, brightness: brightness);
        final card = t.widget<KMediaCard>(find.byType(KMediaCard));
        expect(
          (card.dimmed, card.broken, card.line3Strong),
          (true, true, false),
        );
        final line = t.widget<Text>(find.text(_en.playbackRowFileMissing));
        final scheme = Theme.of(t.element(find.byType(SongTile))).colorScheme;
        expect(line.style!.color, scheme.error);
        expect(card.semanticsNote, contains(_en.libraryRowCannotPlay));
      },
    );
  }

  testWidgets('a network failure is not in the error colour', (t) async {
    await _pump(
      t,
      current: false,
      failure: const PlayFailure(PlayFailureKind.offline, sourceName: 'Audius'),
    );
    final card = t.widget<KMediaCard>(find.byType(KMediaCard));
    expect((card.dimmed, card.broken), (true, false));
    expect(card.line3, '${_en.cloudNetwork} · Audius');
  });

  for (final state in [CloudAvailability.offline, CloudAvailability.gone]) {
    for (final current in [true, false]) {
      for (final grid in [false, true]) {
        testWidgets(
          'cloud ${state.name}, current $current, grid $grid: dimmed only '
          'when not current',
          (t) async {
            await _pump(t, current: current, cloud: state, grid: grid);
            // Never the playing mark: a stopped row has none either.
            expect(find.byType(SongPlayingOverlay), findsNothing);
            if (grid) {
              final card = t.widget<KGridCard>(find.byType(KGridCard));
              expect((card.dimmed, card.detailStrong), (!current, current));
              expect(card.detail, contains('Navi'));
            } else {
              final card = t.widget<KMediaCard>(find.byType(KMediaCard));
              expect((card.dimmed, card.line3Strong), (!current, current));
              expect(card.line3, contains('Navi'));
            }
          },
        );
      }
    }
  }

  test('asking for the reasons builds no player', () {
    var made = false;
    final container = ProviderContainer(
      overrides: [
        playerCreatedProvider.overrideWithValue(false),
        playerControllerProvider.overrideWith((ref) {
          made = true;
          throw StateError('no player');
        }),
      ],
    );
    addTearDown(container.dispose);
    expect(container.read(playFailuresProvider), isEmpty);
    expect(made, isFalse);
  });

  testWidgets('long title and reason fit at 360 dp and 200 %', (t) async {
    await _pump(
      t,
      current: true,
      width: 360,
      scale: 2,
      title: 'Shape of You (Galantis Remix) - Deluxe Edition Bonus Track' * 3,
      failure: const PlayFailure(
        PlayFailureKind.busy,
        sourceName: 'A source with a very long name indeed',
      ),
    );
    expect(t.takeException(), isNull);
  });
}
