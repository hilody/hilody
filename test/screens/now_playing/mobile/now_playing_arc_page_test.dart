import 'package:hilody/src/library/state/track_search_provider.dart';

import '../../../support/blocks_all_ai_source_filter.dart';

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/domain/ask_ai_target.dart';
import 'package:hilody/src/library/ui/info/song_info_view.dart';
import 'package:hilody/src/library/ui/menus/ask_ai_entry.dart';
import 'package:hilody/src/lyrics/domain/lyrics_display_prefs.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/state/lyrics_cover_side_provider.dart';
import 'package:hilody/src/lyrics/state/lyrics_settings.dart';
import 'package:hilody/src/lyrics/state/playing_lyrics_providers.dart';
import 'package:hilody/src/lyrics/ui/now_playing_lyric_line.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/domain/now_playing_cover.dart';
import 'package:hilody/src/playback/domain/playback_views.dart';
import 'package:hilody/src/playback/state/cover_top_color_provider.dart';
import 'package:hilody/src/playback/state/playback_position_provider.dart';
import 'package:hilody/src/playback/state/sleep_timer_provider.dart';
import 'package:hilody/src/playback/ui/playback_waveform_seek_bar.dart';
import 'package:hilody/src/screens/now_playing/ui/favorite_button.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/cover_swiper.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/now_playing_arc_column.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/now_playing_cover_sides.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/now_playing_deck.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/now_playing_title_row.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/queue_strip.dart';
import 'package:hilody/src/screens/settings/state/display_settings.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../lyrics/ui/lyrics_ui_host.dart' show syncedLyrics;
import '../../../playback/support/ui_host.dart';
import '../../../playback/ui/sleep_timer/sleep_timer_modal_host.dart';
import '../../../shell/support/player_panel_harness.dart';
import '../../../support/async_settle.dart';
import 'support/now_playing_cover_pixels.dart';

const _top = 24.0;
const _bottom = 24.0;

class _Ask implements AskAiEntry {
  int asked = 0;

  @override
  Future<void> ask(BuildContext context, AskAiTarget target) async => asked++;
}

