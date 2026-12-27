import 'package:hilody/src/playback/domain/play_failure.dart';
import 'package:hilody/src/playback/state/play_failure_providers.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter/services.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody/src/media/domain/remote_covers.dart';
import 'package:hilody/src/media/domain/remote_track_info.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody/src/media/state/remote_covers_provider.dart';
import 'package:hilody/src/playback/state/track_info_providers.dart';
import 'package:hilody/src/playback/ui/track_cover.dart';
import 'package:hilody/src/playback/domain/audio_engine.dart';
import 'package:hilody/src/playback/domain/play_intent.dart';
import 'package:hilody/src/playback/domain/small_player.dart';
import 'package:hilody/src/playback/state/small_player_providers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/ui/flight_source.dart';
import 'package:hilody/src/playback/ui/mini_player.dart';
import 'package:hilody/src/playback/ui/mini_player_body.dart';
import 'package:hilody/src/playback/ui/mini_seek_band.dart';
import 'package:hilody/src/playback/ui/play_pause_button.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/async_settle.dart';
import '../../support/fake_remote_covers.dart';
import '../support/ui_host.dart';
import '../../support/icon_button_finders.dart';

class _RecordingPullDrag implements KPullDrag {
  _RecordingPullDrag({required this.onUpdate, required this.onEnd});

  final double Function(double dp) onUpdate;
  final void Function(double dpPerSecond) onEnd;
  bool _alive = true;

  @override
  bool get alive => _alive;

  @override
  double update(double dp) => _alive ? onUpdate(dp) : 0;

  @override
  void end(double dpPerSecond) {
    if (!_alive) return;
    _alive = false;
    onEnd(dpPerSecond);
  }

  @override
  void cancel() {
    _alive = false;
  }
}

/// The card as the dock hosts it: shown while a track is current, with the
/// dock's 8 dp around it (the card has no margin of its own).
Widget _player(List<String> events) => Align(
  alignment: Alignment.bottomCenter,
  child: Consumer(
    builder: (context, ref, _) => ref.watch(hasCurrentTrackProvider)
        ? Padding(
            padding: const EdgeInsets.all(8),
            child: MiniPlayer(
              onOpen: () => events.add('open'),
              onOpenQueue: () => events.add('queue'),
            ),
          )
        : const SizedBox.shrink(),
  ),
);

