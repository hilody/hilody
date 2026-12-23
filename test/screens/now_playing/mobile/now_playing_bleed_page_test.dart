import 'dart:async';

import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/lyrics_display_prefs.dart';
import 'package:hilody/src/lyrics/state/lyrics_cover_side_provider.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/state/lyrics_settings.dart';
import 'package:hilody/src/lyrics/state/playing_lyrics_providers.dart';
import 'package:hilody/src/playback/domain/now_playing_cover.dart';
import 'package:hilody/src/playback/state/cover_top_color_provider.dart';
import 'package:hilody/src/playback/state/now_playing_panel.dart';
import 'package:hilody/src/playback/ui/track_cover.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/cover_swiper.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/now_playing_cover.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/now_playing_cover_sides.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/now_playing_title_row.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/queue_strip.dart';
import 'package:hilody/src/screens/settings/state/display_settings.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../lyrics/ui/lyrics_ui_host.dart' show syncedLyrics;
import '../../../playback/support/ui_host.dart';
import '../../../shell/support/player_panel_harness.dart';
import '../../../support/async_settle.dart';

const _bar = 24.0;

/// What the top of the playing song's cover is taken to be.
class _Top extends Notifier<Color> {
  @override
  Color build() => Colors.black;

  void set(Color color) => state = color;
}

final _top = NotifierProvider<_Top, Color>(_Top.new);

Future<UiHost> _open(
  WidgetTester tester, {
  Size size = const Size(393, 873),
  double textScale = 1,
  bool reduceMotion = false,
  NowPlayingCoverKind kind = NowPlayingCoverKind.bleed,
  LyricsNowPlayingPlace place = LyricsNowPlayingPlace.card,
}) async {
  tester.view.padding = const FakeViewPadding(top: _bar);
  tester.view.viewPadding = const FakeViewPadding(top: _bar);
  addTearDown(tester.view.reset);
  final host = await pumpPlayerPanel(
    tester,
    size: size,
    textScale: textScale,
    reduceMotion: reduceMotion,
    shellBody: const Center(child: Text('home page')),
    overrides: [
      coverTopColorProvider.overrideWith((ref, id) async => ref.watch(_top)),
      playingLyricsLineProvider.overrideWithValue(3),
      playingLyricsProvider.overrideWithValue(
        PlayingLyrics(lyrics: LyricsShown(syncedLyrics(40))),
      ),
    ],
  );
  await host.run(tester, () async {
    await host.container.read(nowPlayingCoverProvider.notifier).set(kind);
    await host.container
        .read(lyricsNowPlayingPlaceProvider.notifier)
        .set(place);
  });
  await openNowPlaying(tester);
  await settleIo(tester);
  await tester.pump(const Duration(seconds: 1));
  await tester.pump();
  return host;
}

/// The picture of the playing song (the neighbours stand off the page).
Rect _picture(WidgetTester tester) => tester.getRect(
  find
      .descendant(
        of: find.byType(CoverSwiper),
        matching: find.byType(TrackCover),
      )
      .first,
);

/// The icons the panel asks of the status bar; null when it asks nothing.
Brightness? _icons(WidgetTester tester) {
  final region = find.byWidgetPredicate(
    (w) =>
        w is AnnotatedRegion<SystemUiOverlayStyle> &&
        w.value.statusBarIconBrightness != null &&
        w.value.systemNavigationBarIconBrightness == null &&
        w.child is SizedBox,
  );
  if (region.evaluate().isEmpty) return null;
  return tester
      .widget<AnnotatedRegion<SystemUiOverlayStyle>>(region)
      .value
      .statusBarIconBrightness;
}

