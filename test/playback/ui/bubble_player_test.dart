import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/domain/playback_loading.dart';
import 'package:hilody/src/playback/domain/playback_views.dart';
import 'package:hilody/src/playback/domain/small_player.dart';
import 'package:hilody/src/playback/state/playback_position_provider.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/state/small_player_providers.dart';
import 'package:hilody/src/playback/ui/bubble_player.dart';
import 'package:hilody/src/playback/ui/bubble_preview.dart';
import 'package:hilody/src/playback/ui/bubble_progress_ring.dart';
import 'package:hilody/src/playback/ui/current_track_cover.dart';
import 'package:hilody/src/playback/ui/flight_source.dart';
import 'package:hilody/src/playback/ui/play_mark_for.dart';
import 'package:hilody/src/playback/ui/play_pause_button.dart';
import 'package:hilody/src/playback/ui/small_player_swap_state.dart';
import 'package:hilody/src/playback/ui/track_cover.dart';
import 'package:hilody/src/playback/ui/transport_buttons.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/async_settle.dart';
import '../../support/cover_turn.dart';
import '../support/ui_host.dart';

final _floor = ValueNotifier<double?>(null);

Widget _bubble(List<String> opened, {bool hidden = false}) => BubblePlayer(
  onOpen: () => opened.add('open'),
  floor: _floor,
  hidden: hidden,
  cardShows: () => false,
);

/// The pill with its cover held still, for the tests of everything else: a
/// turning cover asks for frames for ever.
Future<UiHost> _pumpStill(
  WidgetTester tester,
  Widget child, {
  List<Override> overrides = const [],
}) => pumpWithPlayer(
  tester,
  child,
  overrides: [coverTurningProvider.overrideWithValue(false), ...overrides],
);

/// The pill over a playing song, never tucking.
Future<UiHost> _pumpPlaying(WidgetTester tester, {bool hidden = false}) async {
  final host = await pumpWithPlayer(tester, _bubble([], hidden: hidden));
  await host.run(
    tester,
    () => host.container.read(bubbleHideAfterProvider.notifier).set(0),
  );
  await _frames(tester);
  return host;
}

Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

double _turn(WidgetTester tester) =>
    KRecordTurner.of(tester.element(find.byType(TrackCover))).angle.value;

Future<void> _expectTurning(WidgetTester tester) async {
  final at = _turn(tester);
  await _frames(tester);
  expect(_turn(tester), greaterThan(at));
}

Future<void> _expectStill(WidgetTester tester) async {
  final at = _turn(tester);
  await _frames(tester);
  expect(_turn(tester), at);
}

final _close = find.byIcon(KIcons.close);

KRingArcPainter _ring(WidgetTester tester) => tester
    .widgetList<CustomPaint>(find.byType(CustomPaint))
    .map((p) => p.painter)
    .whereType<KRingArcPainter>()
    .single;

KRingArc _arc(WidgetTester tester) => _ring(tester).arc.value;

double _share(WidgetTester tester) => _arc(tester).sweep;

PlaybackPosition _at(int second, {int entry = 1}) => PlaybackPosition(
  entryId: entry,
  position: Duration(seconds: second),
  duration: const Duration(seconds: 60),
);