Future<UiHost> _open(
  WidgetTester tester, {
  Size size = const Size(393, 873),
  double textScale = 1,
  bool reduceMotion = false,
  NowPlayingCoverKind kind = NowPlayingCoverKind.arc,
  LyricsNowPlayingPlace place = LyricsNowPlayingPlace.under,
  TrackLyrics? lyrics,
  List<Override> overrides = const [],
  Color? plainCover,
}) async {
  tester.view.padding = const FakeViewPadding(top: _top, bottom: _bottom);
  tester.view.viewPadding = const FakeViewPadding(top: _top, bottom: _bottom);
  addTearDown(tester.view.reset);
  final host = await pumpPlayerPanel(
    tester,
    size: size,
    textScale: textScale,
    reduceMotion: reduceMotion,
    shellBody: const Center(child: Text('home page')),
    overrides: [
      playingLyricsLineProvider.overrideWithValue(3),
      playingLyricsProvider.overrideWithValue(
        PlayingLyrics(
          entryId: 1,
          trackId: const TrackId(1),
          lyrics: lyrics ?? LyricsShown(syncedLyrics(40)),
        ),
      ),
      if (plainCover != null) ...await plainCoverOverrides(tester, plainCover),
      ...overrides,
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
  if (plainCover != null) await waitForPlainCover(tester);
  await tester.pump(const Duration(seconds: 1));
  await tester.pump();
  return host;
}

/// A playing bar never settles: a fixed number of frames instead.
Future<void> _frames(WidgetTester tester, [int ms = 800]) async {
  for (var t = 0; t < ms; t += 16) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

final _bar = find.byType(PlaybackWaveformSeekBar);

ArcGeometry? _arc(WidgetTester tester) => _bar.evaluate().isEmpty
    ? null
    : tester.widget<PlaybackWaveformSeekBar>(_bar).arc;

Rect _title(WidgetTester tester) =>
    tester.getRect(find.byType(NowPlayingTitleRow));

/// What a finger exploring [at] is told: the semantics tree asked last
/// painted first, as Android does.
SemanticsNode? _explore(WidgetTester tester, Offset at) {
  SemanticsNode? find(SemanticsNode node, Offset point) {
    final transform = node.transform;
    final local = transform == null
        ? point
        : MatrixUtils.transformPoint(Matrix4.inverted(transform), point);
    final children = node.debugListChildrenInOrder(
      DebugSemanticsDumpOrder.inverseHitTest,
    );
    for (final child in children.reversed) {
      if (find(child, local) case final hit?) return hit;
    }
    final data = node.getSemanticsData();
    final says =
        data.label.isNotEmpty ||
        data.tooltip.isNotEmpty ||
        data.flagsCollection.isSlider;
    return says && node.rect.contains(local) ? node : null;
  }

  final root = tester.binding.renderViews.single.owner!.semanticsOwner!;
  return find(root.rootSemanticsNode!, at * tester.view.devicePixelRatio);
}

String _said(SemanticsNode? node) {
  final data = node?.getSemanticsData();
  return '${data?.label} ${data?.tooltip}'.trim();
}

/// The cover's painters are not part of the package's API.
Finder _painter(String type) => find.byWidgetPredicate(
  (w) => w is CustomPaint && '${w.painter.runtimeType}' == type,
  skipOffstage: false,
);

Finder _button(IconData icon) =>
    find.ancestor(of: find.byIcon(icon), matching: find.byType(KIconButton));

/// Pulls the page down until the panel's value is under [value].
Future<TestGesture> _pullTo(WidgetTester tester, double value) async {
  final g = await tester.startGesture(const Offset(200, 560));
  var steps = 0;
  while (panelState(tester).value > value && steps++ < 200) {
    await g.moveBy(const Offset(0, 6));
    await tester.pump(const Duration(milliseconds: 16));
  }
  return g;
}

double _light(Color color) => color.computeLuminance();

void main() {
  for (final size in const [Size(393, 873), Size(360, 800)]) {
    for (final scale in const [1.0, 1.3, 2.0]) {
      testWidgets('is drawn at $size, text $scale', (tester) async {
        await _open(tester, size: size, textScale: scale);
        expect(tester.takeException(), isNull);
        final arc = _arc(tester)!;
        final column = tester.getRect(find.byType(NowPlayingArcColumn));
        final play = tester.getRect(find.byType(KTransportRow));
        expect(column.bottom, lessThanOrEqualTo(play.top - 12));
        expect(column.right, size.width - 16);
        expect(column.top, greaterThanOrEqualTo(arc.edgeAt(size.width - 64)));
        // Room for the bar that comes out under the text.
        final format = tester.getRect(find.byType(KTimeRow));
        expect(format.bottom + 34 + 12, lessThanOrEqualTo(play.top + 0.5));
        expect(_title(tester).right, lessThanOrEqualTo(column.left - 12));
      });
    }
  }

  testWidgets('the picture runs from the top edge, the bar lies on it', (
    tester,
  ) async {
    await _open(tester);
    final arc = _arc(tester)!;
    expect(arc.width, 393);
    final picture = tester.getRect(find.byType(CoverSwiper));
    expect((picture.left, picture.top), (0, 0));
    expect(picture.height, arc.coverHeight);
    expect(tester.getRect(_bar).top, 0);
    expect(tester.getRect(_bar).height, arc.barHeight);
    expect(find.byType(KGroundFade), findsNothing);
    expect(find.byType(KStatusScrim), findsOneWidget);
    expect(find.byType(NowPlayingLyricLine), findsOneWidget);
    expect(find.byIcon(KIcons.moreVert), findsOneWidget);
    expect(find.byType(FavoriteButton), findsOneWidget);
  });

  for (final (name, size, scale) in const [
    ('a short window', Size(360, 640), 1.0),
    ('large text', Size(360, 700), 2.0),
  ]) {
    testWidgets('gives way to the full bleed in $name', (tester) async {
      await _open(tester, size: size, textScale: scale);
      expect(tester.takeException(), isNull);
      expect(_arc(tester), isNull);
      expect(find.byType(NowPlayingArcColumn), findsNothing);
      expect(find.byType(KGroundFade), findsOneWidget);
    });
  }

  testWidgets('a window wider than high draws the square', (tester) async {
    await _open(tester, size: const Size(873, 393));
    expect(_arc(tester), isNull);
    expect(find.byType(KGroundFade), findsNothing);
    expect(find.byType(KStatusScrim), findsNothing);
  });

  testWidgets('the other kinds draw no arc', (tester) async {
    await _open(tester, kind: NowPlayingCoverKind.bleed);
    expect(_arc(tester), isNull);
    expect(find.byType(NowPlayingArcColumn), findsNothing);
  });

  testWidgets('lyrics on the card take the block away', (tester) async {
    await _open(tester, place: LyricsNowPlayingPlace.card);
    expect(_arc(tester), isNotNull);
    expect(find.byType(NowPlayingLyricLine), findsNothing);
    expect(
      tester.widget<NowPlayingDeck>(find.byType(NowPlayingDeck)).lyricsPage,
      isTrue,
    );
  });

  testWidgets('the column: Ask AI only with a chat, its place kept', (
    tester,
  ) async {
    await _open(tester);
    expect(find.byIcon(KIcons.ai), findsNothing);
    final timer = tester.getCenter(find.byIcon(KIcons.sleepTimer));
    final ask = _Ask();
    await tester.pumpWidget(const SizedBox());
    await _open(tester, overrides: [askAiEntryProvider.overrideWithValue(ask)]);
    expect(tester.getCenter(find.byIcon(KIcons.sleepTimer)), timer);
    for (final icon in [KIcons.ai, KIcons.sleepTimer, KIcons.moreVert]) {
      expect(tester.getSize(_button(icon)), const Size(48, 48));
    }
    await tester.tap(find.byIcon(KIcons.ai));
    await tester.pump();
    expect(ask.asked, 1);
  });

  testWidgets('the column: Ask AI is off on a song kept from the AI', (
    tester,
  ) async {
    final ask = _Ask();
    await _open(
      tester,
      overrides: [
        askAiEntryProvider.overrideWithValue(ask),
        aiSourceFilterProvider.overrideWithValue(
          const BlocksAllAiSourceFilter(),
        ),
      ],
    );
    final button = tester.widget<KIconButton>(_button(KIcons.ai));
    expect(button.onPressed, isNull);
    expect(button.tooltip, contains('does not allow'));
    final semantics = tester.ensureSemantics();
    await tester.pump();
    expect(
      find.bySemanticsLabel(RegExp('Ask AI.*does not allow')),
      findsOneWidget,
    );
    semantics.dispose();
    expect(ask.asked, 0);
  });

  testWidgets('a running sleep timer is marked and named', (tester) async {
    final host = await _open(
      tester,
      overrides: [sleepTimerProvider.overrideWith(FakeSleepTimer.new)],
    );
    KIconButton button() => tester.widget(_button(KIcons.sleepTimer));
    final primary = Theme.of(tester.element(_bar)).colorScheme.primary;
    expect(button().badgeDot, isFalse);
    expect(button().color, isNot(primary));
    final off = button().tooltip;
    (host.container.read(sleepTimerProvider.notifier) as FakeSleepTimer).set(
      runningMinutes(),
    );
    await tester.pump();
    expect(button().badgeDot, isTrue);
    expect(button().color, primary);
    expect(button().tooltip, isNot(off));
  });

  testWidgets('the text moves down with the bar and back', (tester) async {
    await _open(tester);
    final rest = _title(tester).top;
    final column = tester.getRect(find.byType(NowPlayingArcColumn));
    final track = _arc(tester)!.track(0);
    await tester.tapAt(track.point(0.5));
    await _frames(tester);
    expect(_title(tester).top, rest + 34);
    expect(tester.getRect(find.byType(NowPlayingArcColumn)), column);
    await tester.pump(const Duration(seconds: 2));
    await _frames(tester);
    expect(_title(tester).top, rest);
  });

  testWidgets('reduced motion keeps the text where it is', (tester) async {
    await _open(tester, reduceMotion: true);
    final rest = _title(tester).top;
    await tester.tapAt(_arc(tester)!.track(0).point(0.5));
    await _frames(tester);
    expect(_title(tester).top, rest);
    // It already leaves the room of the bar that comes out.
    final arc = _arc(tester)!;
    expect(rest, greaterThanOrEqualTo(arc.lowestOver(24, 293) + 16 + 34));
  });

  for (final (name, still, out) in const [
    ('the bar at rest', false, false),
    ('the bar out', false, true),
    ('reduced motion', true, false),
  ]) {
    testWidgets('a tap on the format line opens the song info, $name', (
      tester,
    ) async {
      await _open(tester, reduceMotion: still);
      if (out) {
        await tester.tapAt(_arc(tester)!.track(0).point(0.5));
        await _frames(tester);
      }
      await tester.tapAt(tester.getCenter(find.byType(KTimeRow)));
      await tester.pump();
      await settleIo(tester);
      await _frames(tester);
      expect(find.byType(SongInfoView), findsOneWidget);
    });
  }

  for (final size in const [Size(393, 873), Size(360, 800), Size(800, 1280)]) {
    testWidgets('explore by touch finds the heart and the lyrics, $size', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      // The engine fake reports no length; the slider needs one to seek.
      final host = await _open(
        tester,
        size: size,
        overrides: [
          playbackPositionProvider.overrideWith(
            (ref) => Stream.value(
              const PlaybackPosition(
                entryId: 1,
                position: Duration(seconds: 100),
                duration: Duration(minutes: 4),
              ),
            ),
          ),
        ],
      );
      final slider = find.semantics.byFlag(SemanticsFlag.isSlider).evaluate();
      final bar = slider.singleWhere((n) => n.label == 'Playback position');
      for (final target in [
        find.byType(FavoriteButton),
        find.byType(NowPlayingLyricLine),
      ]) {
        final node = _explore(tester, tester.getCenter(target));
        expect(node, isNotNull);
        expect(node!.flagsCollection.isSlider, isFalse, reason: _said(node));
      }
      expect(
        _said(_explore(tester, tester.getCenter(find.byType(FavoriteButton)))),
        contains('favorites'),
      );
      String lyricsSaid() => _said(
        _explore(tester, tester.getCenter(find.byType(NowPlayingLyricLine))),
      );
      expect(lyricsSaid(), contains('Lyrics'));
      // The lyrics answer where they stand with the bar out too.
      final rest = _title(tester).top;
      await tester.tapAt(_arc(tester)!.track(0).point(0.5));
      await _frames(tester);
      expect(_title(tester).top, rest + 34);
      expect(lyricsSaid(), contains('Lyrics'));
      await tester.pump(const Duration(seconds: 2));
      await _frames(tester);
      // Over the track, it is the slider that answers.
      final onTrack = _arc(tester)!.track(0).point(0.5);
      expect(_explore(tester, onTrack)?.id, bar.id);
      // And it still seeks both ways.
      for (final action in [
        SemanticsAction.increase,
        SemanticsAction.decrease,
      ]) {
        final before = bar.value;
        await host.run(tester, () async {
          tester.binding.renderViews.single.owner!.semanticsOwner!
              .performAction(bar.id, action);
        });
        await _frames(tester);
        expect(bar.value, isNot(before), reason: '$action');
      }
      semantics.dispose();
    });
  }

  testWidgets('the column is read after the text, its buttons together', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _open(
      tester,
      overrides: [askAiEntryProvider.overrideWithValue(_Ask())],
    );
    final read = [
      for (final node in tester.semantics.simulatedAccessibilityTraversal())
        '${node.label} ${node.getSemanticsData().tooltip}'.trim(),
    ];
    int at(String text) {
      final i = read.indexWhere((s) => s.contains(text));
      expect(i, isNonNegative, reason: '$text in $read');
      return i;
    }

    final first = at('favorites');
    expect(
      [at('Ask AI'), at('Sleep timer'), at('More')],
      [first + 1, first + 2, first + 3],
      reason: '$read',
    );
    final title = tester.widget<NowPlayingTitleRow>(
      find.byType(NowPlayingTitleRow),
    );
    expect(at(title.title), lessThan(first), reason: '$read');
    semantics.dispose();
  });

  testWidgets('the travelling text does not repaint the cover\'s layer', (
    tester,
  ) async {
    await _open(tester);
    final shadow = tester.renderObject(_painter('ArcCoverShadowPainter'));
    final clip = tester.renderObject(
      find.byWidgetPredicate(
        (w) => w is ClipPath && '${w.clipper.runtimeType}' == 'ArcCoverClipper',
      ),
    );
    final rest = _title(tester).top;
    await tester.tapAt(_arc(tester)!.track(0).point(0.5));
    var paints = 0;
    final previous = debugOnProfilePaint;
    try {
      debugOnProfilePaint = (object) {
        if (object == shadow || object == clip) paints++;
      };
      await _frames(tester);
    } finally {
      debugOnProfilePaint = previous;
    }
    expect(_title(tester).top, rest + 34);
    expect(paints, 0);
  });

  testWidgets('the cover at rest has its round edge, rim and shadow', (
    tester,
  ) async {
    await _open(tester, plainCover: Colors.white);
    final arc = _arc(tester)!;
    // Right of the column, where nothing else is drawn.
    final edge = arc.edgeAt(388);
    final [inside, rim, shaded, ground] = await windowPixels(tester, [
      const Offset(250, 100),
      Offset(388, edge - 3),
      Offset(388, edge + 4),
      Offset(388, edge + 60),
    ]);
    expect(_light(inside), greaterThan(0.9));
    expect(_light(rim), lessThan(_light(inside) - 0.15));
    expect(_light(shaded), lessThan(_light(ground) - 0.05));
    // The shadow does not fade towards the side of the screen.
    final [side, near] = await windowPixels(tester, [
      Offset(0, arc.edgeAt(0) + 4),
      Offset(3, arc.edgeAt(3) + 4),
    ]);
    expect(_light(side), closeTo(_light(near), 0.01));
    // Round: the picture's box goes on below the edge.
    expect(edge + 60, lessThan(arc.coverHeight));
  });

  testWidgets('the flying cover keeps the round edge, the rim and the shade', (
    tester,
  ) async {
    await _open(tester, plainCover: Colors.white);
    final arc = _arc(tester)!;
    final edge = arc.edgeAt(388);
    final g = await tester.startGesture(const Offset(200, 120));
    await g.moveBy(const Offset(0, 40));
    await g.moveBy(const Offset(0, -2));
    await tester.pump();
    await settleIo(tester);
    expect(panelState(tester).value, closeTo(1, 0.01));
    expect(
      find.descendant(
        of: find.byType(StripCover),
        matching: find.byType(KStatusScrim),
      ),
      findsOneWidget,
    );
    // The page's own rim and shadow are gone with its picture.
    expect(_painter('ArcRimPainter'), findsNothing);
    expect(_painter('ArcCoverShadowPainter'), findsNothing);
    final [inside, rim, below] = await windowPixels(tester, [
      const Offset(250, 100),
      Offset(388, edge - 3),
      Offset(388, edge + 30),
    ]);
    expect(_light(inside), greaterThan(0.9));
    expect(_light(rim), lessThan(_light(inside) - 0.15));
    expect(_light(below), greaterThan(_light(rim) + 0.1));
    expect(_light(below), isNot(closeTo(_light(inside), 0.001)));
    await g.up();
    await settlePanel(tester, maxFrames: 120);
    await settleIo(tester);
  });

  testWidgets('the bar is gone at 0.6 of the way to the mini player', (
    tester,
  ) async {
    await _open(tester);
    double opacity() {
      var found = 1.0;
      tester.element(_bar).visitAncestorElements((e) {
        final own = KPanelFade.opacityOfRenderObject(e.renderObject);
        if (own != null) found = own;
        return own == null;
      });
      return found;
    }

    expect(opacity(), 1);
    final g = await _pullTo(tester, 0.6);
    expect(opacity(), 0);
    await g.cancel();
    await _frames(tester);
  });

  for (final (cover, icons) in const [
    (Colors.white, Brightness.dark),
    (Colors.black, Brightness.light),
  ]) {
    testWidgets('over a cover topped $cover the status icons are $icons', (
      tester,
    ) async {
      await _open(
        tester,
        overrides: [
          coverTopColorProvider.overrideWith((ref, id) async => cover),
        ],
      );
      expect(statusBarIcons(tester), icons);
    });
  }

  testWidgets('⋮ opens the menu of the song', (tester) async {
    await _open(tester);
    expect(find.byType(BottomSheet), findsNothing);
    await tester.tap(find.byIcon(KIcons.moreVert));
    await settleIo(tester);
    await _frames(tester);
    expect(find.byType(BottomSheet), findsOneWidget);
  });

  testWidgets('the format line has no times', (tester) async {
    await _open(tester);
    final row = tester.widget<KTimeRow>(find.byType(KTimeRow));
    expect((row.start, row.end), (null, null));
  });

  testWidgets('a hold on the bar never opens the lyrics of the cover', (
    tester,
  ) async {
    final host = await _open(tester, place: LyricsNowPlayingPlace.cover);
    host.container.read(lyricsCoverSideProvider.notifier).turn();
    await _frames(tester);
    final arc = _arc(tester)!;
    final sides = tester.widget<NowPlayingCoverSides>(
      find.byType(NowPlayingCoverSides),
    );
    expect(sides.onOpenLyrics, isNotNull);
    final list = tester.getRect(
      find.descendant(
        of: find.byType(NowPlayingCoverSides),
        matching: find.byType(Scrollable),
      ),
    );
    expect(list.bottom, lessThanOrEqualTo(nowPlayingArcCoverRoom(arc)));
    expect(list.top, greaterThanOrEqualTo(_top));
    await tester.longPressAt(arc.track(0).point(0.5));
    await _frames(tester);
    expect(find.byType(NowPlayingCoverSides), findsOneWidget);
    expect(host.container.read(lyricsCoverSideProvider), isTrue);
  });

  testWidgets('a tap on the bar does not turn the cover', (tester) async {
    final host = await _open(tester, place: LyricsNowPlayingPlace.cover);
    final spot = _arc(tester)!.track(0).point(0.5);
    for (final up in [false, true]) {
      if (up) host.container.read(lyricsCoverSideProvider.notifier).turn();
      await _frames(tester);
      await tester.tapAt(spot);
      await _frames(tester);
      expect(host.container.read(lyricsCoverSideProvider), up);
    }
    // Under the lyrics and off the band, a tap still turns it.
    await tester.tapAt(const Offset(60, 320));
    await _frames(tester);
    expect(host.container.read(lyricsCoverSideProvider), isFalse);
  });

  testWidgets('the flight starts and ends on the round edge', (tester) async {
    await _open(tester);
    final look = nowPlayingFlightLook(
      Theme.of(tester.element(_bar)).textTheme,
      arc: _arc(tester),
    );
    expect(look.coverArc, _arc(tester));
    expect(look.coverRadius, BorderRadius.zero);
    final arc = _arc(tester)!;
    final box = Size(arc.width, arc.coverHeight);
    final round = arcFlightPath(arc, box, 0, BorderRadius.zero);
    for (final x in [1.0, 100.0, 250.0, 392.0]) {
      expect(round.contains(Offset(x, arc.edgeAt(x) - 1.5)), isTrue);
      expect(round.contains(Offset(x, arc.edgeAt(x) + 1.5)), isFalse);
    }
    const radius = BorderRadius.all(Radius.circular(8));
    final flat = arcFlightPath(arc, box, 1, radius);
    expect(flat.getBounds(), Offset.zero & box);
    expect(flat.contains(Offset(200, box.height - 1)), isTrue);
    expect(flat.contains(const Offset(1, 1)), isFalse);
  });

  testWidgets('a flight takes the shade, rim and shadow with the cover', (
    tester,
  ) async {
    await _open(tester);
    expect(find.byType(KStatusScrim), findsOneWidget);
    expect(find.byType(CustomPaint, skipOffstage: false), findsWidgets);
    final drag = await tester.startGesture(const Offset(200, 560));
    for (var i = 0; i < 6; i++) {
      await drag.moveBy(const Offset(0, 40));
      await tester.pump(const Duration(milliseconds: 16));
    }
    // The flying cover draws its own.
    final page = find.descendant(
      of: find.byType(NowPlayingScrollPage),
      matching: find.byType(KStatusScrim),
    );
    expect(page, findsNothing);
    await drag.cancel();
    await _frames(tester);
  });
}
