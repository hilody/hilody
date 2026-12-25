import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/lyrics_display_prefs.dart';
import 'package:hilody/src/lyrics/state/lyrics_settings.dart';
import 'package:hilody/src/playback/domain/now_playing_cover.dart';
import 'package:hilody/src/playback/ui/play_pause_button.dart';
import 'package:hilody/src/playback/ui/track_cover.dart';
import 'package:hilody/src/screens/now_playing/ui/favorite_button.dart';
import 'package:hilody/src/screens/now_playing/ui/now_playing_seek_slot.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/now_playing_title_row.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/cover_swiper.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/now_playing_cover.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/now_playing_cover_sides.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/now_playing_deck.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/now_playing_side_column.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/queue_strip.dart';
import 'package:hilody/src/screens/settings/state/display_settings.dart';
import 'package:hilody/src/playback/ui/sound/now_playing_sound_bar.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../playback/support/ui_host.dart';
import '../../../shell/support/player_panel_harness.dart';
import '../../../support/async_settle.dart';
import 'support/now_playing_cover_pixels.dart';

const _bar = 24.0;
const _wide = Size(873, 393);
const _small = Size(640, 360);

Future<UiHost> _open(
  WidgetTester tester, {
  Size size = _wide,
  double textScale = 1,
  NowPlayingCoverKind kind = NowPlayingCoverKind.square,
}) async {
  const padding = FakeViewPadding(top: _bar, bottom: _bar);
  tester.view.padding = padding;
  tester.view.viewPadding = padding;
  addTearDown(tester.view.reset);
  final host = await pumpPlayerPanel(tester, size: size, textScale: textScale);
  await host.run(
    tester,
    () => host.container.read(nowPlayingCoverProvider.notifier).set(kind),
  );
  await openNowPlaying(tester);
  await tester.pump(const Duration(seconds: 1));
  return host;
}

Rect _column(WidgetTester tester) =>
    tester.getRect(find.byType(NowPlayingSideColumn));

Rect _picture(WidgetTester tester) => tester.getRect(
  find
      .descendant(
        of: find.byType(CoverSwiper),
        matching: find.byType(TrackCover),
      )
      .first,
);

ScrollPosition _page(WidgetTester tester) => tester
    .state<ScrollableState>(
      find
          .descendant(
            of: find.byType(NowPlayingScrollPage),
            matching: find.byType(Scrollable),
          )
          .first,
    )
    .position;

/// Where the cover being swiped is cut, in global coordinates.
double _clipRight(WidgetTester tester) {
  final clip = find.ancestor(
    of: find.byType(NowPlayingCover),
    matching: find.byType(ClipRect),
  );
  final widget = tester.widget<ClipRect>(clip.first);
  final box = tester.getRect(clip.first);
  return box.left + widget.clipper!.getClip(box.size).right;
}