void main() {
  testWidgets('the cover turns while the song plays and stands where it is '
      'on pause; only its picture moves', (tester) async {
    final host = await _pumpPlaying(tester);
    Rect? measured() =>
        host.container.read(pillFlightProvider).rectOf(FlightPiece.cover);
    final rect = measured()!;
    final rebuilt = <Type>[];
    debugOnRebuildDirtyWidget = (element, _) =>
        rebuilt.add(element.widget.runtimeType);
    addTearDown(() => debugOnRebuildDirtyWidget = null);

    await _expectTurning(tester);
    debugOnRebuildDirtyWidget = null;
    expect(rebuilt, isNot(contains(BubblePlayer)));
    expect(rebuilt, isNot(contains(KFloatingPill)));
    expect(rebuilt, isNot(contains(BubbleProgressRing)));
    expect(rebuilt, isNot(contains(CurrentTrackCover)));
    // What flights and swaps measure stands still under the turning picture.
    expect(_turn(tester), isNot(0));
    expect(measured(), rect);
    expect(rect.size, const Size.square(KPillGeometry.cover));
    // What is drawn has that angle, and the picture its own layer.
    final picture = find.byType(CurrentTrackCover);
    expect(drawnTurn(tester, picture), moreOrLessEquals(_turn(tester)));
    expect(
      tester
          .widget<Transform>(
            find.ancestor(of: picture, matching: find.byType(Transform)).first,
          )
          .child,
      isA<RepaintBoundary>(),
    );
    // The nearest layer round the turning part is no larger than the cover.
    expect(
      tester.getSize(
        find
            .ancestor(
              of: find
                  .ancestor(of: picture, matching: find.byType(Transform))
                  .first,
              matching: find.byType(RepaintBoundary),
            )
            .first,
      ),
      const Size.square(KPillGeometry.cover),
    );

    await host.run(tester, host.h.c.pause);
    final paused = _turn(tester);
    expect(paused, isNot(0));
    await _expectStill(tester);
    await host.run(tester, host.h.c.playPause);
    await _expectTurning(tester);
    expect(_turn(tester), greaterThan(paused));
  });

  testWidgets('a hidden pill, or one a flight draws, stands still', (
    tester,
  ) async {
    final host = await _pumpPlaying(tester);
    final flight = host.container.read(pillFlightProvider);
    await _expectTurning(tester);
    flight.hide();
    await tester.pump();
    await _expectStill(tester);
    flight.show();
    await tester.pump();
    await _expectTurning(tester);

    // A change to the card takes the angle the pill has with it.
    final at = _turn(tester);
    final swap = host.container.read(smallPlayerSwapProvider.notifier);
    await host.run(tester, () async {
      swap.start(SmallPlayer.card, animate: true);
    });
    final turn = host.container.read(smallPlayerSwapProvider)!.turn;
    expect(turn, greaterThanOrEqualTo(at));
    expect(turn, _turn(tester));
    await _expectStill(tester);
    swap.end();
    await tester.pump();
    await _expectTurning(tester);
  });

  testWidgets('the settings: only while whole, or not at all', (tester) async {
    final host = await _pumpPlaying(tester);
    final pill = host.container.read(bubblePillProvider);
    await _expectTurning(tester);
    pill.tuck();
    await tester.pump();
    await _expectStill(tester);
    for (final whenTucked in [true, false]) {
      await host.run(
        tester,
        () => host.container
            .read(bubbleTurnTuckedProvider.notifier)
            .set(whenTucked),
      );
      await (whenTucked ? _expectTurning : _expectStill)(tester);
    }
    pill.wake();
    await tester.pump();
    await _expectTurning(tester);
    // Pushed into the edge by hand it rests as well.
    await tester.drag(find.byType(TrackCover), const Offset(300, 0));
    await tester.pump();
    expect(pill.tucked, isTrue);
    await _expectStill(tester);

    await host.run(
      tester,
      () => host.container.read(bubbleTurnProvider.notifier).set(false),
    );
    // Upright, wherever it was.
    expect(find.byType(KRecordTurner), findsNothing);
    expect(host.container.read(pillFlightProvider).look!.coverTurn!(), 0);
  });

  testWidgets('a pill that is hidden does not turn', (tester) async {
    await _pumpPlaying(tester, hidden: true);
    expect(_turn(tester), 0);
    await _expectStill(tester);
  });

  testWidgets('reduced motion: the cover stands still', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await _pumpPlaying(tester);
    await _expectStill(tester);
    expect(_turn(tester), 0);
  });

  testWidgets('the rest of the ring stands out from the pill', (tester) async {
    await _pumpStill(tester, _bubble([]));
    final ground = Theme.of(tester.element(find.byType(BubbleProgressRing)))
        .colorScheme
        .surfaceContainerHigh;
    final track = Color.alphaBlend(_ring(tester).track, ground);
    final shades = [track, ground].map((c) => c.computeLuminance() + 0.05);
    expect(shades.reduce(math.max) / shades.reduce(math.min), greaterThan(1.5));
  });

  testWidgets('cover, play and ✕; the setting adds Next, then Previous', (
    tester,
  ) async {
    final opened = <String>[];
    final host = await _pumpStill(tester, _bubble(opened));
    double x(Finder f) => tester.getCenter(f).dx;
    expect(find.byType(NextButton), findsNothing);
    expect(find.byType(PreviousButton), findsNothing);
    expect(
      x(find.byType(TrackCover)),
      lessThan(x(find.byType(PlayPauseButton))),
    );
    expect(x(find.byType(PlayPauseButton)), lessThan(x(_close)));

    final buttons = host.container.read(bubbleButtonsProvider.notifier);
    await host.run(tester, () => buttons.set(BubbleButtons.next));
    expect(find.byType(NextButton), findsOneWidget);
    expect(find.byType(PreviousButton), findsNothing);
    await host.run(tester, () => buttons.set(BubbleButtons.both));
    expect(
      x(find.byType(PreviousButton)),
      lessThan(x(find.byType(PlayPauseButton))),
    );
    expect(
      x(find.byType(NextButton)),
      greaterThan(x(find.byType(PlayPauseButton))),
    );

    await tester.tap(find.byType(TrackCover));
    expect(opened, ['open']);
  });

  testWidgets('✕ clears the queue and tells a screen reader once', (
    tester,
  ) async {
    final said = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(
      SystemChannels.accessibility,
      (message) async {
        if (message is Map && message['type'] == 'announce') {
          said.add((message['data'] as Map)['message']);
        }
        return null;
      },
    );
    final host = await _pumpStill(tester, _bubble([]));
    await host.tap(tester, _close);
    expect(host.h.c.queueState.items, isEmpty);
    expect(said, ['Playback stopped']);
  });

  testWidgets('a failing clear keeps the queue and the pill', (tester) async {
    final host = await _pumpStill(tester, _bubble([]));
    await host.run(tester, () async {
      await host.h.db.customStatement(
        'CREATE TRIGGER no_delete BEFORE DELETE ON queue_entries '
        "BEGIN SELECT RAISE(ABORT, 'boom'); END",
      );
    });
    await host.tap(tester, _close);
    expect(host.h.c.queueState.items, hasLength(6));
    expect(_close.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'the place is written when the finger lifts, not while it drags',
    (tester) async {
      final host = await _pumpStill(tester, _bubble([]));
      final key = bubblePlaceSetting.key;
      final g = await tester.startGesture(
        tester.getCenter(find.byType(TrackCover)),
      );
      await g.moveBy(const Offset(-250, -200));
      await tester.pump();
      expect(host.h.settings.read(key), isNull);
      await g.up();
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final place = host.container.read(bubblePlaceProvider);
      expect(place.side, BubbleSide.left);
      expect(place.height, inExclusiveRange(0.0, 0.72));
      expect(host.h.settings.read(key), place.encode());
    },
  );

  testWidgets('the ring follows the song without rebuilding the pill, and a '
      'quiet position asks for no frame', (tester) async {
    final positions = StreamController<PlaybackPosition>();
    addTearDown(positions.close);
    final host = await _pumpStill(
      tester,
      _bubble([]),
      overrides: [
        playbackPositionProvider.overrideWith((ref) => positions.stream),
      ],
    );
    await host.run(
      tester,
      () => host.container.read(bubbleHideAfterProvider.notifier).set(0),
    );
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final rebuilt = <Type>[];
    debugOnRebuildDirtyWidget = (element, _) =>
        rebuilt.add(element.widget.runtimeType);
    addTearDown(() => debugOnRebuildDirtyWidget = null);

    for (final second in [15, 30]) {
      positions.add(
        PlaybackPosition(
          entryId: 1,
          position: Duration(seconds: second),
          duration: const Duration(seconds: 60),
        ),
      );
      await tester.pump();
      expect(SchedulerBinding.instance.hasScheduledFrame, isTrue);
      await tester.pump();
      expect(_share(tester), second / 60);
    }
    debugOnRebuildDirtyWidget = null;
    positions.add(
      const PlaybackPosition(
        entryId: 1,
        position: Duration(milliseconds: 30100),
        duration: Duration(seconds: 60),
      ),
    );
    await tester.pump();
    expect(_share(tester), 0.5, reason: 'too small a move to see');
    expect(rebuilt, isNot(contains(BubblePlayer)));
    expect(rebuilt, isNot(contains(KFloatingPill)));
    expect(rebuilt, isNot(contains(BubbleProgressRing)));
    await settleIo(tester);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(SchedulerBinding.instance.hasScheduledFrame, isFalse);
  });

  group('loading', () {
    const shown = PlaybackLoading(
      entryId: 1,
      kind: LoadingKind.opening,
      shown: true,
    );
    const ms = Duration(milliseconds: 1);
    late StreamController<PlaybackLoading> loading;
    late StreamController<PlaybackPosition> positions;

    setUp(() {
      loading = StreamController<PlaybackLoading>.broadcast();
      positions = StreamController<PlaybackPosition>.broadcast();
    });
    tearDown(() async {
      await loading.close();
      await positions.close();
    });

    /// The pill at a quarter of the song, at rest.
    Future<UiHost> pump(WidgetTester tester) async {
      final host = await _pumpStill(
        tester,
        _bubble([]),
        overrides: [
          playbackLoadingProvider.overrideWith((ref) => loading.stream),
          playbackPositionProvider.overrideWith((ref) async* {
            yield _at(15);
            yield* positions.stream;
          }),
        ],
      );
      await host.run(
        tester,
        () => host.container.read(bubbleHideAfterProvider.notifier).set(0),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      return host;
    }

    Future<void> emit(WidgetTester tester, PlaybackLoading value) async {
      loading.add(value);
      await tester.pump();
      await tester.pump();
      // A ticker started by the change takes its first tick here.
      await tester.pump();
    }

    testWidgets('the ring turns, the button keeps its icon, the sound '
        'lands the arc on the progress', (tester) async {
      await pump(tester);
      expect(tester.binding.transientCallbackCount, 0);
      final rebuilt = <Type>[];
      debugOnRebuildDirtyWidget = (element, _) =>
          rebuilt.add(element.widget.runtimeType);
      addTearDown(() => debugOnRebuildDirtyWidget = null);

      await emit(tester, shown);
      final button = tester.widget<KPlayButton>(find.byType(KPlayButton));
      expect(button.loading, false);
      expect(button.tooltip, 'Pause, loading');
      expect(find.byIcon(KIcons.pause), findsOneWidget);
      await tester.pump(ms * 550);
      expect(_arc(tester).start, closeTo(0.5, 0.02));
      expect(_arc(tester).sweep, closeTo(KRingArcMotion.loadingSweep, 0.001));
      await tester.pump(KMotion.loadingHold);

      await emit(tester, PlaybackLoading.none);
      await tester.pump(ms * 150);
      expect(_arc(tester).sweep, inExclusiveRange(0.25, 0.28));
      await tester.pump(KMotion.ringLoadingOut);
      await tester.pump();
      expect(_arc(tester), (start: 0.0, sweep: 0.25, dashed: false));
      expect(tester.binding.transientCallbackCount, 0);
      debugOnRebuildDirtyWidget = null;
      expect(rebuilt, isNot(contains(BubbleProgressRing)));
    });

    testWidgets('a pause while loading shows the progress at once', (
      tester,
    ) async {
      final host = await pump(tester);
      await emit(tester, shown);
      await tester.pump(ms * 400);
      await host.run(tester, host.h.c.pause);
      expect(_arc(tester), (start: 0.0, sweep: 0.25, dashed: false));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(tester.binding.transientCallbackCount, 0);
    });

    testWidgets('a pause while the arc lands shows the progress at once', (
      tester,
    ) async {
      final host = await pump(tester);
      await emit(tester, shown);
      await tester.pump(KMotion.loadingHold);
      await emit(tester, PlaybackLoading.none);
      await tester.pump(ms * 100);
      expect(_arc(tester).start, isNot(0));
      await host.run(tester, host.h.c.pause);
      expect(_arc(tester), (start: 0.0, sweep: 0.25, dashed: false));
      expect(tester.binding.transientCallbackCount, 0);
    });

    testWidgets('a new song draws the old arc back, a seek jumps', (
      tester,
    ) async {
      await pump(tester);
      positions.add(_at(30));
      await tester.pump();
      await tester.pump();
      expect(_share(tester), 0.5);

      positions.add(_at(0, entry: 2));
      await tester.pump();
      await tester.pump();
      await tester.pump();
      await tester.pump(ms * 50);
      expect(_share(tester), inExclusiveRange(0, 0.5));
      await tester.pump(KMotion.ringRetract);
      await tester.pump();
      expect(_share(tester), 0);
      expect(tester.binding.transientCallbackCount, 0);
    });

    testWidgets('reduced motion: a still dashed ring, no frames', (
      tester,
    ) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await pump(tester);
      await emit(tester, shown);
      expect(_arc(tester).dashed, true);
      expect(tester.binding.transientCallbackCount, 0);
      await tester.pump(KMotion.loadingHold);
      await emit(tester, PlaybackLoading.none);
      expect(_arc(tester), (start: 0.0, sweep: 0.25, dashed: false));
      expect(tester.binding.transientCallbackCount, 0);
    });
  });

  testWidgets('a held button shows its tooltip', (tester) async {
    await _pumpStill(tester, _bubble([]));
    await tester.longPress(_close);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Stop playback'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpAndSettle(const Duration(seconds: 3));
  });
}
