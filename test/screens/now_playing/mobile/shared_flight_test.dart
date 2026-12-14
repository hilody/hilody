import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/media/domain/cover_files.dart';
import 'package:kanaru/src/media/domain/track_info.dart';
import 'package:kanaru/src/playback/state/cover_providers.dart';
import 'package:kanaru/src/playback/state/track_info_providers.dart';
import 'package:kanaru/src/playback/ui/flight_source.dart';
import 'package:kanaru/src/playback/ui/mini_player.dart';
import 'package:kanaru/src/playback/ui/mini_player_body.dart';
import 'package:kanaru/src/platform/state/platform_providers.dart';
import 'package:kanaru/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:kanaru/src/screens/now_playing/ui/mobile/queue_sheet.dart';
import 'package:kanaru/src/screens/now_playing/ui/mobile/queue_strip.dart';
import 'package:kanaru/src/screens/now_playing/ui/mobile/shared_flight.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../playback/support/ui_host.dart';
import '../../../support/icon_button_finders.dart';
import '../../../support/test_app_paths.dart';

class _Value extends ValueNotifier<double> {
  _Value(super.value);
}

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
);

void main() {
  group('flight progress', () {
    test('is the route value while nothing is pulled', () {
      final route = _Value(0.4);
      final drag = _Value(0);
      final p = QueueFlightProgress(route: route, drag: drag);
      addTearDown(p.dispose);
      expect(p.value, 0.4);
      route.value = 1;
      expect(p.value, 1);
    });

    test('follows the drag: progress = drag offset', () {
      final route = _Value(1);
      final drag = _Value(0);
      final p = QueueFlightProgress(route: route, drag: drag);
      addTearDown(p.dispose);
      drag.value = QueueFlightProgress.dragRange / 2;
      expect(p.value, closeTo(0.5, 1e-9));
      drag.value = QueueFlightProgress.dragRange * 3;
      expect(p.value, 0);
    });

    test('closing carries on from where the finger left it', () {
      final route = _Value(1);
      final drag = _Value(100);
      final p = QueueFlightProgress(route: route, drag: drag);
      addTearDown(p.dispose);
      final atRelease = p.value;
      route.value = 0.99;
      expect(p.value, lessThan(atRelease));
      route.value = 0;
      expect(p.value, 0);
    });

    test('notifies when either side moves', () {
      final route = _Value(0);
      final drag = _Value(0);
      final p = QueueFlightProgress(route: route, drag: drag);
      addTearDown(p.dispose);
      var calls = 0;
      p.addListener(() => calls++);
      route.value = 0.5;
      drag.value = 10;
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
              artistIcon: false,
              playFilled: false,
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
        final source = FlightSource();
        addTearDown(source.dispose);
        await pumpWithPlayer(
          tester,
          Builder(
            builder: (context) => MobileNowPlaying(
              onClose: () {},
              onQueue: () => showQueueSheet(context, from: source),
              flight: source,
            ),
          ),
          size: const Size(360, 640),
          textScale: 2.0,
        );
        await tester.pump();

        final scrollable = tester.state<ScrollableState>(
          find.byType(Scrollable).first,
        );
        scrollable.position.jumpTo(scrollable.position.maxScrollExtent);
        await tester.pump();

        final coverRect = source.rectOf(FlightPiece.cover)!;
        final visibleRect = source.visibleRectOf(FlightPiece.cover)!;
        expect(visibleRect.top, greaterThanOrEqualTo(0));
        expect(visibleRect.height, lessThan(coverRect.height));

        await tester.ensureVisible(byQueueTile());
        await tester.pump();
        await tester.tap(byQueueTile());
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
        expect(find.byType(QueueSheetPage), findsOneWidget);

        // Settle to the strip: the whole cover is now visible on the strip.
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        final stripCover = tester.getRect(find.byType(StripCover));
        expect(stripCover.size, const Size(72, 72));
      },
    );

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