void main() {
  test('the cover is square by default and for a kind not known', () {
    expect(nowPlayingCoverSetting.defaultValue, NowPlayingCoverKind.square);
    expect(() => nowPlayingCoverSetting.decode('disc'), throwsFormatException);
  });

  testWidgets('the picture runs from the top edge across the window', (
    tester,
  ) async {
    await _open(tester);
    final picture = _picture(tester);
    expect((picture.left, picture.top, picture.width), (0, 0, 393));
    final title = tester.getRect(find.byType(NowPlayingTitleRow));
    expect(title.top, greaterThanOrEqualTo(picture.bottom + 8));
    expect(
      tester.getRect(find.byType(KGroundFade)).bottom,
      closeTo(picture.bottom, 1),
    );
    expect(find.byType(NowPlayingTitleRow).hitTestable(), findsOneWidget);
    expect(find.byIcon(KIcons.moreVert).hitTestable(), findsOneWidget);
  });

  testWidgets('the square cover keeps its place under the status bar', (
    tester,
  ) async {
    await _open(tester, kind: NowPlayingCoverKind.square);
    expect(_picture(tester).top, greaterThan(_bar));
    expect(find.byType(KGroundFade), findsNothing);
    expect(_icons(tester), isNull);
  });

  for (final scale in [1.0, 1.3, 2.0]) {
    testWidgets('text ×$scale stays under the picture', (tester) async {
      await _open(tester, textScale: scale);
      expect(tester.takeException(), isNull);
      expect(
        tester.getRect(find.byType(NowPlayingTitleRow)).top,
        greaterThanOrEqualTo(_picture(tester).bottom + 8),
      );
    });
  }

  for (final size in [const Size(800, 360), const Size(640, 360)]) {
    testWidgets('a low window $size scrolls the picture', (tester) async {
      await _open(tester, size: size);
      expect(tester.takeException(), isNull);
      final picture = _picture(tester);
      expect((picture.width, picture.height), (420.0, 188.0));
      expect(picture.center.dx, size.width / 2);
      // The bar's icons are over the ground at the sides.
      expect(_icons(tester), isNull);
      expect(find.byType(KStatusScrim), findsNothing);
    });
  }

  testWidgets('the cover still collapses the page, by name and by a pull', (
    tester,
  ) async {
    final host = await _open(tester);
    expect(
      tester.getSemantics(find.byType(NowPlayingCover)),
      isSemantics(label: 'Minimise', isButton: true, hasTapAction: true),
    );
    await tester.dragFrom(const Offset(200, 120), const Offset(0, 600));
    await settlePanel(tester);
    expect(host.container.read(nowPlayingPanelProvider).open, isFalse);
    await tester.pumpAndSettle();
    expect(_icons(tester), isNull);
  });

  testWidgets('the bar\'s icons follow the top of the picture', (tester) async {
    final host = await _open(tester);
    expect(_icons(tester), Brightness.light);
    host.container.read(_top.notifier).set(Colors.white);
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(_icons(tester), Brightness.dark);
  });

  testWidgets('the bar is left alone under a dialog and under the queue', (
    tester,
  ) async {
    final host = await _open(tester);
    final context = tester.element(find.byType(NowPlayingCover));
    unawaited(
      showDialog<void>(context: context, builder: (_) => const Text('over')),
    );
    await tester.pumpAndSettle();
    expect(_icons(tester), isNull);
    Navigator.of(tester.element(find.text('over'))).pop();
    await tester.pumpAndSettle();
    expect(_icons(tester), Brightness.light);
    host.container.read(nowPlayingPanelProvider.notifier).openQueue();
    await tester.pump();
    await settlePanel(tester, maxFrames: 120);
    await settleIo(tester);
    expect(_icons(tester), isNull);
  });

  testWidgets('the bar switches when the panel is half open', (tester) async {
    await _open(tester);
    final g = await tester.startGesture(const Offset(200, 120));
    await g.moveBy(const Offset(0, 40));
    await g.moveBy(const Offset(0, 200));
    await tester.pump();
    final state = panelState(tester);
    expect(state.value, inExclusiveRange(0.5, 1));
    expect(_icons(tester), Brightness.light);
    await g.moveBy(const Offset(0, 420));
    await tester.pump();
    expect(state.value, lessThan(0.5));
    expect(_icons(tester), isNull);
    await g.moveBy(const Offset(0, -640));
    await g.up();
    await settlePanel(tester);
  });

  testWidgets('a song change with the panel half open keeps the bar right', (
    tester,
  ) async {
    final host = await _open(tester);
    final g = await tester.startGesture(const Offset(200, 120));
    await g.moveBy(const Offset(0, 40));
    await g.moveBy(const Offset(0, 200));
    await tester.pump();
    host.container.read(_top.notifier).set(Colors.white);
    await host.run(tester, host.h.c.next);
    await settleIo(tester);
    await tester.pump();
    expect(panelState(tester).value, inExclusiveRange(0.5, 1));
    expect(_icons(tester), Brightness.dark);
    await g.moveBy(const Offset(0, -240));
    await g.up();
    await settlePanel(tester);
  });

  testWidgets('reduced motion cross fades the whole pictures in place', (
    tester,
  ) async {
    await _open(tester, reduceMotion: true);
    final picture = _picture(tester);
    final g = await tester.startGesture(const Offset(200, 120));
    await g.moveBy(const Offset(-150, 0));
    await tester.pump();
    expect(_picture(tester), picture);
    await g.cancel();
    await tester.pumpAndSettle();
  });

  testWidgets('the fade stands still while the picture slides', (tester) async {
    await _open(tester, reduceMotion: false);
    final fade = tester.getRect(find.byType(KGroundFade));
    final g = await tester.startGesture(const Offset(200, 120));
    await g.moveBy(const Offset(-150, 0));
    await tester.pump();
    expect(tester.getRect(find.byType(KGroundFade)), fade);
    await g.cancel();
    await tester.pumpAndSettle();
  });

  testWidgets('the lyrics side covers the picture and keeps its text clear', (
    tester,
  ) async {
    final host = await _open(tester, place: LyricsNowPlayingPlace.cover);
    host.container.read(lyricsCoverSideProvider.notifier).turn();
    await tester.pump(const Duration(seconds: 1));
    final picture = _picture(tester);
    expect(tester.getRect(find.byType(NowPlayingCoverSides)), picture);
    final lyrics = tester.getRect(
      find.descendant(
        of: find.byType(NowPlayingCoverSides),
        matching: find.byType(Scrollable),
      ),
    );
    expect(lyrics.top, greaterThanOrEqualTo(_bar));
    expect(
      lyrics.bottom,
      lessThanOrEqualTo(picture.bottom - picture.height * 0.23 + 0.5),
    );
  });

  testWidgets('the cover flies to the whole picture and the fade comes late', (
    tester,
  ) async {
    await _open(tester);
    final picture = _picture(tester);
    collapsePlayer(tester);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    final flying = find.byType(StripCover);
    final faded = find.descendant(
      of: flying,
      matching: find.byType(ShaderMask),
    );
    // Leaving the page: from the picture's own rect, with its fade.
    expect(tester.getRect(flying).top, closeTo(picture.top, 40));
    expect(faded, findsOneWidget);
    var steps = 0;
    while (panelState(tester).value > 0.5 && steps++ < 60) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(faded, findsNothing);
    await settlePanel(tester);
  });
}
