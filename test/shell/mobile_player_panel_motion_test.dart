import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/ui/now_playing_lyric_line.dart';
import 'package:hilody/src/playback/ui/mini_player.dart';
import 'package:hilody/src/playback/ui/play_pause_button.dart';
import 'package:hilody/src/screens/now_playing/ui/favorite_button.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/now_playing_button_row.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/queue_strip.dart';
import 'package:hilody/src/screens/now_playing/ui/now_playing_seek_slot.dart';
import 'package:hilody/src/shell/ui/mobile_player_panel_layers.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/icon_button_finders.dart';
import 'support/player_panel_harness.dart';

double _opacityOf(WidgetTester tester, Finder descendant) {
  final fadeFinder = find.ancestor(
    of: descendant,
    matching: find.byType(KPanelFade),
  );
  if (fadeFinder.evaluate().isNotEmpty) {
    final ro = tester.renderObject(fadeFinder.first);
    final painted = KPanelFade.opacityOfRenderObject(ro);
    if (painted != null) return painted;
  }
  final opFinder = find.ancestor(
    of: descendant,
    matching: find.byType(Opacity),
  );
  return tester.widget<Opacity>(opFinder.first).opacity;
}

double _scaleOf(WidgetTester tester, Key key) {
  final transform = tester.widget<Transform>(
    find.byKey(key, skipOffstage: false),
  );
  return transform.transform.storage[0];
}

