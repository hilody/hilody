import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/domain/playback_views.dart';
import 'package:hilody/src/playback/domain/small_player.dart';
import 'package:hilody/src/playback/state/playback_position_provider.dart';
import 'package:hilody/src/playback/state/small_player_providers.dart';
import 'package:hilody/src/playback/ui/bubble_player.dart';
import 'package:hilody/src/playback/ui/bubble_progress_ring.dart';
import 'package:hilody/src/playback/ui/play_pause_button.dart';
import 'package:hilody/src/playback/ui/track_cover.dart';
import 'package:hilody/src/playback/ui/transport_buttons.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/async_settle.dart';
import '../support/ui_host.dart';

final _floor = ValueNotifier<double?>(null);

Widget _bubble(List<String> opened) => BubblePlayer(
  onOpen: () => opened.add('open'),
  floor: _floor,
  hidden: false,
  cardShows: () => false,
);

final _close = find.byIcon(KIcons.close);

double _share(WidgetTester tester) => tester
    .widgetList<CustomPaint>(find.byType(CustomPaint))
    .map((p) => p.painter)
    .whereType<BubbleRingPainter>()
    .single
    .share
    .value;

void main() {
  testWidgets('cover, play and ✕; the setting adds Next, then Previous', (
    tester,
  ) async {
    final opened = <String>[];
    final host = await pumpWithPlayer(tester, _bubble(opened));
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
    final host = await pumpWithPlayer(tester, _bubble([]));
    await host.tap(tester, _close);
    expect(host.h.c.queueState.items, isEmpty);
    expect(said, ['Playback stopped']);
  });

  testWidgets('a failing clear keeps the queue and the pill', (tester) async {
    final host = await pumpWithPlayer(tester, _bubble([]));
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
      final host = await pumpWithPlayer(tester, _bubble([]));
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
    final host = await pumpWithPlayer(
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

  testWidgets('a held button shows its tooltip', (tester) async {
    await pumpWithPlayer(tester, _bubble([]));
    await tester.longPress(_close);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Stop playback'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpAndSettle(const Duration(seconds: 3));
  });
}