void main() {
  for (final kind in NowPlayingCoverKind.values) {
    for (final size in [_wide, _small]) {
      for (final scale in [1.0, 2.0]) {
        testWidgets('$kind $size ×$scale: one screen, nothing to scroll', (
          tester,
        ) async {
          await _open(tester, size: size, textScale: scale, kind: kind);
          expect(tester.takeException(), isNull);
          expect(find.byType(NowPlayingSideColumn), findsOneWidget);
          expect(find.byType(NowPlayingDeck), findsNothing);
          expect(find.byType(NowPlayingSoundBar), findsNothing);
          expect(_page(tester).maxScrollExtent, 0);
          final play = tester.getRect(find.byType(PlayPauseButton));
          expect(play.bottom, lessThanOrEqualTo(size.height - _bar));
          expect(play.right, lessThanOrEqualTo(size.width - 16));
        });
      }
    }
  }

  testWidgets('the times stand under the seek band, not on it', (tester) async {
    await _open(tester);
    expect(
      tester.getRect(find.byType(KTimeRow)).top,
      greaterThanOrEqualTo(
        tester.getRect(find.byType(NowPlayingSeekSlot)).bottom,
      ),
    );
  });

  testWidgets('the full bleed is the left half, from the corner', (
    tester,
  ) async {
    await _open(tester, kind: NowPlayingCoverKind.bleed);
    final picture = _picture(tester);
    expect((picture.left, picture.top, picture.width), (0, 0, 436));
    expect(statusBarIcons(tester), isNull);
  });

  testWidgets('a computer with a low window keeps the scrolled page', (
    tester,
  ) async {
    await _open(tester);
    expect(find.byType(NowPlayingSideColumn), findsNothing);
    expect(_page(tester).maxScrollExtent, greaterThan(0));
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('the title keeps its ♥, without a ⋮ of its own', (tester) async {
    await _open(tester);
    expect(
      find.descendant(
        of: find.byType(NowPlayingTitleRow),
        matching: find.byType(FavoriteButton),
      ),
      findsOneWidget,
    );
    expect(find.byIcon(KIcons.moreVert), findsOneWidget);
  });

  testWidgets('the header opens the lyrics screen', (tester) async {
    await _open(tester);
    await tester.tap(find.byIcon(KIcons.lyrics));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(NowPlayingSideColumn).hitTestable(), findsNothing);
  });

  testWidgets('a pull down on the column collapses the page', (tester) async {
    await _open(tester);
    await tester.dragFrom(
      _column(tester).topCenter + const Offset(0, 24),
      const Offset(0, 300),
    );
    await settlePanel(tester);
    expect(find.byType(NowPlayingSideColumn).hitTestable(), findsNothing);
  });

  for (final kind in [
    NowPlayingCoverKind.square,
    NowPlayingCoverKind.disc,
    NowPlayingCoverKind.bleed,
  ]) {
    testWidgets('$kind: a swiped cover stops short of the column', (
      tester,
    ) async {
      await _open(tester, kind: kind);
      final limit = kind == NowPlayingCoverKind.bleed
          ? _picture(tester).right
          : _column(tester).left;
      expect(_clipRight(tester), greaterThan(limit), reason: 'at rest');
      final g = await tester.startGesture(_picture(tester).center);
      await g.moveBy(const Offset(-30, 0));
      await g.moveBy(const Offset(-30, 0));
      await tester.pump();
      expect(_clipRight(tester), closeTo(limit, 0.01));
      await g.up();
      await tester.pump(const Duration(seconds: 2));
    });
  }

  for (final kind in [NowPlayingCoverKind.square, NowPlayingCoverKind.bleed]) {
    testWidgets('$kind: lyrics on the cover turn it, but not the full bleed', (
      tester,
    ) async {
      final host = await _open(tester, kind: kind);
      await host.run(
        tester,
        () => host.container
            .read(lyricsNowPlayingPlaceProvider.notifier)
            .set(LyricsNowPlayingPlace.cover),
      );
      await tester.pump(const Duration(seconds: 1));
      expect(
        find.byType(NowPlayingCoverSides),
        kind == NowPlayingCoverKind.bleed ? findsNothing : findsOneWidget,
      );
    });
  }

  testWidgets('the side margins hold the cover and the column', (tester) async {
    tester.view.padding = const FakeViewPadding(left: 32, right: 48);
    tester.view.viewPadding = const FakeViewPadding(left: 32, right: 48);
    addTearDown(tester.view.reset);
    await pumpPlayerPanel(tester, size: _wide);
    await openNowPlaying(tester);
    await tester.pump(const Duration(seconds: 1));
    // Counted once: the margin of the phone and the page's own.
    expect(_picture(tester).left, closeTo(32 + KSpace.x4, 1));
    expect(_column(tester).right, closeTo(_wide.width - 48 - KSpace.x4, 1));
  });

  testWidgets('a swipe up opens the queue, and it stays open through a turn', (
    tester,
  ) async {
    await _open(tester);
    await tester.drag(find.byType(CoverSwiper), const Offset(0, -150));
    await settlePanel(tester);
    await settleIo(tester);
    expect(panelState(tester).stage, 2);
    for (final size in [const Size(393, 873), _wide]) {
      tester.view.physicalSize = size;
      await tester.pump();
      await settlePanel(tester);
      await settleIo(tester);
      expect(tester.takeException(), isNull);
      expect(panelState(tester).stage, 2);
    }
  });

  testWidgets('turning the phone mid-swipe puts the cover back', (
    tester,
  ) async {
    await _open(tester);
    CoverSwipe swipe() =>
        tester.widget<NowPlayingCover>(find.byType(NowPlayingCover)).swipe;
    final g = await tester.startGesture(_picture(tester).center);
    await g.moveBy(const Offset(-40, 0));
    await g.moveBy(const Offset(-40, 0));
    await tester.pump();
    expect(swipe().distance, isNot(0));
    tester.view.physicalSize = const Size(393, 873);
    await tester.pump();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(NowPlayingSideColumn), findsNothing);
    expect(swipe().distance, 0);
  });

  testWidgets('the flying bleed fades sideways under the status shade', (
    tester,
  ) async {
    await _open(tester, kind: NowPlayingCoverKind.bleed);
    final g = await tester.startGesture(_picture(tester).center);
    await g.moveBy(const Offset(0, 40));
    await g.moveBy(const Offset(0, 80));
    await tester.pump();
    final flying = tester.widget<StripCover>(find.byType(StripCover));
    final look = flying.to?.coverFade == NowPlayingBleed.sideFade
        ? flying.to!
        : flying.from!;
    expect(look.coverFadeAxis, Axis.horizontal);
    expect(look.coverFade, NowPlayingBleed.sideFade);
    expect(look.coverShade, isNotNull);
    expect(look.coverDecodeSize, 436);
    await g.up();
    await settlePanel(tester);
    await settleIo(tester);
  });

  testWidgets('the page survives turns while open', (tester) async {
    await _open(tester, size: const Size(393, 873));
    _page(tester).jumpTo(_page(tester).maxScrollExtent);
    for (final size in [_wide, const Size(393, 873), _small]) {
      tester.view.physicalSize = size;
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
      expect(find.byType(MobileNowPlaying), findsOneWidget);
    }
    expect(find.byType(NowPlayingSideColumn), findsOneWidget);
  });
}
