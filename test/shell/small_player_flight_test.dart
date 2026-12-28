import 'dart:math' as math;

import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/domain/small_player.dart';
import 'package:hilody/src/playback/state/now_playing_panel.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/ui/current_track_cover.dart';
import 'package:hilody/src/playback/state/small_player_providers.dart';
import 'package:hilody/src/playback/ui/mini_player.dart';
import 'package:hilody/src/router/state/router_provider.dart';
import 'package:hilody/src/shell/state/mobile_sidebar_state.dart';
import 'package:hilody/src/shell/ui/small_player_swap.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../library/ui/support/ui_harness.dart' show unmountApp;
import '../support/cover_turn.dart';
import '../support/memory_settings_store.dart';
import 'support/bubble_support.dart';

const _coverSize = Size(56, 56);

void main() {
  // Now Playing has flights of its own.
  final flight = find.descendant(
    of: find.byType(SmallPlayerSwapFlight),
    matching: find.byType(KSharedFlight),
  );
  final ground = find.descendant(
    of: flight,
    matching: find.byType(KFloatingBlock),
  );
  final flying = find.descendant(
    of: flight,
    matching: find.byType(CurrentTrackCover),
  );
  final block = find.descendant(
    of: find.byType(MiniPlayer),
    matching: find.byType(KFloatingBlock),
  );
  Rect cardRect(WidgetTester tester) => tester.getRect(block);

  /// Whether what [finder] is inside is painted.
  bool seen(WidgetTester tester, Finder finder) {
    expect(finder, findsOneWidget);
    return tester
        .widgetList<Opacity>(
          find.ancestor(of: finder, matching: find.byType(Opacity)),
        )
        .every((o) => o.opacity > 0);
  }

  Future<ProviderContainer> app(
    WidgetTester tester, {
    BubbleButtons buttons = BubbleButtons.both,
    List<Override> overrides = const [],
    bool Function()? hasTrack,
  }) async {
    final store = MemorySettingsStore();
    await store.write('appearance.bubble_buttons', buttons.name);
    return pumpBubbleApp(
      tester,
      place: 0.8,
      settings: store,
      overrides: overrides,
      hasTrack: hasTrack,
    );
  }

  /// Holds the pill's cover and stops right after the style changed.
  Future<void> toCard(WidgetTester tester) async {
    await tester.longPressAt(pillBox(tester).centerLeft + const Offset(28, 0));
    await tester.pump();
  }

  /// Holds the card's cover and stops right after the style changed.
  Future<void> toPill(WidgetTester tester) async {
    await tester.longPressAt(cardRect(tester).centerLeft + const Offset(36, 0));
    await tester.pump();
  }

  /// The last frame before the flight ends, and then the end.
  Future<({Rect ground, Rect cover})> land(WidgetTester tester) async {
    // Frame by frame: the flight reads where the last frame put things.
    for (var ms = 0; ms < 368; ms += 16) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pump(const Duration(milliseconds: 11));
    final last = (
      ground: tester.getRect(ground),
      cover: tester.getRect(flying),
    );
    await tester.pump(const Duration(milliseconds: 2));
    await tester.pump();
    expect(flight, findsNothing);
    return last;
  }

  void near(Rect a, Rect b) {
    for (final (x, y) in [
      (a.left, b.left),
      (a.top, b.top),
      (a.width, b.width),
      (a.height, b.height),
    ]) {
      expect(x, moreOrLessEquals(y, epsilon: 1.5), reason: '$a vs $b');
    }
  }

  testWidgets('goes from the pill to the real card and back to the real '
      'pill, neither of them showing on the way', (tester) async {
    await app(tester);
    final from = pillBox(tester);
    await toCard(tester);
    // Previous and Next too: 252 wide.
    expect(tester.getRect(ground), from.topLeft & const Size(252, 56));
    expect(seen(tester, block), isFalse);
    var last = await land(tester);
    near(last.ground, cardRect(tester));
    // The harness has no song to draw: the cover's place on a card is the
    // mini player test's.
    near(last.cover, cardRect(tester).topLeft.translate(8, 8) & _coverSize);
    expect(seen(tester, block), isTrue);

    await tester.pumpAndSettle();
    final card = cardRect(tester);
    await toPill(tester);
    expect(tester.getRect(ground), card);
    expect(seen(tester, find.byType(KFloatingPill)), isFalse);
    last = await land(tester);
    expect(seen(tester, find.byType(KFloatingPill)), isTrue);
    // Where the pill stands as the flight ends, still on its way down to
    // the dock that lost its card.
    near(last.ground, pillBox(tester).topLeft & const Size(156, 56));
    await tester.pumpAndSettle();
    // Down where the dock is, without the card.
    expect(pillBox(tester).bottom, greaterThan(from.bottom - 1));
    await unmountApp(tester);
  });

  testWidgets('a turned cover leaves the pill at its angle and reaches the '
      'card upright', (tester) async {
    await app(tester);
    setCoverTurn(tester, bubblePlayer, 4);
    await toCard(tester);
    // The short way from 4 rad.
    expect(drawnTurn(tester, flying), moreOrLessEquals(4 - 2 * math.pi));
    for (var ms = 0; ms < 368; ms += 16) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(drawnTurn(tester, flying), moreOrLessEquals(0, epsilon: 0.1));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(MiniPlayer),
        matching: find.byType(KRecordTurner),
      ),
      findsNothing,
    );
    await unmountApp(tester);
  });

  testWidgets('with animations off the style changes at once', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await app(tester);
    await toCard(tester);
    expect(flight, findsNothing);
    expect(seen(tester, block), isTrue);
    await unmountApp(tester);
  });

  testWidgets('a style set elsewhere changes at once', (tester) async {
    final c = await app(tester);
    c.read(smallPlayerProvider.notifier).set(SmallPlayer.card);
    await tester.pump();
    expect(flight, findsNothing);
    expect(seen(tester, block), isTrue);
    await unmountApp(tester);
  });

  var playing = true;
  for (final (name, happens)
      in <(String, Future<void> Function(WidgetTester, ProviderContainer))>[
        (
          'the song ends',
          (tester, c) async {
            playing = false;
            c.invalidate(hasCurrentTrackProvider);
          },
        ),
        (
          'another page opens',
          (tester, c) async => c.read(routerProvider).go('/library'),
        ),
        (
          'a dialog opens',
          (tester, c) async => showDialog<void>(
            context: c
                .read(routerProvider)
                .routerDelegate
                .navigatorKey
                .currentContext!,
            builder: (_) => const Text('d'),
          ).ignore(),
        ),
        (
          'the phone turns',
          (tester, c) async => tester.view.physicalSize = const Size(800, 400),
        ),
        (
          'Now Playing opens',
          (tester, c) async => c.read(nowPlayingPanelProvider.notifier).open(),
        ),
        (
          'the sidebar opens',
          (tester, c) async =>
              c.read(mobileSidebarOpenProvider.notifier).open(),
        ),
        (
          'the style changes again',
          (tester, c) async =>
              c.read(smallPlayerProvider.notifier).set(SmallPlayer.bubble),
        ),
      ]) {
    testWidgets('is dropped when $name', (tester) async {
      playing = true;
      final c = await app(tester, hasTrack: () => playing);
      await toCard(tester);
      await tester.pump(const Duration(milliseconds: 100));
      expect(flight, findsOneWidget);
      await happens(tester, c);
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(flight, findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpAndSettle();
      await unmountApp(tester);
    });
  }

  testWidgets('lets touches through to what it flies over', (tester) async {
    final c = await app(tester);
    await toCard(tester);
    for (var ms = 0; ms < 200; ms += 20) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    final under = tester.getRect(ground).intersect(cardRect(tester));
    expect(under.shortestSide, greaterThan(20));
    await tester.tapAt(under.center);
    await tester.pump();
    expect(c.read(nowPlayingPanelProvider).open, isTrue);
    await tester.pumpAndSettle();
    await unmountApp(tester);
  });

  testWidgets('a screen reader turns the pill into the card', (tester) async {
    final handle = tester.ensureSemantics();
    final c = await app(tester);
    tester.semantics.customAction(
      find.semantics.byLabel('Open Now Playing'),
      const CustomSemanticsAction(label: 'Change style'),
    );
    await tester.pumpAndSettle();
    expect(c.read(smallPlayerProvider), SmallPlayer.card);
    expect(find.byType(MiniPlayer), findsOneWidget);
    handle.dispose();
    await unmountApp(tester);
  });
}
