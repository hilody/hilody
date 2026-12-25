import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/state/browse/selection_providers.dart';
import 'package:hilody/src/library/ui/selection/selection_panel.dart';
import 'package:hilody/src/media/domain/cover_colors.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody/src/playback/state/playing_cover_colors.dart';
import 'package:hilody/src/playback/state/track_info_providers.dart';
import 'package:hilody/src/playback/ui/flight_source.dart';
import 'package:hilody/src/playback/ui/mini_player.dart';
import 'package:hilody/src/playback/ui/queue/queue_header.dart';
import 'package:hilody/src/playback/ui/queue/queue_row.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/queue_stage.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/queue_strip.dart';
import 'package:hilody/src/screens/now_playing/ui/queue_panel.dart';
import 'package:hilody/src/screens/settings/state/app_color_settings.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/now_playing_side_column.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../playback/support/controller_harness.dart' show ctx;
import '../../../playback/support/ui_host.dart';
import '../../../shell/support/player_panel_harness.dart';
import '../../../support/async_settle.dart';
import '../../../support/app_color_tint.dart';
import '../../../support/icon_button_finders.dart';
import '../support/song_menu_pump.dart' show menuLoads;
import '../support/lyrics_block.dart';

Future<void> _frames(WidgetTester tester, [int n = 8]) async {
  for (var i = 0; i < n; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Now Playing with the queue sheet open on top of it.
Future<UiHost> _openFromNowPlaying(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  double textScale = 1,
  bool withArtist = false,
  bool reduceMotion = false,
  List<Override> overrides = const [],
}) async {
  final host = await pumpPlayerPanel(
    tester,
    shellBody: const Text('home'),
    size: size,
    reduceMotion: reduceMotion,
    textScale: textScale,
    overrides: [
      ...overrides,
      if (withArtist)
        trackInfoProvider.overrideWith(
          (ref, id) => Stream.value(
            TrackInfo(
              id: id,
              title: 'A Song',
              artist: 'An Artist',
              status: TrackAvailability.present,
              relPath: 'a.mp3',
            ),
          ),
        ),
    ],
  );
  await openNowPlaying(tester);
  if (find.byType(NowPlayingSideColumn).evaluate().isNotEmpty) {
    // Sideways there is no deck: the header's button.
    await tester.tap(find.byIcon(KIcons.queue));
  } else {
    await showNextPage(tester);
    await tester.ensureVisible(byQueueCard());
    await tester.pump();
    await tester.tap(byQueueCard());
  }
  await tester.pump();
  await _frames(tester);
  await settleIo(tester);
  return host;
}

Finder get _sheet => find.byType(QueueStage);

void main() {
  for (final size in const [Size(844, 390), Size(900, 720)]) {
    testWidgets('queue sheet is capped and centred at $size', (tester) async {
      await _openFromNowPlaying(tester, size: size);
      final rect = tester.getRect(find.byType(QueuePanel));
      expect(rect.width, KLayout.sheet);
      expect(rect.center.dx, size.width / 2);
      expect(
        find.byType(MobileNowPlaying),
        findsOneWidget,
        reason: 'the page stays painted beside the sheet',
      );
      await tester.tapAt(Offset(20, size.height - 40));
      await tester.pump();
      await settlePanel(tester);
      expect(panelState(tester).settled.value, isTrue);
      expect(find.byType(QueuePanel), findsNothing, reason: 'the tap closes');
      expect(find.byType(MobileNowPlaying), findsOneWidget);
    });
  }
  for (final reduced in [true, false]) {
    testWidgets(
      'portrait queue head menu stays over sheet (reduced: $reduced)',
      (tester) async {
        await _openFromNowPlaying(
          tester,
          size: const Size(400, 800),
          reduceMotion: reduced,
        );
        await tester.tap(
          find.descendant(
            of: find.byType(QueueMoreMenu),
            matching: byIconButton('More'),
          ),
        );
        await _frames(tester);
        expect(_sheet, findsOneWidget);
        expect(find.text('Select several').hitTestable(), findsOneWidget);
      },
    );
  }

  testWidgets(
    'changing flight at the end of a hold keeps the same queue panel',
    (tester) async {
      await pumpPlayerPanel(tester);
      await tester.longPress(find.byType(MiniPlayer));
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.widget<QueueStage>(_sheet).flight, isNull);
      final panel = tester.widget<QueuePanel>(find.byType(QueuePanel));
      await settlePanel(tester);
      expect(tester.widget<QueueStage>(_sheet).flight, isNotNull);
      expect(tester.widget<QueuePanel>(find.byType(QueuePanel)), same(panel));
    },
  );

  testWidgets('the tint takes the playing cover palette', (tester) async {
    await _openFromNowPlaying(
      tester,
      overrides: [
        playingCoverColorsProvider.overrideWithValue(
          const PlayingCoverColorsFound(
            CoverColors(seed: 1, palette: [0xFFFF0000, 0xFF0000FF]),
          ),
        ),
      ],
    );
    final tint = tester.widget<CoverTintBackground>(
      find.descendant(of: _sheet, matching: find.byType(CoverTintBackground)),
    );
    expect(tint.palette, const [Color(0xFFFF0000), Color(0xFF0000FF)]);
    expect(tint.loading, isFalse);
  });

  for (final kind in [AppColorKind.wallpaper, AppColorKind.custom]) {
    testWidgets('the tint takes the app colours on ${kind.name}', (
      tester,
    ) async {
      await _openFromNowPlaying(tester, overrides: appColorWithoutCover(kind));
      expectAppColorTint(
        tester,
        find.descendant(of: _sheet, matching: find.byType(CoverTintBackground)),
      );
    });
  }

  testWidgets('a pending cover leaves the tint loading, not faded out', (
    tester,
  ) async {
    await _openFromNowPlaying(
      tester,
      overrides: [
        playingCoverColorsProvider.overrideWithValue(
          const PlayingCoverColorsPending(),
        ),
      ],
    );
    final tint = tester.widget<CoverTintBackground>(
      find.descendant(of: _sheet, matching: find.byType(CoverTintBackground)),
    );
    expect(tint.palette, isNull);
    expect(tint.loading, isTrue);
  });

  for (final (size, scale) in [
    (const Size(390, 844), 1.0),
    (const Size(360, 640), 1.0),
    (const Size(360, 640), 1.3),
  ]) {
    testWidgets(
      'opening the sheet lays out without overflow at $size, ×$scale',
      (tester) async {
        await _openFromNowPlaying(
          tester,
          size: size,
          textScale: scale,
          withArtist: true,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('the Queue button opens the sheet over Now Playing', (
    tester,
  ) async {
    await _openFromNowPlaying(tester);
    expect(_sheet, findsOneWidget);
    expect(find.byType(MobileNowPlaying, skipOffstage: false), findsOneWidget);
    expect(find.byType(QueueRow), findsWidgets);
    expect(find.text('Queue'), findsWidgets);
    await _frames(tester, 3);
  });

  testWidgets('Esc closes the sheet, with nothing focused and with a row '
      'focused', (tester) async {
    await _openFromNowPlaying(tester);
    // Nothing inside has focus: the scope itself does.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await _frames(tester);
    expect(_sheet, findsNothing);
    expect(find.byType(MobileNowPlaying), findsOneWidget);

    await tester.ensureVisible(byQueueCard());
    await tester.pump();
    await tester.tap(byQueueCard());
    await tester.pump();
    await _frames(tester);
    await settleIo(tester);
    expect(_sheet, findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    final focus = FocusManager.instance.primaryFocus;
    expect(
      focus?.context?.findAncestorWidgetOfExactType<QueueStage>(),
      isNotNull,
      reason: 'focus is inside the sheet',
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await _frames(tester);
    expect(_sheet, findsNothing);
  });

  testWidgets('Esc with a row menu open closes only the menu', (tester) async {
    await _openFromNowPlaying(tester);
    await tester.tap(
      find
          .descendant(
            of: find.byType(QueueRow).first,
            matching: find.byIcon(KIcons.moreVert),
          )
          .first,
    );
    await menuLoads(tester, until: find.text('Play this track'));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await _frames(tester);
    expect(find.text('Play this track'), findsNothing);
    expect(_sheet, findsOneWidget, reason: 'the sheet stays');

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await _frames(tester);
    expect(_sheet, findsNothing);
  });

  testWidgets('the strip holds the cover (72), the title and two buttons', (
    tester,
  ) async {
    await _openFromNowPlaying(tester);
    final cover = tester.getRect(find.byType(StripCover));
    expect(cover.size, const Size.square(72));
    expect(cover.left, 16);
    final play = tester.getRect(find.byType(StripPlay));
    expect(play.size, const Size.square(56));
    final next = tester.getRect(find.byType(StripNext));
    expect(next.size, const Size.square(48));
    expect(
      find.descendant(of: find.byType(StripText), matching: find.text('T0')),
      findsOneWidget,
    );
    await _frames(tester, 3);
  });

  testWidgets('the sheet has a fixed height from below the strip', (
    tester,
  ) async {
    await _openFromNowPlaying(tester);
    final strip = tester.getRect(find.byType(StripCover));
    final head = tester.getTopLeft(find.text('Queue').last);
    expect(head.dy, greaterThan(strip.bottom));
    final sheet = tester.getRect(
      find.descendant(of: _sheet, matching: find.byType(Material)).at(1),
    );
    expect(sheet.bottom, 844);
    await _frames(tester, 3);
  });

  testWidgets('the originals on Now Playing are hidden while the sheet is up', (
    tester,
  ) async {
    await _openFromNowPlaying(tester);
    final hosts = find
        .byType(FlightPieceHost, skipOffstage: false)
        .evaluate()
        .map((e) => e.widget as FlightPieceHost)
        .where(
          (h) =>
              h.source ==
              tester
                  .widget<MobileNowPlaying>(
                    find.byType(MobileNowPlaying, skipOffstage: false),
                  )
                  .flight,
        )
        .toList();
    expect(hosts.length, 4);
    for (final h in hosts) {
      expect(h.source.hidden.value, isTrue);
    }
    final hiddenOpacity = find.descendant(
      of: find
          .byWidgetPredicate(
            (w) => w is FlightPieceHost && w.source == hosts.first.source,
            skipOffstage: false,
          )
          .first,
      matching: find.byType(Opacity, skipOffstage: false),
      skipOffstage: false,
    );
    expect(tester.widget<Opacity>(hiddenOpacity.first).opacity, 0);
    await tester.binding.handlePopRoute();
    await tester.pump();
    await _frames(tester);
    for (final h in hosts) {
      expect(h.source.hidden.value, isFalse);
    }
    expect(tester.widget<Opacity>(hiddenOpacity.first).opacity, 1);
    await _frames(tester, 3);
  });

  testWidgets('mid-flight the cover is between its two places', (tester) async {
    await pumpPlayerPanel(
      tester,
      shellBody: const Text('home'),
      size: const Size(390, 844),
    );
    await openNowPlaying(tester);
    final big = tester.getRect(
      find
          .descendant(
            of: find.byType(FlightPieceHost).first,
            matching: find.byType(SizedBox),
          )
          .first,
    );
    await tester.ensureVisible(byQueueCard());
    await tester.pump();
    await tester.tap(byQueueCard());
    await tester.pump();
    await tester.pump(); // The spring takes its first tick after mounting.
    await tester.pump(const Duration(milliseconds: 200));
    final mid = tester.getRect(find.byType(StripCover));
    expect(mid.width, lessThan(big.width));
    expect(mid.width, greaterThan(72));
    await _frames(tester);
    expect(tester.getRect(find.byType(StripCover)).width, 72);
  });

  testWidgets('Back closes the sheet first, then Now Playing', (tester) async {
    final host = await _openFromNowPlaying(tester);
    await tester.binding.handlePopRoute();
    await tester.pump();
    await _frames(tester);
    expect(_sheet, findsNothing);
    expect(find.byType(MobileNowPlaying), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pump();
    await _frames(tester);
    expect(find.byType(MobileNowPlaying), findsNothing);
    expect(
      host.router!.routerDelegate.currentConfiguration.last.matchedLocation,
      '/shell',
    );
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('Back collapses the open selection panel, then closes the sheet, '
      'the selection kept', (tester) async {
    final host = await _openFromNowPlaying(tester);
    final selection = host.container.read(librarySelectionProvider.notifier);
    selection.toggle(host.h.tracks[1]);
    await tester.pump();
    selection.setExpanded(true);
    await tester.pump();
    await _frames(tester);
    expect(host.container.read(librarySelectionProvider).expanded, isTrue);
    expect(find.byType(SelectionPanel), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pump();
    await _frames(tester);
    expect(_sheet, findsOneWidget);
    expect(host.container.read(librarySelectionProvider).expanded, isFalse);

    await tester.binding.handlePopRoute();
    await tester.pump();
    await _frames(tester);
    expect(_sheet, findsNothing);
    expect(find.byType(MobileNowPlaying), findsOneWidget);
    expect(host.container.read(librarySelectionProvider).ids, [
      host.h.tracks[1],
    ]);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('the chevron closes the sheet', (tester) async {
    await _openFromNowPlaying(tester);
    await tester.tap(byIconButton('Minimise').last);
    await tester.pump();
    await _frames(tester);
    expect(_sheet, findsNothing);
    expect(find.byType(MobileNowPlaying), findsOneWidget);
    await _frames(tester, 3);
  });

  testWidgets('a tap on the strip cover closes the sheet', (tester) async {
    await _openFromNowPlaying(tester);
    await tester.tap(find.byType(StripCover));
    await tester.pump();
    await _frames(tester);
    expect(_sheet, findsNothing);
    await _frames(tester, 3);
  });

  testWidgets('a tap on the strip title closes the sheet', (tester) async {
    await _openFromNowPlaying(tester);
    await tester.tap(find.byType(StripText), warnIfMissed: false);
    await tester.pump();
    await _frames(tester);
    expect(_sheet, findsNothing);
    await _frames(tester, 3);
  });

  testWidgets('a tap on the empty strip (the scrim) closes the sheet', (
    tester,
  ) async {
    await _openFromNowPlaying(tester);
    await tester.tapAt(const Offset(200, 8));
    await tester.pump();
    await _frames(tester);
    expect(_sheet, findsNothing);
    await _frames(tester, 3);
  });

  Future<void> pullHead(WidgetTester tester, double dy) async {
    final grip = tester.getCenter(find.byType(Material).last);
    final head = tester.getCenter(find.text('Queue').last);
    final g = await tester.startGesture(Offset(head.dx, head.dy));
    await g.moveBy(Offset(0, dy));
    await tester.pump();
    await g.up();
    await tester.pump();
    await _frames(tester, 10);
    // keep the unused variable honest
    expect(grip, isNotNull);
  }

  testWidgets('a 99 dp pull on the head returns to open', (tester) async {
    await _openFromNowPlaying(tester);
    await pullHead(tester, KPanelFeel.commitDistance - 1);
    expect(_sheet, findsOneWidget);
    expect(tester.getRect(find.byType(StripCover)).width, closeTo(72, 0.01));
    await _frames(tester, 3);
  });

  testWidgets('a 101 dp pull on the head closes the sheet', (tester) async {
    await _openFromNowPlaying(tester);
    await pullHead(tester, KPanelFeel.commitDistance + 1);
    expect(_sheet, findsNothing);
    expect(find.byType(MobileNowPlaying), findsOneWidget);
    await _frames(tester, 3);
  });

  testWidgets('the sheet keeps its height with a single entry', (tester) async {
    final host = await pumpPlayerPanel(
      tester,
      size: const Size(390, 844),
      play: false,
    );
    await host.run(
      tester,
      () => host.h.c.playTracks([host.h.tracks.first], context: ctx),
    );
    await openNowPlaying(tester);
    await tester.ensureVisible(byQueueCard());
    await tester.pump();
    await tester.tap(byQueueCard());
    await tester.pump();
    await _frames(tester);
    await settleIo(tester);
    expect(find.byType(QueueRow), findsOneWidget);
    // The head is right under the strip, the footer buttons at the bottom.
    expect(tester.getTopLeft(find.text('Queue').last).dy, lessThan(200));
    expect(
      tester.getBottomLeft(find.byIcon(KIcons.shuffle)).dy,
      greaterThan(760),
    );
    await _frames(tester, 3);
  });

  testWidgets('scrolling the list does not move the sheet', (tester) async {
    await _openFromNowPlaying(tester);
    final before = tester.getTopLeft(find.text('Queue').last);
    await tester.drag(find.byType(QueueRow).first, const Offset(0, -200));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.getTopLeft(find.text('Queue').last), before);
    await _frames(tester, 3);
  });

  testWidgets('removing the only entry closes the sheet and the page', (
    tester,
  ) async {
    final host = await pumpPlayerPanel(
      tester,
      shellBody: const Text('home'),
      size: const Size(390, 844),
      play: false,
    );
    await host.run(
      tester,
      () => host.h.c.playTracks([host.h.tracks.first], context: ctx),
    );
    await tester.pump();
    await settleIo(tester);
    await openNowPlaying(tester);
    await tester.ensureVisible(byQueueCard());
    await tester.pump();
    await tester.tap(byQueueCard());
    await tester.pump();
    await _frames(tester);
    await settleIo(tester);
    final row = tester.widget<QueueRow>(find.byType(QueueRow).first);
    await host.run(tester, () async => row.onRemove());
    await settleIo(tester);
    await _frames(tester);
    expect(_sheet, findsNothing);
    expect(find.byType(MobileNowPlaying), findsNothing);
    expect(
      host.router!.routerDelegate.currentConfiguration.last.matchedLocation,
      '/shell',
    );
    expect(find.byType(MiniPlayer), findsNothing);
    expect(find.text('Undo'), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(find.text("Undo"));
      await host.h.settle();
      await _frames(tester);
    });
    await settleIo(tester);
    await _frames(tester);
    expect(find.byType(MiniPlayer), findsOneWidget);
    expect(panelState(tester).value, 0);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a source that is not on screen makes the pieces fade in', (
    tester,
  ) async {
    final orphan = FlightSource();
    addTearDown(orphan.dispose);
    final value = AnimationController.unbounded(vsync: tester, value: 1.4);
    addTearDown(value.dispose);
    final host = await pumpWithPlayer(
      tester,
      QueueStage(
        value: value,
        flight: orphan,
        onStart: () => KPullDrag.dead,
        onClose: () {},
      ),
      size: const Size(390, 844),
    );
    final opacities = find.descendant(
      of: find.byType(KSharedFlight),
      matching: find.byType(Opacity),
    );
    expect(tester.widget<Opacity>(opacities.first).opacity, lessThan(1));
    value.value = 2;
    await _frames(tester);
    expect(tester.widget<Opacity>(opacities.first).opacity, 1);
    expect(host, isNotNull);
    await _frames(tester, 3);
  });

  testWidgets('a long press hides the originals until the panel returns home', (
    tester,
  ) async {
    await pumpPlayerPanel(tester, shellBody: const Text('home'));
    final card = find.byType(MiniPlayer);
    final source = tester.widget<MiniPlayer>(card).flight!;
    final screen = tester.element(find.text('home'));
    await tester.longPress(card);
    await settlePanel(tester);
    expect(_sheet, findsOneWidget);
    expect(find.byType(MobileNowPlaying), findsNothing);
    expect(source.hidden.value, isTrue);
    await tester.binding.handlePopRoute();
    await settlePanel(tester);
    expect(_sheet, findsNothing);
    expect(source.hidden.value, isFalse);
    expect(screen.mounted, isTrue);
    expect(find.byType(MobileNowPlaying), findsOneWidget);
  });

  /// Distance between two colours (sum of channel differences).
  double apart(Color a, Color b) =>
      (a.r - b.r).abs() + (a.g - b.g).abs() + (a.b - b.b).abs();

  /// Colour of the strip's flying Next on each frame of [frames].
  Future<List<Color>> nextColours(WidgetTester tester, int frames) async {
    final colours = <Color>[];
    for (var i = 0; i < frames; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      final next = find.descendant(
        of: find.byType(StripNext),
        matching: byIconButton('Next'),
      );
      if (next.evaluate().isNotEmpty) colours.add(glyphColorOf(tester, next));
    }
    return colours;
  }

  testWidgets('the Next that flies from Now Playing blends from onSurface to '
      'the strip colour, in no single step', (tester) async {
    await pumpPlayerPanel(
      tester,
      shellBody: const Text('home'),
      size: const Size(390, 844),
    );
    await openNowPlaying(tester);
    final scheme = Theme.of(tester.element(find.byType(MobileNowPlaying)))
        .colorScheme;
    await tester.ensureVisible(byQueueCard());
    await tester.pump();
    await tester.tap(byQueueCard());
    await tester.pump();
    final colours = await nextColours(tester, 40);
    await _frames(tester);
    final span = apart(scheme.onSurface, scheme.onSurfaceVariant);
    expect(span, greaterThan(0));
    // Starts at the page's colour, ends at the strip's, never jumps.
    expect(apart(colours.first, scheme.onSurface), lessThan(span * 0.4));
    for (var i = 1; i < colours.length; i++) {
      expect(
        apart(colours[i], colours[i - 1]),
        lessThan(span * 0.4),
        reason: 'frame $i',
      );
    }
    final settled = glyphColorOf(
      tester,
      find.descendant(
        of: find.byType(StripNext),
        matching: byIconButton('Next'),
      ),
    );
    expect(settled, scheme.onSurfaceVariant);
    // And back: closing flies it home with no jump at the page's end.
    await tester.binding.handlePopRoute();
    await tester.pump();
    final back = await nextColours(tester, 40);
    for (var i = 1; i < back.length; i++) {
      expect(apart(back[i], back[i - 1]), lessThan(span * 0.4), reason: '$i');
    }
    expect(apart(back.last, scheme.onSurface), lessThan(span * 0.4));
    await _frames(tester, 3);
  });

  testWidgets('holding the card keeps Next quiet all the way to the strip', (
    tester,
  ) async {
    await pumpPlayerPanel(tester);
    final scheme = Theme.of(tester.element(find.byType(MiniPlayer)))
        .colorScheme;
    final g = await tester.startGesture(
      tester.getCenter(find.byType(MiniPlayer)),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await g.up();
    await tester.pump();
    final colours = await nextColours(tester, 40);
    expect(colours, isNotEmpty);
    expect(colours, everyElement(scheme.onSurfaceVariant));
    await _frames(tester, 6);
  });

  testWidgets('reduced motion: the sheet does not slide', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await pumpPlayerPanel(
      tester,
      shellBody: const Text('home'),
      size: const Size(390, 844),
    );
    await openNowPlaying(tester);
    await tester.ensureVisible(byQueueCard());
    await tester.pump();
    await tester.tap(byQueueCard());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    // The sheet is at its final place at once (the route animation is
    // instant too); it never slides up from the bottom.
    final top = tester.getTopLeft(find.byType(QueueRow).first).dy;
    await _frames(tester);
    expect(tester.getTopLeft(find.byType(QueueRow).first).dy, top);
  });
}