void main() {
  testWidgets('the lyric line clears the title early in the queue flight', (
    tester,
  ) async {
    await pumpPlayerPanel(tester);
    await openNowPlaying(tester);
    final line = find.byType(NowPlayingLyricLine);
    expect(_opacityOf(tester, line), 1);
    await tester.ensureVisible(byQueueTile());
    await tester.pump();
    await tester.tap(byQueueTile());
    final panel = panelState(tester);
    for (var i = 0; i < 30 && panel.value < 1.10; i++) {
      await tester.pump(const Duration(milliseconds: 4));
    }
    expect(panel.value, inInclusiveRange(1.10, 1.15));
    expect(_opacityOf(tester, line), 0);
    expect(
      _opacityOf(tester, find.byType(NowPlayingButtonRow)),
      greaterThan(0),
    );
    await settlePanel(tester);
  });

  testWidgets('the page cover shadow hides with its flight source', (
    tester,
  ) async {
    await pumpPlayerPanel(tester);
    await tester.tap(find.byType(MiniPlayer));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 64));
    final shadow = find.descendant(
      of: find.byType(NowPlayingCoverBox),
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is DecoratedBox &&
            widget.decoration is BoxDecoration &&
            (widget.decoration as BoxDecoration).boxShadow?.isNotEmpty == true,
      ),
    );
    expect(panelState(tester).value, inExclusiveRange(0, 1));
    expect(shadow, findsOneWidget);
    final hidden = find.ancestor(
      of: shadow,
      matching: find.byWidgetPredicate((w) => w is Opacity && w.opacity == 0),
    );
    expect(hidden, findsOneWidget);
    await settlePanel(tester);
    expect(shadow, findsOneWidget);
    expect(hidden, findsNothing);
  });

  testWidgets(
    'staggered fades: seek bar 0 at v=0.7 & 1 at v=1; heart 0 at v=0.85; mini progress line ≈ 1-v',
    (tester) async {
      await pumpPlayerPanel(tester, size: const Size(393, 873));
      final cardRect = tester.getRect(find.byType(MiniPlayer));
      final travel = cardRect.top;

      // Drag from mini player up to v ≈ 0.70.
      final g = await tester.startGesture(cardRect.center);
      final target70 = travel * 0.70;
      for (var i = 1; i <= 10; i++) {
        await g.moveBy(
          Offset(0, -target70 / 10),
          timeStamp: Duration(milliseconds: i * 40),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }

      final v70 = panelState(tester).value;
      expect(v70, lessThan(KPanelFeel.seekFadeInStart));
      expect(v70, greaterThan(0.5));

      // Seek bar is still invisible at v < 0.75; tiles and heart are 0.
      expect(_opacityOf(tester, find.byType(NowPlayingSeekSlot)), 0);
      expect(_opacityOf(tester, find.byType(NowPlayingButtonRow)), 0);
      expect(_opacityOf(tester, find.byType(FavoriteButton)), 0);

      // Mini progress line fades linearly: opacity ≈ 1 - v.
      final miniLineOpacity = tester
          .widget<Opacity>(find.byKey(panelMiniProgressLineKey))
          .opacity;
      expect(miniLineOpacity, closeTo(1 - v70, 0.02));

      // Continue dragging up to v ≈ 0.85.
      final delta15 = travel * 0.15;
      for (var i = 1; i <= 4; i++) {
        await g.moveBy(
          Offset(0, -delta15 / 4),
          timeStamp: Duration(milliseconds: 400 + i * 40),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      final v85 = panelState(tester).value;
      expect(v85, greaterThan(KPanelFeel.seekFadeInStart));
      expect(v85, lessThan(KPanelFeel.detailFadeInStart));

      // Seek bar has started fading in; heart is still 0 at v ≈ 0.85.
      expect(
        _opacityOf(tester, find.byType(NowPlayingSeekSlot)),
        greaterThan(0),
      );
      expect(_opacityOf(tester, find.byType(FavoriteButton)), 0);

      // Release past commitDistance and settle at v = 1.
      await g.up(timeStamp: const Duration(milliseconds: 600));
      await settlePanel(tester);
      expect(panelState(tester).value, 1);
      expect(_opacityOf(tester, find.byType(NowPlayingSeekSlot)), 1);
      expect(_opacityOf(tester, find.byType(NowPlayingButtonRow)), 1);
      expect(_opacityOf(tester, find.byType(FavoriteButton)), 1);
    },
  );

  testWidgets('page snapshot lasts only through drag and settle', (
    tester,
  ) async {
    await pumpPlayerPanel(tester);
    final panel = panelState(tester);
    final scale = find.byKey(panelPageBehindScaleKey, skipOffstage: false);
    final row = find.text('Library row 0').hitTestable();

    bool snapshotting() {
      final child = tester.widget<Transform>(scale).child;
      expect(child, isA<SnapshotWidget>());
      return (child! as SnapshotWidget).controller.allowSnapshotting;
    }

    expect(snapshotting(), isFalse);
    expect(row, findsOneWidget);
    final finger = await tester.startGesture(
      tester.getCenter(find.byType(MiniPlayer)),
    );
    await finger.moveBy(const Offset(0, -40));
    await finger.moveBy(const Offset(0, -260));
    await tester.pump();
    expect(panel.value, inExclusiveRange(0, 1));
    expect(snapshotting(), isTrue);
    await finger.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 32));
    expect(panel.value, inExclusiveRange(0, 1));
    expect(snapshotting(), isTrue);
    await settlePanel(tester);
    expect(panel.value, 1);
    expect(snapshotting(), isFalse);

    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 32));
    expect(snapshotting(), isTrue);
    await settlePanel(tester);
    expect(panel.value, 0);
    expect(snapshotting(), isFalse);
    expect(row, findsOneWidget);

    await tester.longPress(find.byType(MiniPlayer));
    await settlePanel(tester);
    expect(panel.value, 2);
    expect(snapshotting(), isFalse);
  });

  testWidgets('page-behind scales 1.0 at v=0 to 0.95 at v=1', (tester) async {
    await pumpPlayerPanel(tester);
    expect(_scaleOf(tester, panelPageBehindScaleKey), 1.0);

    await openNowPlaying(tester);
    expect(
      _scaleOf(tester, panelPageBehindScaleKey),
      closeTo(KPanelFeel.pageBehindMinScale, 1e-4),
    );
  });

  testWidgets('page-behind stays at scale 1.0 with reduced motion', (
    tester,
  ) async {
    await pumpPlayerPanel(tester, reduceMotion: true);
    expect(_scaleOf(tester, panelPageBehindScaleKey), 1.0);
    await openNowPlaying(tester);
    expect(_scaleOf(tester, panelPageBehindScaleKey), 1.0);
  });

  testWidgets('a single filled Play disc scales from the card to the page', (
    tester,
  ) async {
    await pumpPlayerPanel(tester);
    final finger = await tester.startGesture(
      tester.getCenter(find.byType(MiniPlayer)),
    );
    await finger.moveBy(const Offset(0, -40));
    await tester.pump();
    await finger.moveBy(const Offset(0, -300));
    await tester.pump();
    final value = panelState(tester).value;
    expect(value, inExclusiveRange(0, 1));
    final flying = find.descendant(
      of: find.byType(StripPlay),
      matching: find.byType(KPlayButton),
    );
    expect(flying, findsOneWidget);
    final button = tester.widget<KPlayButton>(flying);
    expect(button.filled, isTrue);
    expect(button.size, closeTo(44 + (72 - 44) * value, 0.01));
    await finger.up();
    await settlePanel(tester);
  });

  testWidgets('card corner radius is unchanged at v = 0.85', (tester) async {
    const window = Size(393, 873);
    const card = Rect.fromLTWH(12, 720, 369, 72);
    final geom = KPanelGeometry(
      window: window,
      collapsed: card,
      radiusOpen: 0,
      radiusCollapsed: KRadius.floating.topLeft.x,
    );
    expect(geom.radiusAt(0.85), KRadius.floating.topLeft.x);
    expect(geom.rectAt(0.85).left, card.left);
    expect(geom.rectAt(0.85).right, card.right);
    expect(geom.radiusAt(1.0), 0);
  });

  testWidgets(
    'Play horizontal offset at t = 0.5 is <= 25% of its total travel',
    (tester) async {
      await pumpPlayerPanel(tester, size: const Size(393, 873));
      final cardRect = tester.getRect(find.byType(MiniPlayer));
      final travel = cardRect.top;

      // Measure Play's start center on the mini player.
      await openNowPlaying(tester);
      final playTo = tester.getCenter(find.byType(PlayPauseButton));
      panelState(tester).goTo(0, animate: false);
      await tester.pump();
      final playFrom = tester.getCenter(find.byType(PlayPauseButton));

      // Drag up to t ≈ 0.50.
      final g = await tester.startGesture(cardRect.center);
      final half = travel * 0.50;
      for (var i = 1; i <= 10; i++) {
        await g.moveBy(
          Offset(0, -half / 10),
          timeStamp: Duration(milliseconds: i * 40),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }

      final t = panelState(tester).value;
      expect(t, closeTo(0.5, 0.05));
      final playMid = tester.getCenter(find.byType(StripPlay));
      final totalDx = (playTo.dx - playFrom.dx).abs();
      final movedDx = (playMid.dx - playFrom.dx).abs();
      expect(totalDx, greaterThan(20));
      expect(movedDx / totalDx, lessThanOrEqualTo(0.25 + 0.05));

      await g.up(timeStamp: const Duration(milliseconds: 450));
      await settlePanel(tester);
    },
  );
}