void main() {
  testWidgets('shows nothing without a current track', (tester) async {
    await pumpWithPlayer(tester, _player([]), play: false);
    expect(find.byType(MiniSeekBand), findsNothing);
    expect(find.byType(PlayPauseButton), findsNothing);
  });

  for (final (name, brightness, scale) in [
    ('light', Brightness.light, 1.0),
    ('dark', Brightness.dark, 1.0),
    ('text 150%', Brightness.light, 1.5),
  ]) {
    testWidgets('shows title, controls and progress ($name)', (tester) async {
      await pumpWithPlayer(
        tester,
        _player([]),
        brightness: brightness,
        textScale: scale,
      );
      expect(find.text('T0'), findsOneWidget);
      expect(find.byType(PlayPauseButton), findsOneWidget);
      expect(find.byType(MiniSeekBand), findsOneWidget);
      expect(byIconButton('Next'), findsOneWidget);
    });
  }

  testWidgets('Next keeps the quiet colour in the mini player', (tester) async {
    await pumpWithPlayer(tester, _player([]));
    final scheme = Theme.of(tester.element(find.byType(MiniPlayer)))
        .colorScheme;
    expect(glyphColorOf(tester, byIconButton('Next')), scheme.onSurfaceVariant);
  });

  testWidgets(
    'mini Play has a filled 44 dp disc and 48 dp target, Next stays plain',
    (tester) async {
      await pumpWithPlayer(tester, _player([]));
      final play = tester.widget<KPlayButton>(find.byType(KPlayButton));
      expect(play.filled, isTrue);
      expect(play.size, 44);
      expect(play.iconSize, KIconSize.md);
      expect(tester.getSize(find.byType(KPlayButton)), const Size.square(48));
      final next = tester.widget<KIconButton>(byIconButton('Next'));
      expect(next.size, KIconSize.md);
      expect(
        tester.getSize(byIconButton('Next')),
        const Size(KIconSize.md + 16, KIconSize.md),
      );
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.linux,
    }),
  );

  for (final scale in [1.5, 2.0]) {
    testWidgets('title uses the song row size and fits at text scale $scale', (
      tester,
    ) async {
      await pumpWithPlayer(tester, _player([]), textScale: scale);
      final title = tester.widget<Text>(find.text('T0'));
      expect(title.style?.fontSize, KMediaCardMetrics.titleSize);
      expect(title.style?.fontWeight, FontWeight.w600);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('placeholder seed of a track with an album is its album key', (
    tester,
  ) async {
    final host = await pumpWithPlayer(tester, _player([]), play: false);
    await host.run(tester, () async {
      await host.h.db
          .update(host.h.db.tracks)
          .write(
            const TracksCompanion(
              albumArtistKey: Value('artist'),
              albumTitleKey: Value('album'),
            ),
          );
      await host.h.play();
    });
    await settleIo(tester);
    final cover = tester.widget<TrackCover>(find.byType(TrackCover));
    expect(cover.art.seed, AlbumKey('artist', 'album').encode());
  });

  testWidgets('a plugin song shows the thumb file of the covers port', (
    tester,
  ) async {
    final covers = FakeRemoteCovers(
      answer: const RemoteCoverFiles(
        thumbPath: '/cache/online-covers/g/a.thumb.jpg',
        fullPath: '/cache/online-covers/g/a.full.jpg',
      ),
    );
    addTearDown(covers.close);
    await pumpWithPlayer(
      tester,
      _player([]),
      overrides: [
        remoteCoversProvider.overrideWithValue(covers),
        trackInfoProvider.overrideWith(
          (ref, id) => Stream.value(
            TrackInfo(
              id: id,
              title: 'Shape of You',
              status: TrackAvailability.remote,
              relPath: '',
              remote: const RemoteTrackInfo(
                sourceId: 1,
                installId: 'inst',
                locator: 'a',
              ),
            ),
          ),
        ),
      ],
    );
    await settleIo(tester);
    final cover = tester.widget<KCover>(
      find.descendant(
        of: find.byType(TrackCover),
        matching: find.byType(KCover),
      ),
    );
    expect(
      (cover.image! as FileImage).file.path,
      '/cache/online-covers/g/a.thumb.jpg',
    );
    expect(covers.loads.single.ref.itemId, 'a');
  });

  Finder card() => find.byWidgetPredicate(
    (w) => w is SizedBox && w.height == MiniPlayer.height,
  );

  testWidgets('card is 72 dp high, radius 24, a 56 dp cover of radius 16', (
    tester,
  ) async {
    final flight = FlightSource();
    await pumpWithPlayer(
      tester,
      Align(
        alignment: Alignment.bottomCenter,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: MiniPlayer(onOpen: () {}, onOpenQueue: () {}, flight: flight),
        ),
      ),
    );
    expect(MiniPlayer.height, 72);
    expect(tester.getSize(card()).height, 72);
    final cover = tester.widget<TrackCover>(find.byType(TrackCover));
    expect(cover.dimension, KMediaCard.coverSize);
    expect(cover.radius, const BorderRadius.all(Radius.circular(16)));
    expect(cover.radius, MiniPlayerBody.coverRadius);
    // Where a flight from the pill lands.
    expect(
      tester.getRect(find.byType(TrackCover)),
      MiniPlayerBody.coverRect(
        tester.getRect(find.byType(KFloatingBlock)),
        TextDirection.ltr,
      ),
    );
    expect(flight.look!.coverRadius, MiniPlayerBody.coverRadius);
    // Song rows keep their own corner.
    expect(KMediaCard.coverRadius, isNot(MiniPlayerBody.coverRadius));
    final material = tester.widget<Material>(
      find
          .descendant(
            of: find.byType(KFloatingBlock),
            matching: find.byType(Material),
          )
          .first,
    );
    expect(material.elevation, 0);
    expect(
      material.shape,
      RoundedRectangleBorder(borderRadius: KRadius.floating),
    );
    expect(KRadius.floating.topLeft, const Radius.circular(24));
  });

  testWidgets('the card ends 6 dp after Next', (tester) async {
    await pumpWithPlayer(tester, _player([]));
    final next = tester.getRect(byIconButton('Next'));
    final card = tester.getRect(find.byType(KFloatingBlock));
    expect(card.right - next.right, MiniPlayer.endPadding);
    expect(MiniPlayer.endPadding, 6);
  });

  testWidgets('a tap in the 6 dp strip after Next opens Now Playing', (
    tester,
  ) async {
    final events = <String>[];
    await pumpWithPlayer(tester, _player(events));
    final next = tester.getRect(byIconButton('Next'));
    await tester.tapAt(Offset(next.right + 3, next.center.dy));
    await tester.pump();
    expect(events, ['open']);
  });

  for (final scale in [1.5, 2.0, 3.0]) {
    testWidgets('title and artist stay in a 72 dp card at text scale $scale', (
      tester,
    ) async {
      final host = await pumpWithPlayer(
        tester,
        _player([]),
        play: false,
        textScale: scale,
      );
      await host.run(tester, () async {
        await host.h.db.customStatement(
          "UPDATE tracks SET artist = 'Art' WHERE title = 'T0'",
        );
        await host.h.play();
      });
      await settleIo(tester);
      expect(tester.takeException(), isNull);
      expect(tester.getSize(card()).height, 72);
      final cardRect = tester.getRect(card());
      expect(
        tester.getRect(find.text('T0')).top,
        greaterThanOrEqualTo(cardRect.top),
      );
      expect(
        tester.getRect(find.text('Art')).bottom,
        lessThanOrEqualTo(cardRect.bottom),
      );
      final shown = MediaQuery.textScalerOf(tester.element(find.text('T0')));
      expect(
        shown.scale(100) / 100,
        lessThanOrEqualTo(
          MiniPlayerBody.maxTextScale(MiniPlayer.height) + 1e-9,
        ),
      );
    });
  }

  testWidgets('tap on the gap between the text and Pause opens Now Playing', (
    tester,
  ) async {
    final events = <String>[];
    await pumpWithPlayer(tester, _player(events));
    final pause = tester.getTopLeft(byAnyIconButton('Pause'));
    await tester.tapAt(Offset(pause.dx - 6, pause.dy + 10));
    await tester.pump();
    expect(events, ['open']);
  });

  testWidgets('tapping Pause only pauses, it does not open Now Playing', (
    tester,
  ) async {
    final events = <String>[];
    final host = await pumpWithPlayer(tester, _player(events));
    await host.tap(tester, byAnyIconButton('Pause'));
    expect(events, isEmpty);
    expect(host.h.c.intent, PlayIntent.paused);
  });

  testWidgets('holding Pause leaves the card untouched', (tester) async {
    final events = <String>[];
    await pumpWithPlayer(tester, _player(events));
    final gesture = await tester.startGesture(
      tester.getCenter(byAnyIconButton('Pause')),
    );
    await tester.pump(const Duration(milliseconds: 100));
    final scale = tester.widget<AnimatedScale>(
      find.descendant(
        of: find.byType(KPressable),
        matching: find.byType(AnimatedScale),
      ),
    );
    expect(scale.scale, 1);
    await tester.pump(const Duration(milliseconds: 700));
    await gesture.up();
    await tester.pump();
    expect(events, isEmpty);
  });

  testWidgets(
    'a tap with a second finger opens Now Playing while Pause is held',
    (tester) async {
      final events = <String>[];
      final host = await pumpWithPlayer(tester, _player(events));
      final first = await tester.startGesture(
        tester.getCenter(byAnyIconButton('Pause')),
      );
      final second = await tester.startGesture(
        tester.getCenter(find.text('T0')),
        pointer: 2,
      );
      await tester.pump(const Duration(milliseconds: 100));
      await second.up();
      await tester.pump();
      expect(events, ['open']);
      // Releasing Pause starts controller (database) work that needs real
      // time: release in the real zone, as UiHost.tap does.
      await host.run(tester, first.up);
      await tester.pump(const Duration(milliseconds: 700));
      expect(events, ['open']);
    },
  );

  testWidgets('holding the card with a second finger opens the queue once, '
      'from that finger only', (tester) async {
    final events = <String>[];
    final host = await pumpWithPlayer(tester, _player(events));
    final first = await tester.startGesture(
      tester.getCenter(byAnyIconButton('Pause')),
    );
    // Finger 1 alone for longer than the long-press time: no queue.
    await tester.pump(const Duration(milliseconds: 700));
    expect(events, isEmpty);
    final second = await tester.startGesture(
      tester.getCenter(find.text('T0')),
      pointer: 2,
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(events, isEmpty);
    await tester.pump(const Duration(milliseconds: 200));
    expect(events, ['queue']);
    await second.up();
    // Releasing Pause starts controller (database) work that needs real
    // time: release in the real zone, as UiHost.tap does.
    await host.run(tester, first.up);
    await tester.pump(const Duration(milliseconds: 700));
    expect(events, ['queue']);
  });

  testWidgets('tap opens Now Playing', (tester) async {
    final events = <String>[];
    await pumpWithPlayer(tester, _player(events));
    await tester.tapAt(tester.getCenter(find.text('T0')));
    await tester.pump();
    expect(events, ['open']);
  });

  testWidgets('swipe up feeds the panel pull drag with deltas and velocity', (
    tester,
  ) async {
    final deltas = <double>[];
    double? endVelocity;
    await pumpWithPlayer(
      tester,
      Align(
        alignment: Alignment.bottomCenter,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: MiniPlayer(
            onOpen: () {},
            onOpenQueue: () {},
            onPullUp: () => _RecordingPullDrag(
              onUpdate: (dp) {
                deltas.add(dp);
                return dp;
              },
              onEnd: (v) => endVelocity = v,
            ),
          ),
        ),
      ),
    );
    final g = await tester.startGesture(tester.getCenter(find.text('T0')));
    await g.moveBy(
      const Offset(0, -25),
      timeStamp: const Duration(milliseconds: 10),
    );
    await g.moveBy(
      const Offset(0, -25),
      timeStamp: const Duration(milliseconds: 20),
    );
    await g.moveBy(
      const Offset(0, -20),
      timeStamp: const Duration(milliseconds: 30),
    );
    await g.up(timeStamp: const Duration(milliseconds: 35));
    await tester.pump();
    expect(deltas.fold<double>(0, (a, b) => a + b), closeTo(70, 1e-3));
    expect(deltas.every((d) => d <= 30), isTrue);
    expect(endVelocity, isNotNull);
    expect(endVelocity!, greaterThan(0));
  });

  testWidgets('Enter opens when focused', (tester) async {
    final events = <String>[];
    await pumpWithPlayer(tester, _player(events));
    // The card is the first focusable thing; Tab reaches it.
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(events, ['open']);
  });

  testWidgets('keyboard focus on the card draws the primary ring and no grey '
      'fill; a click does not', (tester) async {
    await pumpWithPlayer(tester, _player([]));
    final ring = find
        .descendant(
          of: find.byType(MiniPlayer),
          matching: find.byType(KFocusRing),
        )
        .first;
    expect(tester.widget<KFocusRing>(ring).visible, isFalse);

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    final shown = tester.widget<KFocusRing>(ring);
    expect(shown.visible, isTrue);
    expect(shown.inset, KPressable.ringInset);
    final ink = tester.widget<InkWell>(
      find.descendant(
        of: find.byType(KPressable),
        matching: find.byType(InkWell),
      ),
    );
    expect(ink.focusColor, Colors.transparent);

    // A click on the card: the ring goes.
    await tester.tapAt(
      tester.getTopLeft(find.byType(MiniPlayer)) + const Offset(40, 20),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    expect(tester.widget<KFocusRing>(ring).visible, isFalse);
  });

  testWidgets('focus on the seek band takes the ring off the card', (
    tester,
  ) async {
    final host = await pumpWithPlayer(tester, _player([]));
    host.h.engine.emit(
      EngineLoaded(host.h.loadedToken, const Duration(minutes: 3)),
    );
    await tester.pump();
    final ring = find
        .descendant(
          of: find.byType(MiniPlayer),
          matching: find.byType(KFocusRing),
        )
        .first;
    for (var i = 0; i < 8; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump(const Duration(milliseconds: 50));
      final onBand =
          FocusManager.instance.primaryFocus?.context
              ?.findAncestorWidgetOfExactType<MiniSeekBand>() !=
          null;
      if (onBand) {
        expect(tester.widget<KFocusRing>(ring).visible, isFalse);
        return;
      }
    }
    fail('Tab never reached the seek band');
  });

  testWidgets(
    'long press 500 ms opens the queue with a haptic, not Now Playing',
    (tester) async {
      final events = <String>[];
      final haptics = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'HapticFeedback.vibrate') {
            haptics.add(call.arguments as String);
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await pumpWithPlayer(tester, _player(events));
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('T0')),
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(events, isEmpty);
      await tester.pump(const Duration(milliseconds: 150));
      expect(events, ['queue']);
      expect(haptics, isNotEmpty);
      await gesture.up();
      await tester.pump();
      expect(events, ['queue']);
    },
  );

  testWidgets('a 10 dp move cancels the long press', (tester) async {
    final events = <String>[];
    await pumpWithPlayer(tester, _player(events));
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('T0')),
    );
    await gesture.moveBy(const Offset(0, 12));
    await tester.pump(const Duration(milliseconds: 700));
    expect(events, isNot(contains('queue')));
    await gesture.up();
    await tester.pump();
  });

  testWidgets(
    'the filled mini control announces and toggles playback in Vietnamese',
    (tester) async {
      final host = await pumpWithPlayer(
        tester,
        Builder(
          builder: (context) => Localizations.override(
            context: context,
            locale: const Locale('vi'),
            delegates: GlobalMaterialLocalizations.delegates,
            child: _player([]),
          ),
        ),
      );
      final button = find.byType(KPlayButton);
      void check(String label) {
        expect(tester.widget<KPlayButton>(button).filled, isTrue);
        expect(
          find.semantics.byLabel(label).evaluate().single,
          isSemantics(label: label, isButton: true, hasTapAction: true),
        );
      }

      check('Tạm dừng');
      await host.tap(tester, button);
      expect(host.h.c.intent, PlayIntent.paused);
      check('Phát');
      await host.tap(tester, button);
      expect(host.h.c.intent, PlayIntent.playing);
      check('Tạm dừng');
    },
  );

  testWidgets('Next moves to the second track', (tester) async {
    final host = await pumpWithPlayer(tester, _player([]));
    await host.tap(tester, byIconButton('Next'));
    expect(host.h.c.queueState.currentItem?.trackId, host.h.tracks[1]);
    expect(find.text('T1'), findsOneWidget);
  });

  testWidgets('holding Play does not open the queue', (tester) async {
    final events = <String>[];
    await pumpWithPlayer(tester, _player(events));
    final gesture = await tester.startGesture(
      tester.getCenter(byAnyIconButton('Pause')),
    );
    await tester.pump(const Duration(milliseconds: 700));
    await gesture.up();
    await tester.pump();
    expect(events, isNot(contains('queue')));
  });

  testWidgets('semantics offer open and queue as actions', (tester) async {
    final events = <String>[];
    final handle = tester.ensureSemantics();
    await pumpWithPlayer(tester, _player(events));
    final data = tester
        .getSemantics(
          find.byWidgetPredicate(
            (w) => w is Semantics && w.properties.label == 'Player',
          ),
        )
        .getSemanticsData();
    final labels = [
      for (final id in data.customSemanticsActionIds!)
        CustomSemanticsAction.getAction(id)!.label,
    ];
    expect(labels, containsAll(['Open Now Playing', 'Queue']));
    handle.dispose();
  });

  group('a hold on the cover', () {
    Future<List<String>> pump(
      WidgetTester tester, {
      TextDirection direction = TextDirection.ltr,
      List<UiHost>? hosts,
    }) async {
      final events = <String>[];
      final host = await pumpWithPlayer(
        tester,
        Directionality(textDirection: direction, child: _player(events)),
      );
      hosts?.add(host);
      return events;
    }

    /// What a hold at [at] does.
    Future<String> hold(
      WidgetTester tester,
      UiHost host,
      List<String> events,
      Offset at,
    ) async {
      events.clear();
      await host.run(
        tester,
        () => host.container
            .read(smallPlayerProvider.notifier)
            .set(SmallPlayer.card),
      );
      final finger = await tester.startGesture(at);
      await tester.pump(const Duration(milliseconds: 600));
      await finger.up();
      await tester.pump();
      final bubble =
          host.container.read(smallPlayerProvider) == SmallPlayer.bubble;
      return [...events, if (bubble) 'bubble'].join(' ');
    }

    for (final direction in TextDirection.values) {
      testWidgets('switches to the pill, a hold elsewhere opens the queue '
          '(${direction.name})', (tester) async {
        final hosts = <UiHost>[];
        final events = await pump(tester, direction: direction, hosts: hosts);
        final host = hosts.single;
        final card = tester.getRect(find.byType(KFloatingBlock));
        Offset at(double fromStart, [double? y]) => Offset(
          direction == TextDirection.ltr
              ? card.left + fromStart
              : card.right - fromStart,
          y ?? card.center.dy,
        );
        final band = tester.getRect(find.byType(MiniSeekBand)).top;
        for (final (place, does) in [
          (at(7), 'queue'),
          (at(9), 'bubble'),
          (at(63), 'bubble'),
          (at(65), 'queue'),
          (at(36, card.top + 2), 'bubble'),
          (at(36, band - 1), 'bubble'),
          (at(36, band + 1), 'queue'),
          (tester.getCenter(find.text('T0')), 'queue'),
        ]) {
          expect(
            await hold(tester, host, events, place),
            does,
            reason: '$place',
          );
        }
      });
    }

    testWidgets('sets the pill to cover, play and ✕; neither the release nor '
        'a drag after it does anything more', (tester) async {
      final hosts = <UiHost>[];
      final events = await pump(tester, hosts: hosts);
      final host = hosts.single;
      await host.run(
        tester,
        () => host.container
            .read(bubbleButtonsProvider.notifier)
            .set(BubbleButtons.both),
      );
      final card = tester.getRect(find.byType(KFloatingBlock));
      final finger = await tester.startGesture(
        card.centerLeft + const Offset(36, 0),
      );
      await tester.pump(const Duration(milliseconds: 600));
      expect(host.container.read(smallPlayerProvider), SmallPlayer.bubble);
      expect(host.container.read(bubbleButtonsProvider), BubbleButtons.none);
      await finger.moveBy(const Offset(0, 100));
      await tester.pump();
      await finger.up();
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(events, isEmpty);
      expect(host.h.c.queueState.items, hasLength(6));
    });

    testWidgets('a screen reader action does the same', (tester) async {
      final handle = tester.ensureSemantics();
      final hosts = <UiHost>[];
      await pump(tester, hosts: hosts);
      final host = hosts.single;
      final node = tester.getSemantics(
        find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.label == 'Player',
        ),
      );
      tester.binding.pipelineOwner.semanticsOwner!.performAction(
        node.id,
        SemanticsAction.customAction,
        CustomSemanticsAction.getIdentifier(
          const CustomSemanticsAction(label: 'Switch to bubble'),
        ),
      );
      await tester.pump();
      expect(host.container.read(smallPlayerProvider), SmallPlayer.bubble);
      handle.dispose();
    });
  });

  group('drags on the card', () {
    const total = Duration(seconds: 200);

    Future<void> loaded(WidgetTester tester, UiHost host) async {
      await host.run(
        tester,
        () async => host.h.engine.emit(EngineLoaded(host.h.loadedToken, total)),
      );
      await settleIo(tester);
    }

    Rect band(WidgetTester tester) => tester.getRect(find.byType(MiniSeekBand));

    Future<Duration> position(WidgetTester tester, UiHost host) async =>
        (await tester.runAsync(() => host.h.c.position.first))!.position;

    bool sought(UiHost host) =>
        host.h.engine.commands.any((c) => c.startsWith('seek:'));

    testWidgets('a short horizontal drag on the body opens nothing', (
      tester,
    ) async {
      final events = <String>[];
      final host = await pumpWithPlayer(tester, _player(events));
      final g = await tester.startGesture(tester.getCenter(find.text('T0')));
      await g.moveBy(const Offset(-12, 0));
      await tester.pump();
      await host.run(tester, g.up);
      expect(events, isEmpty, reason: 'the arena is won, the tap is not');
      expect(host.h.c.queueState.current, 0, reason: 'too short to change');
    });

    testWidgets('a 6 dp wobble is still a tap', (tester) async {
      final events = <String>[];
      await pumpWithPlayer(tester, _player(events));
      final g = await tester.startGesture(tester.getCenter(find.text('T0')));
      await g.moveBy(const Offset(6, 0));
      await g.up();
      await tester.pump();
      expect(events, ['open']);
    });

    testWidgets('a drag in the band seeks by where it ends', (tester) async {
      final events = <String>[];
      final host = await pumpWithPlayer(tester, _player(events));
      await loaded(tester, host);
      final b = band(tester);
      final g = await tester.startGesture(Offset(b.left + 96, b.center.dy));
      await g.moveBy(const Offset(60, 0));
      await host.run(tester, g.up);
      final fraction = 156 / b.width;
      expect(
        (await position(tester, host)).inMilliseconds,
        closeTo(total.inMilliseconds * fraction, total.inMilliseconds * 0.01),
      );
      expect(events, isEmpty);
    });

    testWidgets('a vertical drag that starts in the band still seeks', (
      tester,
    ) async {
      final events = <String>[];
      final host = await pumpWithPlayer(tester, _player(events));
      await loaded(tester, host);
      final b = band(tester);
      final g = await tester.startGesture(Offset(b.left + 192, b.center.dy));
      await g.moveBy(const Offset(0, -40));
      await host.run(tester, g.up);
      expect(
        (await position(tester, host)).inMilliseconds,
        closeTo(total.inMilliseconds / 2, total.inMilliseconds * 0.01),
      );
      expect(events, isEmpty, reason: 'not a swipe up');
    });

    testWidgets('a tap on the band opens Now Playing and does not seek', (
      tester,
    ) async {
      final events = <String>[];
      final host = await pumpWithPlayer(tester, _player(events));
      await loaded(tester, host);
      final b = band(tester);
      await tester.tapAt(Offset(b.left + 300, b.center.dy));
      await tester.pump();
      expect(events, ['open']);
      expect(sought(host), isFalse);
    });

    testWidgets('a track that cannot seek: a band drag moves the card', (
      tester,
    ) async {
      final events = <String>[];
      final host = await pumpWithPlayer(tester, _player(events));
      final b = band(tester);
      final g = await tester.startGesture(Offset(b.left + 96, b.center.dy));
      await g.moveBy(Offset(0, -(KPanelFeel.commitDistance + 10)));
      await g.up();
      await tester.pump();
      expect(events, ['open'], reason: 'a swipe up, as anywhere on the card');
      expect(sought(host), isFalse);
    });

    testWidgets('the track changing mid-drag drops the seek', (tester) async {
      final host = await pumpWithPlayer(tester, _player([]));
      await loaded(tester, host);
      final b = band(tester);
      final g = await tester.startGesture(Offset(b.left + 96, b.center.dy));
      await g.moveBy(const Offset(60, 0));
      await host.run(tester, host.h.c.next);
      await host.run(tester, g.up);
      expect(sought(host), isFalse);
    });

    testWidgets('a cancelled band drag does not seek', (tester) async {
      final host = await pumpWithPlayer(tester, _player([]));
      await loaded(tester, host);
      final b = band(tester);
      final g = await tester.startGesture(Offset(b.left + 96, b.center.dy));
      await g.moveBy(const Offset(60, 0));
      await host.run(tester, g.cancel);
      expect(sought(host), isFalse);
    });

    testWidgets('a drag that starts on Pause does not seek', (tester) async {
      final events = <String>[];
      final host = await pumpWithPlayer(tester, _player(events));
      await loaded(tester, host);
      final g = await tester.startGesture(
        tester.getCenter(byAnyIconButton('Pause')),
      );
      await g.moveBy(const Offset(-60, 0));
      await host.run(tester, g.up);
      expect(sought(host), isFalse);
      expect(events, isEmpty);
    });

    testWidgets('holding in the band opens the queue', (tester) async {
      final events = <String>[];
      final host = await pumpWithPlayer(tester, _player(events));
      await loaded(tester, host);
      final b = band(tester);
      final g = await tester.startGesture(Offset(b.left + 96, b.center.dy));
      await tester.pump(const Duration(milliseconds: 600));
      expect(events, ['queue']);
      await g.up();
      await tester.pump();
      expect(events, ['queue']);
      expect(sought(host), isFalse);
    });

    testWidgets('a touch in the system gesture inset is not taken, a mouse '
        'is', (tester) async {
      final events = <String>[];
      await pumpWithPlayer(
        tester,
        Align(
          alignment: Alignment.bottomCenter,
          child: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(systemGestureInsets: const EdgeInsets.only(left: 30)),
              child: MiniPlayer(
                onOpen: () => events.add('open'),
                onOpenQueue: () => events.add('queue'),
              ),
            ),
          ),
        ),
      );
      final card = tester.getRect(find.byType(MiniPlayer));
      final start = Offset(card.left + 12, card.center.dy - 8);
      // The touch is declined: its upward drag is no swipe up.
      final touch = await tester.startGesture(start);
      await touch.moveBy(const Offset(0, -60));
      await touch.up();
      await tester.pump();
      expect(events, isEmpty);
      // The same place with a mouse is an ordinary swipe up.
      final mouse = await tester.startGesture(
        start,
        kind: PointerDeviceKind.mouse,
      );
      await mouse.moveBy(Offset(0, -(KPanelFeel.commitDistance + 10)));
      await mouse.up();
      await tester.pump();
      expect(events, ['open']);
    });

    testWidgets('semantics: increase seeks 5 s on the band slider', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final host = await pumpWithPlayer(tester, _player([]));
      await loaded(tester, host);
      await host.run(
        tester,
        () async => tester.semantics.increase(
          find.semantics.byLabel('Playback position'),
        ),
      );
      expect(await position(tester, host), const Duration(seconds: 5));
      handle.dispose();
    });
  });

  group('swipe down, swipe up and actions', () {
    Future<void> settle(WidgetTester tester, UiHost host) async {
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await settleIo(tester);
      await host.run(tester, () async {});
      await tester.pump(const Duration(seconds: 1));
      await settleIo(tester);
    }

    /// A vertical drag of [dy] over [ms], released in the real zone so the
    /// stop it may start can finish.
    Future<void> swipe(
      WidgetTester tester,
      UiHost host,
      double dy, {
      int ms = 400,
      int steps = 6,
    }) async {
      final g = await tester.startGesture(tester.getCenter(find.text('T0')));
      for (var i = 1; i <= steps; i++) {
        await g.moveBy(
          Offset(0, dy / steps),
          timeStamp: Duration(milliseconds: ms * i ~/ steps),
        );
      }
      await host.run(
        tester,
        () => g.up(timeStamp: Duration(milliseconds: ms + 1)),
      );
      await settle(tester, host);
    }

    Future<void> expectStopped(UiHost host, WidgetTester tester) async {
      expect(find.byType(PlayPauseButton), findsNothing);
      expect(host.h.c.queueState.items, isEmpty);
      final view = await tester.runAsync(() => host.h.c.queueView.first);
      expect(view!.items, isEmpty);
      expect(host.h.settings.read('playback.queue.current_entry'), isNull);
      expect(host.h.settings.read('playback.position_ms'), 0);
    }

    testWidgets('down past 48 dp stops, clears the queue and the session', (
      tester,
    ) async {
      final host = await pumpWithPlayer(tester, _player([]));
      await swipe(tester, host, 60);
      await expectStopped(host, tester);
      expect(host.h.notices, isEmpty, reason: 'no snack bar, no notice');
    });

    testWidgets('down short of 48 dp and slow springs back', (tester) async {
      final host = await pumpWithPlayer(tester, _player([]));
      final before = tester.getTopLeft(find.byType(MiniPlayerBody));
      await swipe(tester, host, 30);
      expect(host.h.c.queueState.items, hasLength(6));
      expect(host.h.c.intent, PlayIntent.playing);
      expect(tester.getTopLeft(find.byType(MiniPlayerBody)), before);
    });

    testWidgets('a fast fling over 20 dp stops', (tester) async {
      final host = await pumpWithPlayer(tester, _player([]));
      await swipe(tester, host, 20, ms: 24, steps: 3);
      await expectStopped(host, tester);
    });

    testWidgets('reduced motion: stopped after one pump', (tester) async {
      final host = await pumpWithPlayer(
        tester,
        Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: _player([]),
          ),
        ),
      );
      final g = await tester.startGesture(tester.getCenter(find.text('T0')));
      await g.moveBy(const Offset(0, 70));
      await host.run(tester, g.up);
      await tester.pump();
      await settleIo(tester);
      await expectStopped(host, tester);
      // Providers of the gone card close their streams on a zero timer.
      await tester.pump(const Duration(milliseconds: 50));
    });

    testWidgets('the card leaving the tree in the middle of the drop still '
        'stops playback', (tester) async {
      final host = await pumpWithPlayer(tester, _player([]));
      final g = await tester.startGesture(tester.getCenter(find.text('T0')));
      await g.moveBy(const Offset(0, 70));
      await host.run(tester, g.up);
      await tester.pump(const Duration(milliseconds: 40));
      // The card is built and disposed outside the fake zone, as in the app,
      // so the stop it starts from dispose can reach the database.
      await tester.runAsync(() => tester.pumpWidget(const SizedBox()));
      await tester.runAsync(host.h.settle);
      expect(host.h.c.queueState.items, isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a failing clear keeps the queue and the card comes back', (
      tester,
    ) async {
      final events = <String>[];
      final host = await pumpWithPlayer(tester, _player(events));
      await host.run(tester, () async {
        await host.h.db.customStatement(
          'CREATE TRIGGER no_delete BEFORE DELETE ON queue_entries '
          "BEGIN SELECT RAISE(ABORT, 'boom'); END",
        );
      });
      final rest = tester.getTopLeft(find.byType(MiniPlayerBody));
      await swipe(tester, host, 70);
      expect(host.h.c.queueState.items, hasLength(6));
      expect(tester.getTopLeft(find.byType(MiniPlayerBody)), rest);
      // The card takes touches again: a tap opens Now Playing.
      await tester.tap(find.text('T0'));
      await tester.pump();
      expect(events, ['open']);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a song picked while the card drops brings it back', (
      tester,
    ) async {
      final events = <String>[];
      final host = await pumpWithPlayer(tester, _player(events));
      final rest = tester.getTopLeft(find.byType(MiniPlayerBody));
      final g = await tester.startGesture(tester.getCenter(find.text('T0')));
      await g.moveBy(const Offset(0, 70));
      await host.run(tester, g.up);
      await tester.pump(const Duration(milliseconds: 40));
      await host.run(tester, host.h.play);
      await settle(tester, host);
      expect(
        host.h.c.queueState.items,
        hasLength(6),
        reason: 'new queue stays',
      );
      expect(tester.getTopLeft(find.byType(MiniPlayerBody)), rest);
      await tester.tap(find.text('T0'));
      await tester.pump();
      expect(events, ['open']);
    });

    testWidgets('up never moves the card down, even if the finger does', (
      tester,
    ) async {
      final host = await pumpWithPlayer(tester, _player([]));
      final rest = tester.getTopLeft(find.byType(MiniPlayerBody)).dy;
      final g = await tester.startGesture(tester.getCenter(find.text('T0')));
      await g.moveBy(const Offset(0, -20));
      await g.moveBy(const Offset(0, 60));
      await tester.pump();
      expect(tester.getTopLeft(find.byType(MiniPlayerBody)).dy, rest);
      await host.run(tester, g.up);
      await settle(tester, host);
    });

    group('after a long press the same touch does nothing', () {
      Future<void> hold(WidgetTester tester, UiHost host, Offset by) async {
        final g = await tester.startGesture(tester.getCenter(find.text('T0')));
        await tester.pump(const Duration(milliseconds: 600));
        for (var i = 1; i <= 6; i++) {
          await g.moveBy(
            by / 6,
            timeStamp: Duration(milliseconds: 600 + i * 50),
          );
        }
        await host.run(
          tester,
          () => g.up(timeStamp: const Duration(milliseconds: 1000)),
        );
        await settle(tester, host);
      }

      testWidgets('then down 70: the queue is not cleared', (tester) async {
        final events = <String>[];
        final host = await pumpWithPlayer(tester, _player(events));
        final rest = tester.getTopLeft(find.byType(MiniPlayerBody));
        await hold(tester, host, const Offset(0, 70));
        expect(events, ['queue']);
        expect(host.h.c.queueState.items, hasLength(6));
        expect(tester.getTopLeft(find.byType(MiniPlayerBody)), rest);
      });

      testWidgets('then left 150: the track does not change', (tester) async {
        final events = <String>[];
        final host = await pumpWithPlayer(tester, _player(events));
        await hold(tester, host, const Offset(-150, 0));
        expect(events, ['queue']);
        expect(host.h.c.queueState.current, 0);
      });
    });

    group('a second finger during a drag is ignored', () {
      Offset onCard(WidgetTester tester) =>
          tester.getCenter(find.text('T0')) + const Offset(20, 0);

      testWidgets('vertical: the first finger still settles the card', (
        tester,
      ) async {
        final events = <String>[];
        final host = await pumpWithPlayer(tester, _player(events));
        final rest = tester.getTopLeft(find.byType(MiniPlayerBody));
        final g = await tester.startGesture(tester.getCenter(find.text('T0')));
        await g.moveBy(const Offset(0, 20));
        await tester.pump();
        final second = await tester.startGesture(onCard(tester), pointer: 99);
        await tester.pump(const Duration(milliseconds: 50));
        await second.cancel();
        await g.moveBy(const Offset(0, 10));
        await tester.pump();
        await host.run(tester, g.up);
        await settle(tester, host);
        expect(tester.getTopLeft(find.byType(MiniPlayerBody)), rest);
        expect(host.h.c.queueState.items, hasLength(6));
        expect(events, isEmpty);
      });

      testWidgets('sideways: the carousel settles and the next swipe works', (
        tester,
      ) async {
        final events = <String>[];
        final host = await pumpWithPlayer(tester, _player(events));
        final rest = tester.getTopLeft(find.byType(MiniPlayerBody));
        final g = await tester.startGesture(tester.getCenter(find.text('T0')));
        await g.moveBy(const Offset(-40, 0));
        await tester.pump();
        final second = await tester.startGesture(onCard(tester), pointer: 99);
        await tester.pump(const Duration(milliseconds: 50));
        await second.cancel();
        await g.moveBy(const Offset(-20, 0));
        await tester.pump();
        await host.run(tester, g.up);
        await settle(tester, host);
        expect(tester.getTopLeft(find.byType(MiniPlayerBody)), rest);
        expect(host.h.c.queueState.current, 0);

        final next = await tester.startGesture(
          tester.getCenter(find.text('T0')),
        );
        for (var i = 1; i <= 6; i++) {
          await next.moveBy(const Offset(-40, 0));
        }
        await host.run(tester, next.up);
        await settle(tester, host);
        expect(host.h.c.queueState.current, 1);
      });

      testWidgets('a second finger held 500 ms does not open the queue', (
        tester,
      ) async {
        final events = <String>[];
        final host = await pumpWithPlayer(tester, _player(events));
        final g = await tester.startGesture(tester.getCenter(find.text('T0')));
        await g.moveBy(const Offset(0, 20));
        await tester.pump();
        final second = await tester.startGesture(onCard(tester), pointer: 99);
        await tester.pump(const Duration(milliseconds: 600));
        expect(events, isEmpty);
        await second.cancel();
        await host.run(tester, g.up);
        await settle(tester, host);
        expect(events, isEmpty);
      });
    });

    testWidgets('the stop is announced once to screen readers', (tester) async {
      final messages = <Object?>[];
      tester.binding.defaultBinaryMessenger
          .setMockDecodedMessageHandler<dynamic>(SystemChannels.accessibility, (
            message,
          ) async {
            messages.add(message);
            return null;
          });
      addTearDown(
        () => tester.binding.defaultBinaryMessenger
            .setMockDecodedMessageHandler<dynamic>(
              SystemChannels.accessibility,
              null,
            ),
      );
      final host = await pumpWithPlayer(tester, _player([]));
      await swipe(tester, host, 60);
      final announcements = [
        for (final m in messages)
          if (m is Map && m['type'] == 'announce') m['data'] as Map,
      ];
      expect(announcements, hasLength(1));
      expect(announcements.single['message'], 'Playback stopped');
    });

    testWidgets('up past commitDistance opens and leaves the card at rest', (
      tester,
    ) async {
      final events = <String>[];
      final host = await pumpWithPlayer(tester, _player(events));
      final rest = tester.getTopLeft(find.byType(MiniPlayerBody)).dy;
      final g = await tester.startGesture(tester.getCenter(find.text('T0')));
      await g.moveBy(const Offset(0, -40));
      await tester.pump();
      await g.moveBy(Offset(0, -(KPanelFeel.commitDistance - 30)));
      await tester.pump();
      await host.run(tester, g.up);
      await settle(tester, host);
      expect(events, ['open']);
      expect(tester.getTopLeft(find.byType(MiniPlayerBody)).dy, rest);
    });

    testWidgets('up short of 30 dp does not open and the card returns', (
      tester,
    ) async {
      final events = <String>[];
      final host = await pumpWithPlayer(tester, _player(events));
      final rest = tester.getTopLeft(find.byType(MiniPlayerBody)).dy;
      await swipe(tester, host, -20);
      expect(events, isEmpty);
      expect(tester.getTopLeft(find.byType(MiniPlayerBody)).dy, rest);
    });

    group('semantics actions', () {
      Future<void> perform(
        WidgetTester tester,
        UiHost host,
        String label,
      ) async {
        final data = tester
            .getSemantics(
              find.byWidgetPredicate(
                (w) => w is Semantics && w.properties.label == 'Player',
              ),
            )
            .getSemanticsData();
        final id = data.customSemanticsActionIds!.firstWhere(
          (id) => CustomSemanticsAction.getAction(id)!.label == label,
        );
        await host.run(tester, () async {
          tester.semantics.performAction(
            find.semantics.byPredicate((node) {
              final data = node.getSemanticsData();
              return data.label.contains('Player') &&
                  data.customSemanticsActionIds != null;
            }),
            SemanticsAction.customAction,
            args: id,
          );
        });
        await settle(tester, host);
      }

      testWidgets('Next, Previous and Stop playback', (tester) async {
        final handle = tester.ensureSemantics();
        final host = await pumpWithPlayer(tester, _player([]));
        await perform(tester, host, 'Next');
        expect(host.h.c.queueState.current, 1);
        await perform(tester, host, 'Previous');
        expect(host.h.c.queueState.current, 0);
        await perform(tester, host, 'Stop playback');
        await expectStopped(host, tester);
        handle.dispose();
      });
    });
  });
  testWidgets('a failure takes the artist place of the current song only', (
    tester,
  ) async {
    await pumpWithPlayer(
      tester,
      _player([]),
      textScale: 2,
      overrides: [
        currentFailureProvider.overrideWithValue(
          const PlayFailure(PlayFailureKind.busy, sourceName: 'Audius'),
        ),
      ],
    );
    await settleIo(tester);
    final line = tester.widget<Text>(find.text('Audius hasn’t answered'));
    final scheme = Theme.of(tester.element(find.byType(MiniPlayer)))
        .colorScheme;
    expect(line.style!.color, scheme.onSurfaceVariant);
    expect(tester.takeException(), isNull);
  });
}
