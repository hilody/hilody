import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/media/domain/cover_files.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody/src/playback/state/cover_providers.dart';
import 'package:hilody/src/playback/state/track_info_providers.dart';
import 'package:hilody/src/playback/ui/flight_source.dart';
import 'package:hilody/src/playback/ui/mini_player.dart';
import 'package:hilody/src/playback/ui/mini_player_body.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/queue_stage.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/queue_strip.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/shared_flight.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../playback/support/ui_host.dart';
import '../../../shell/support/player_panel_harness.dart';
import '../../../support/icon_button_finders.dart';
import '../../../support/test_app_paths.dart';
import '../support/lyrics_block.dart';

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
);

void main() {
  group('flight progress', () {
    test('starts after the page and ends at the strip', () {
      final progress = QueueProgress();
      expect(progress.transform(0), 0);
      expect(progress.transform(1.4), closeTo(.4, 1e-9));
      expect(progress.transform(2), 1);
    });
    test('a half pull returns the flight halfway', () {
      final progress = QueueProgress();
      expect(progress.transform(1.5), .5);
      expect(progress.transform(1), 0);
    });
    testWidgets('closing continues from the release point', (tester) async {
      await pumpPlayerPanel(tester);
      await openNowPlaying(tester);
      await tester.ensureVisible(byQueueCard());
      await tester.pump();
      await tester.tap(byQueueCard());
      await settlePanel(tester);
      final finger = await tester.startGesture(const Offset(4, 36));
      await finger.moveBy(const Offset(0, 150));
      await tester.pump();
      final progress = tester
          .widget<KSharedFlight>(find.byType(KSharedFlight))
          .progress;
      final release = progress.value;
      expect(release, inExclusiveRange(0, 1));
      await finger.up();
      expect(progress.value, release);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 32));
      expect(progress.value, lessThan(release));
      await settlePanel(tester);
      expect(progress.value, 0);
    });
    testWidgets('both directions notify listeners', (tester) async {
      final value = AnimationController.unbounded(vsync: tester);
      addTearDown(value.dispose);
      final progress = value.drive(QueueProgress());
      var calls = 0;
      progress.addListener(() => calls++);
      value.value = 1.5;
      value.value = 1.2;
      expect(calls, 2);
    });
  });

  group('flight layers', () {
    const strip = KQueueStripGeometry(width: 390, topInset: 20);

    test('one layer per piece, each ending in the strip', () {
      final source = FlightSource();
      addTearDown(source.dispose);
      final layers = queueFlightLayers(source, strip);
      expect(layers.map((l) => l.to()), [
        strip.cover,
        strip.text,
        strip.play,
        strip.next,
      ]);
    });

    test('a source that is not mounted has no start rect', () {
      final source = FlightSource();
      addTearDown(source.dispose);
      final layers = queueFlightLayers(source, strip);
      expect(layers.every((l) => l.from() == null), isTrue);
    });

    testWidgets('a mounted source gives the rect of its piece', (tester) async {
      final source = FlightSource();
      addTearDown(source.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: Padding(
              padding: const EdgeInsets.all(30),
              child: FlightPieceHost(
                source: source,
                piece: FlightPiece.cover,
                child: const SizedBox(width: 120, height: 120),
              ),
            ),
          ),
        ),
      );
      expect(
        source.rectOf(FlightPiece.cover),
        const Rect.fromLTWH(30, 30, 120, 120),
      );
      expect(source.rectOf(FlightPiece.next), isNull);
    });

    testWidgets('hiding keeps the piece laid out but invisible', (
      tester,
    ) async {
      final source = FlightSource();
      addTearDown(source.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: FlightPieceHost(
            source: source,
            piece: FlightPiece.play,
            child: const SizedBox(width: 56, height: 56),
          ),
        ),
      );
      expect(tester.widget<Opacity>(find.byType(Opacity)).opacity, 1);
      source.hide();
      await tester.pump();
      expect(tester.widget<Opacity>(find.byType(Opacity)).opacity, 0);
      expect(source.rectOf(FlightPiece.play), isNotNull);
    });

    testWidgets('200% text fits inside the mini player card height at t = 0', (
      tester,
    ) async {
      await pumpWithPlayer(
        tester,
        Builder(
          builder: (context) {
            final text = Theme.of(context).textTheme;
            final cardLook = FlightLook(
              title: KMediaCardMetrics.titleStyle(text),
              artist: KMediaCardMetrics.lineStyle(text),
              coverRadius: MiniPlayerBody.coverRadius,
              prominentNext: false,
              maxTextScale: MiniPlayerBody.maxTextScale(MiniPlayer.height),
            );
            return Center(
              child: SizedBox(
                width: 220,
                height: MiniPlayer.height,
                child: StripText(
                  t: 0,
                  from: cardLook,
                  to: nowPlayingFlightLook(text),
                ),
              ),
            );
          },
        ),
        textScale: 2.0,
        overrides: [
          trackInfoProvider.overrideWith(
            (ref, id) => Stream.value(
              TrackInfo(
                id: id,
                title: 'A Very Long Title',
                artist: 'An Artist',
                status: TrackAvailability.present,
                relPath: 'a.mp3',
              ),
            ),
          ),
        ],
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'card-mode page scrolled to its end clips the cover at the viewport top in frame 1 and shows the whole cover on the strip',
      (tester) async {
        await pumpPlayerPanel(tester, size: const Size(360, 470));
        await openNowPlaying(tester);
        await showNextPage(tester);
        final page = find.byType(MobileNowPlaying);
        final source = tester.widget<MobileNowPlaying>(page).flight;
        final scrollable = tester.state<ScrollableState>(
          find.descendant(of: page, matching: find.byType(Scrollable)).first,
        );
        scrollable.position.jumpTo(scrollable.position.maxScrollExtent);
        await tester.pump();

        final coverRect = source.rectOf(FlightPiece.cover)!;
        final visibleRect = source.visibleRectOf(FlightPiece.cover)!;
        expect(visibleRect.top, greaterThanOrEqualTo(0));
        expect(visibleRect.height, lessThan(coverRect.height));

        await tester.ensureVisible(byQueueCard());
        await tester.pump();
        await tester.tap(byQueueCard());
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
        expect(find.byType(QueueStage), findsOneWidget);

        // Settle to the strip: the whole cover is now visible on the strip.
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        final stripCover = tester.getRect(find.byType(StripCover));
        expect(stripCover.size, const Size(72, 72));
      },
    );

    testWidgets('a turned cover flies from one surface\'s angle to the '
        'other\'s, with a label only for the turntable', (tester) async {
      const radius = BorderRadius.all(Radius.circular(24));
      final pill = FlightLook(coverRadius: radius, coverTurn: () => 3);
      final turntable = FlightLook(
        coverRadius: radius,
        coverTurn: () => -3,
        coverPaused: () => false,
      );
      const square = FlightLook(coverRadius: radius);
      const bleed = FlightLook(coverRadius: radius, coverFade: 0.3);
      final flight = ValueNotifier<(FlightLook, FlightLook, double)>((
        pill,
        square,
        0,
      ));
      addTearDown(flight.dispose);
      await pumpWithPlayer(
        tester,
        ValueListenableBuilder(
          valueListenable: flight,
          builder: (context, v, _) => Center(
            child: SizedBox.square(
              dimension: 56,
              child: StripCover(
                rect: const Rect.fromLTWH(0, 0, 56, 56),
                from: v.$1,
                to: v.$2,
                t: v.$3,
              ),
            ),
          ),
        ),
        play: false,
      );
      final label = find.byType(KRecordLabel);
      // 2π - 6: the short way from 3 to -3 goes past π, not back through 0.
      const past = 2 * math.pi - 6;
      for (final (from, to, t, angle) in [
        (pill, square, 0.0, 3.0),
        (pill, square, 0.2, 0.75),
        (square, pill, 0.8, 0.75),
        // Upright by the time it is large.
        (pill, square, 0.4, 0.0),
        (square, pill, 0.6, 0.0),
        (pill, square, 1.0, 0.0),
        (square, pill, 1.0, 3.0),
        (pill, bleed, 0.0, 3.0),
        (pill, bleed, 1.0, 0.0),
        (pill, turntable, 0.0, 3.0),
        (pill, turntable, 1.0, 3 + past),
        // Without the pill the turn is even.
        (turntable, square, 0.5, -1.5),
        (square, turntable, 0.5, -1.5),
        (turntable, pill, 0.0, -3.0),
        (turntable, pill, 1.0, -3 - past),
      ]) {
        flight.value = (from, to, t);
        await tester.pump();
        final labelled = from == turntable || to == turntable;
        expect(label, labelled ? findsOneWidget : findsNothing);
        final double drawn;
        if (labelled) {
          drawn = tester.widget<KRecordLabel>(label).angle;
          // No hole or rim at the pill's end.
          final atPill = (from == pill) == (t == 0);
          expect(tester.widget<KRecordLabel>(label).strength, atPill ? 0 : 1);
        } else {
          final matrix = tester
              .widget<Transform>(
                find
                    .descendant(
                      of: find.byType(StripCover),
                      matching: find.byType(Transform),
                    )
                    .first,
              )
              .transform;
          drawn = math.atan2(matrix.entry(1, 0), matrix.entry(0, 0));
        }
        expect(drawn, moreOrLessEquals(angle), reason: '$t $angle');
      }
    });

    testWidgets(
      'flying cover keeps one constant decode size and paints in every frame across 10 sizes',
      (tester) async {
        const key = 'ab/0123456789abcdef0123456789abcdef';
        final cache = Directory.systemTemp.createTempSync('strip_cover_test');
        final sink = CoverMissSink();
        addTearDown(() async {
          await sink.close();
          cache.deleteSync(recursive: true);
        });
        for (final size in CoverSize.values) {
          final file = File('${cache.path}/${coverRelativePath(key, size)}')
            ..createSync(recursive: true);
          file.writeAsBytesSync(_png);
        }

        final progress = ValueNotifier<double>(0);
        addTearDown(progress.dispose);

        await pumpWithPlayer(
          tester,
          ValueListenableBuilder<double>(
            valueListenable: progress,
            builder: (context, t, _) {
              final side = 56.0 + t * (320.0 - 56.0);
              return Center(
                child: SizedBox.square(
                  dimension: side,
                  child: StripCover(
                    rect: Rect.fromLTWH(0, 0, side, side),
                    t: t,
                  ),
                ),
              );
            },
          ),
          size: const Size(393, 873),
          overrides: [
            appPathsProvider.overrideWithValue(TestAppPaths.single(cache)),
            coverMissesProvider.overrideWithValue(sink),
            trackInfoProvider.overrideWith(
              (ref, id) => Stream.value(
                TrackInfo(
                  id: id,
                  title: 'Song',
                  status: TrackAvailability.present,
                  relPath: 'a.mp3',
                  coverKey: key,
                ),
              ),
            ),
          ],
        );
        await tester.pump();

        ResizeImage? fullProvider;
        for (var i = 0; i < 10; i++) {
          progress.value = i / 9;
          await tester.pump();
          final images = tester.widgetList<Image>(find.byType(Image)).toList();
          expect(images.length, 2);
          final thumb = images[0];
          final full = images[1];
          expect(thumb.gaplessPlayback, isTrue);
          expect(full.gaplessPlayback, isTrue);
          final resizedFull = full.image as ResizeImage;
          expect(resizedFull.policy, ResizeImagePolicy.fit);
          fullProvider ??= resizedFull;
          expect(resizedFull, fullProvider);
        }
      },
    );
  });
}
