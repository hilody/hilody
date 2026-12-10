import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/media/domain/track_info.dart';
import 'package:kanaru/src/playback/domain/playback_loading.dart';
import 'package:kanaru/src/playback/domain/playback_views.dart';
import 'package:kanaru/src/playback/state/playback_position_provider.dart';
import 'package:kanaru/src/playback/state/playback_providers.dart';
import 'package:kanaru/src/playback/state/track_info_providers.dart';
import 'package:kanaru/src/playback/ui/play_mark_for.dart';
import 'package:kanaru/src/playback/ui/play_pause_button.dart';
import 'package:kanaru/src/playback/ui/playback_time_row.dart';
import 'package:kanaru/src/playback/ui/playback_waveform_seek_bar.dart';
import 'package:kanaru/src/playback/ui/song_playing_overlay.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/async_settle.dart';
import '../../support/seek_bar_finders.dart';
import '../support/ui_host.dart';

const _opening = PlaybackLoading(entryId: 1, kind: LoadingKind.opening);
const _openingShown = PlaybackLoading(
  entryId: 1,
  kind: LoadingKind.opening,
  shown: true,
);
const _stalled = PlaybackLoading(entryId: 1, kind: LoadingKind.stalled);

void main() {
  late StreamController<PlaybackLoading> loading;

  setUp(() => loading = StreamController<PlaybackLoading>.broadcast());
  tearDown(() => loading.close());

  Future<UiHost> pump(WidgetTester tester, Widget child) => pumpWithPlayer(
    tester,
    child,
    size: const Size(1000, 800),
    overrides: [
      playbackLoadingProvider.overrideWith((ref) async* {
        yield PlaybackLoading.none;
        yield* loading.stream;
      }),
      playbackPositionProvider.overrideWith(
        (ref) => Stream.value(
          const PlaybackPosition(
            entryId: 1,
            position: Duration(seconds: 10),
            duration: Duration(minutes: 4),
          ),
        ),
      ),
      trackInfoProvider.overrideWith(
        (ref, id) => Stream.value(
          TrackInfo(
            id: id,
            title: 'Shape of You',
            status: TrackAvailability.present,
            relPath: 'a.flac',
            format: 'FLAC',
          ),
        ),
      ),
    ],
  );

  Future<void> emit(WidgetTester tester, PlaybackLoading value) async {
    loading.add(value);
    await tester.pump();
    await tester.pump();
  }

  group('play button', () {
    testWidgets(
      'says Pause while not shown, and the loading label once shown',
      (tester) async {
        await pump(tester, const Center(child: PlayPauseButton()));
        expect(find.bySemanticsLabel('Pause'), findsWidgets);
        expect(find.bySemanticsLabel('Pause, loading'), findsNothing);
        expect(
          tester.widget<KPlayButton>(find.byType(KPlayButton)).loading,
          false,
        );

        // Silence before 0.5 s: the bars stand still, the button is unchanged.
        await emit(tester, _opening);
        expect(
          tester.widget<KPlayButton>(find.byType(KPlayButton)).loading,
          false,
        );

        await emit(tester, _openingShown);
        expect(
          tester.widget<KPlayButton>(find.byType(KPlayButton)).loading,
          true,
        );
        expect(find.bySemanticsLabel('Pause, loading'), findsWidgets);

        await emit(tester, PlaybackLoading.none);
        expect(
          tester.widget<KPlayButton>(find.byType(KPlayButton)).loading,
          false,
        );
        expect(find.bySemanticsLabel('Pause'), findsWidgets);
      },
    );

    testWidgets('a tap while loading pauses', (tester) async {
      final host = await pump(tester, const Center(child: PlayPauseButton()));
      await emit(tester, _openingShown);
      await host.tap(tester, find.byType(KPlayButton));
      expect(host.container.read(isPlayingProvider), false);
    });
  });

  group('row mark', () {
    KPlayMark mark(WidgetTester tester) =>
        tester.widget<KPlayingOverlay>(find.byType(KPlayingOverlay)).mark;

    testWidgets('bars stand still from the first silence, even unshown', (
      tester,
    ) async {
      await pump(
        tester,
        const SizedBox(
          width: 60,
          height: 60,
          child: SongPlayingOverlay(radius: BorderRadius.zero),
        ),
      );
      expect(mark(tester), KPlayMark.playing);
      await emit(tester, _opening);
      expect(mark(tester), KPlayMark.loading);
      await emit(tester, PlaybackLoading.none);
      expect(mark(tester), KPlayMark.playing);
      await emit(tester, _stalled);
      expect(mark(tester), KPlayMark.loading);
    });

    testWidgets('a paused current row stays paused while loading', (
      tester,
    ) async {
      final host = await pump(
        tester,
        const SizedBox(
          width: 60,
          height: 60,
          child: SongPlayingOverlay(radius: BorderRadius.zero),
        ),
      );
      await host.run(tester, host.h.c.pause);
      await emit(tester, _stalled);
      expect(mark(tester), KPlayMark.paused);
    });

    testWidgets('a row that is not current never rebuilds on loading', (
      tester,
    ) async {
      var builds = 0;
      await pump(
        tester,
        Consumer(
          builder: (context, ref, _) {
            builds++;
            playMarkFor(ref, current: false);
            return const SizedBox();
          },
        ),
      );
      final before = builds;
      await emit(tester, _opening);
      await emit(tester, _openingShown);
      await emit(tester, PlaybackLoading.none);
      expect(builds, before);
    });

    testWidgets('the row reads "loading" instead of "now playing" once shown', (
      tester,
    ) async {
      await pump(
        tester,
        Consumer(
          builder: (context, ref, _) => Column(
            children: [
              Text(
                currentRowLabel(
                  ref,
                  current: true,
                  playingLabel: 'now playing',
                  loadingLabel: 'loading',
                ),
              ),
              Text(
                currentRowLabel(
                  ref,
                  current: false,
                  playingLabel: 'now playing',
                  loadingLabel: 'loading',
                ),
                key: const ValueKey('other'),
              ),
            ],
          ),
        ),
      );
      expect(find.text('now playing'), findsNWidgets(2));
      // Not shown yet: still the playing word.
      await emit(tester, _opening);
      expect(find.text('now playing'), findsNWidgets(2));
      await emit(tester, _openingShown);
      expect(find.text('loading'), findsOneWidget);
      expect(find.byKey(const ValueKey('other')), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('other'))).data,
        'now playing',
      );
    });
  });

  group('time row', () {
    testWidgets('says Loading… while shown, the format otherwise', (
      tester,
    ) async {
      await pump(tester, const PlaybackTimeRow());
      await settleIo(tester);
      expect(find.text('FLAC'), findsOneWidget);
      expect(find.text('Loading…'), findsNothing);

      await emit(tester, _opening);
      expect(find.text('Loading…'), findsNothing);

      await emit(tester, _openingShown);
      expect(find.text('Loading…'), findsOneWidget);
      expect(find.text('FLAC'), findsNothing);
      // The times keep their place.
      expect(find.text('0:10'), findsOneWidget);
      expect(find.text('4:00'), findsOneWidget);

      await emit(tester, PlaybackLoading.none);
      expect(find.text('FLAC'), findsOneWidget);
    });
  });

  group('seek bar motion', () {
    testWidgets('moving styles stand still while the player waits', (
      tester,
    ) async {
      await pump(tester, const PlaybackWaveformSeekBar());
      await settleIo(tester);
      expect(waveBar(tester).playing, true);

      await emit(tester, _opening);
      expect(waveBar(tester).playing, false);

      await emit(tester, PlaybackLoading.none);
      expect(waveBar(tester).playing, true);

      await emit(tester, _stalled);
      expect(waveBar(tester).playing, false);
    });
  });
}
