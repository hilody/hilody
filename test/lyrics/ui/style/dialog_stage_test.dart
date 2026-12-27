import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/state/custom_cover_providers.dart';
import 'package:hilody/src/lyrics/domain/lyrics.dart';
import 'package:hilody/src/lyrics/domain/lyrics_display_prefs.dart';
import 'package:hilody/src/lyrics/domain/lyrics_style.dart';
import 'package:hilody/src/lyrics/domain/reading/lyrics_reading.dart';
import 'package:hilody/src/lyrics/state/lyric_portrait_provider.dart';
import 'package:hilody/src/lyrics/state/lyrics_scene_provider.dart';
import 'package:hilody/src/lyrics/ui/style/code_font.dart';
import 'package:hilody/src/playback/data/seek_skin_loader.dart';
import 'package:hilody/src/playback/state/seek_skin_providers.dart';
import 'package:hilody/src/playback/state/track_info_providers.dart';
import 'package:hilody/src/lyrics/state/reading/lyrics_reading_provider.dart';
import 'package:hilody/src/lyrics/ui/style/dialog_art.dart';
import 'package:hilody/src/lyrics/ui/style/dialog_box.dart';
import 'package:hilody/src/lyrics/ui/style/dialog_log_row.dart';
import 'package:hilody/src/lyrics/ui/style/dialog_skin.dart';
import 'package:hilody/src/lyrics/ui/style/dialog_skin_art.dart';
import 'package:hilody/src/lyrics/ui/style/dialog_stage.dart';
import 'package:hilody/src/lyrics/ui/style/scene_layer.dart';
import 'package:hilody/src/lyrics/ui/synced_lyrics_list.dart';
import 'package:hilody/src/lyrics/ui/synced_lyrics_view.dart';
import 'package:hilody/src/media/domain/track_art.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody/src/plugins/domain/package/lyrics_spec.dart';
import 'package:hilody/src/plugins/state/skins/installed_skin_lyrics_source.dart';
import 'package:hilody/src/playback/ui/track_cover.dart';
import 'package:hilody/src/text/domain/line_reading.dart';
import 'package:hilody/src/text/domain/romanizer.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../lyric_playback.dart';
import '../lyrics_ui_host.dart';
import '../translation/translation_ui_host.dart';

Duration _s(num seconds) => Duration(milliseconds: (seconds * 1000).round());

/// Gives [image] for every picture of a skin.
class _Loader extends SeekSkinLoader {
  _Loader([this.image]);

  ui.Image? image;

  /// The widths of the boxes pictures were asked for.
  final boxes = <double>[];

  @override
  Future<SkinImageResult> decode(
    String name,
    Uint8List bytes, {
    required double boxWidth,
    required double boxHeight,
    required double dpr,
    int frames = 1,
  }) async {
    boxes.add(boxWidth);
    return SkinImageDecoded(image!.clone());
  }
}

/// A scene that slides fast and a mark that moves.
const _moving = LyricsDialog(
  mark: (image: 'assets/mark.png', bob: null, spin: true),
  scene: [(image: 'assets/a.png', darkImage: null, drift: 8, pixelated: false)],
);

/// Forty words, one a second from [from]: more rows than the box holds.
LyricLine _long(int from) {
  final text = List.filled(40, 'abcdef').join(' ');
  return LyricLine(
    _s(from),
    text,
    words: [
      for (var i = 0; i < 40; i++)
        LyricWord(_s(from + i), _s(from + i + 1), i * 7, i * 7 + 6),
    ],
  );
}

/// Six short lines 4 s apart, a long one, a short break, a long break.
Lyrics _lyrics() => Lyrics(
  lines: [
    for (var i = 0; i < 6; i++) LyricLine(_s(i * 4), 'line $i'),
    _long(24),
    LyricLine(_s(70), 'before the break'),
    LyricLine(_s(72), ''),
    LyricLine(_s(74), 'after the break'),
    LyricLine(_s(76), ''),
    LyricLine(_s(86), 'last'),
    LyricLine(_s(90), List.filled(40, 'abcdef').join(' ')),
  ],
  synced: true,
  origin: LyricsOrigin.lrc,
);

List<Override> _singer() => [
  customCoverFileProvider.overrideWith((ref, item) => Stream.value(null)),
  trackInfoProvider.overrideWith(
    (ref, id) => Stream.value(
      const TrackInfo(
        id: TrackId(1),
        title: 'Hello',
        status: TrackAvailability.present,
        relPath: 'hello.flac',
        artist: 'Adele',
        artists: ['Adele'],
      ),
    ),
  ),
];

void main() {
  late LyricsUiHost host;
  late LyricPlayback playback;

  Future<void> open(
    WidgetTester tester, {
    int line = 3,
    LyricsAutoReturn autoReturn = LyricsAutoReturn.off,
    bool still = false,
    Size size = const Size(400, 800),
    double textScale = 1,
    Lyrics? lyrics,
    TrackId? trackId,
    List<Override> extra = const [],
    Widget Function(Widget view)? around,
    LyricsSpec? skin,
    Brightness brightness = Brightness.light,
  }) async {
    playback = LyricPlayback();
    addTearDown(playback.dispose);
    playback.playing.value = true;
    playback.report(line * 4000);
    host = LyricsUiHost(extra: [...playback.overrides, ...extra]);
    final view = SyncedLyricsView(
      style: LyricsStyle.dialog,
      skin: skin,
      lyrics: lyrics ?? _lyrics(),
      trackId: trackId,
      lineSize: 25,
      sidePadding: 24,
      viewportHeight: size.height,
      dim: LyricsDim.light,
      align: LyricsAlign.start,
      autoReturn: autoReturn,
    );
    await host.pump(
      tester,
      around?.call(view) ?? view,
      size: size,
      textScale: textScale,
      disableAnimations: still,
      brightness: brightness,
    );
    host.setLine(line);
    await settleScroll(tester);
    await settleScroll(tester);
  }

  final box = find.byKey(dialogBoxKey);
  final button = find.byKey(dialogLogButtonKey);
  bool isOpen(WidgetTester tester) => find.text('Back').evaluate().isNotEmpty;

  Finder inBox(String text) => find.descendant(
    of: find.byType(DialogBox),
    matching: find.textContaining(text, findRichText: true),
  );
  Finder inColumn(String text) => find.descendant(
    of: find.byKey(dialogColumnKey),
    matching: find.text(text),
  );

  /// The row of the log that holds [text].
  Finder logRow(String text) =>
      find.descendant(of: find.byType(DialogLogRow), matching: find.text(text));

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('the box keeps one height as lines and pages change', (
    tester,
  ) async {
    await open(tester);
    final height = tester.getSize(box).height;
    for (final (line, at) in [(5, 20000), (6, 24000), (6, 55000), (8, 72000)]) {
      playback.report(at);
      host.setLine(line);
      await settle(tester);
      expect(tester.getSize(box).height, height, reason: 'line $line at $at');
    }
  });

  testWidgets('a long line turns pages with the voice, and a tap starts it '
      'again on page one while the seek is still on its way', (tester) async {
    await open(tester, line: 6);
    String page() => tester.widget<Text>(find.byKey(dialogPageKey)).data!;
    expect(page(), startsWith('1/'));
    playback.report(60000);
    await settle(tester);
    expect(page(), isNot(startsWith('1/')));

    final gate = Completer<void>();
    host.player.seekGate = gate.future;
    await tester.tap(box);
    await tester.pump();
    expect(host.player.seekTargets, [_s(24)]);
    expect(page(), startsWith('1/'));
    gate.complete();
  });

  testWidgets('with animations off the page shows whole and still turns', (
    tester,
  ) async {
    await open(tester, line: 6, still: true);
    expect(
      find.descendant(of: box, matching: find.byType(KTextSweep)),
      findsNothing,
    );
    String page() => tester.widget<Text>(find.byKey(dialogPageKey)).data!;
    final first = page();
    // Where the second page starts, found by the reports alone.
    var turn = 25000;
    while (page() == first && turn < 70000) {
      playback.report(turn += 500);
      await tester.pump();
    }
    playback.report(turn - 800);
    await tester.pump();
    // A second report ahead of the first: the song is seen moving.
    playback.report(turn - 700);
    await tester.pump();
    expect(page(), first);
    // No report: only the clock can carry the song over the turn.
    for (var i = 0; i < 25; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(page(), isNot(first));
  });

  testWidgets('a tall line without word times grows the box, but not while '
      'the log is open', (tester) async {
    await open(tester);
    final height = tester.getSize(box).height;
    await tester.tap(button);
    await settle(tester);
    final held = tester.getSize(box).height;
    host.setLine(12);
    await settle(tester);
    expect(tester.getSize(box).height, held);
    await tester.tap(button);
    await settle(tester);
    expect(tester.getSize(box).height, greaterThan(height));
  });

  testWidgets('a short break keeps the line just sung, once', (tester) async {
    await open(tester, line: 7);
    host.setLine(8);
    await settle(tester);
    expect(inBox('before the break'), findsOneWidget);
    expect(inColumn('before the break'), findsNothing);
    host.setLine(10);
    await settle(tester);
    expect(inColumn('after the break'), findsOneWidget);
    expect(inBox('after the break'), findsNothing);
    expect(inBox('10'), findsOneWidget);
  });

  testWidgets('closed, the list is neither read nor pressed', (tester) async {
    await open(tester);
    final handle = tester.ensureSemantics();
    expect(find.bySemanticsLabel('line 4'), findsNothing);
    await tester.tapAt(const Offset(200, 200));
    await tester.pump();
    expect(host.player.seekTargets, isEmpty);
    handle.dispose();
  });

  testWidgets('the lines just sung stand in the column and seek', (
    tester,
  ) async {
    await open(tester);
    for (final text in ['line 0', 'line 1', 'line 2']) {
      expect(inColumn(text), findsOneWidget);
    }
    expect(inColumn('line 3'), findsNothing);
    await tester.tap(inColumn('line 1'));
    await tester.pump();
    expect(host.player.seekTargets, [_s(4)]);
  });

  for (final start in ['scene', 'column']) {
    testWidgets('a drag that opens the log from the $start moves a row as far '
        'as the finger', (tester) async {
      await open(tester);
      final from = start == 'column'
          ? tester.getCenter(inColumn('line 2'))
          : const Offset(200, 120);
      final row = logRow('line 3');
      final before = tester.getTopLeft(row).dy;
      final finger = await tester.startGesture(from);
      // Past the slop, then measure from where the list took the drag.
      await finger.moveBy(const Offset(0, -40));
      await tester.pump();
      final taken = tester.getTopLeft(row).dy;
      expect(taken, lessThan(before));
      for (var i = 0; i < 4; i++) {
        await finger.moveBy(const Offset(0, -15));
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.getTopLeft(row).dy, closeTo(taken - 15 * (i + 1), 0.5));
      }
      expect(isOpen(tester), isTrue);
      await finger.up();
    });
  }

  testWidgets('a wheel on the column opens the log and scrolls it', (
    tester,
  ) async {
    await open(tester);
    final row = logRow('line 3');
    final before = tester.getTopLeft(row).dy;
    final mouse = TestPointer(1, PointerDeviceKind.mouse);
    mouse.hover(tester.getCenter(inColumn('line 2')));
    await tester.sendEventToBinding(mouse.scroll(const Offset(0, 40)));
    await settle(tester);
    expect(isOpen(tester), isTrue);
    expect(tester.getTopLeft(row).dy, closeTo(before - 40, 0.5));
  });

  for (final (name, set, wait) in [
    ('off', LyricsAutoReturn.off, 5),
    ('3 s', LyricsAutoReturn.s3, 3),
  ]) {
    testWidgets('the log closes by itself after $wait s, set to $name', (
      tester,
    ) async {
      await open(tester, autoReturn: set);
      await tester.tap(button);
      await settle(tester);
      expect(isOpen(tester), isTrue);
      await tester.pump(Duration(seconds: wait));
      await settle(tester);
      expect(isOpen(tester), isFalse);
    });
  }

  testWidgets('under a screen reader the log stays open', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(accessibleNavigation: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await open(tester);
    await tester.tap(button);
    await tester.pump(const Duration(seconds: 60));
    expect(isOpen(tester), isTrue);
  });

  testWidgets('Back and Esc close the log first', (tester) async {
    await open(tester);
    await tester.tap(button);
    await settle(tester);
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(isOpen(tester), isFalse);
    expect(box, findsOneWidget);

    await tester.tap(button);
    await settle(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
    expect(isOpen(tester), isFalse);
  });

  testWidgets('the log button is 97 by 40, 10 down, and the way back stands '
      'out with its arrow', (tester) async {
    await open(tester);
    final shape = find.descendant(of: button, matching: find.byType(Material));
    expect(tester.getSize(shape), const Size(97, 40));
    expect(
      tester.getTopLeft(shape).dy -
          tester.getTopLeft(find.byType(DialogStage)).dy,
      10,
    );
    await tester.tap(button);
    await settle(tester);
    final scheme = Theme.of(tester.element(button)).colorScheme;
    expect(tester.widget<Material>(shape).color, scheme.primary);
    expect(tester.widget<Material>(shape).textStyle!.color, scheme.onPrimary);
    expect(
      find.descendant(of: button, matching: find.byIcon(KIcons.back)),
      findsOneWidget,
    );
    expect(tester.getSize(shape).height, 40);
  });

  testWidgets('a row of the log seeks to its line and closes it', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(button);
    await settle(tester);
    await tester.tap(logRow('line 2'));
    await settle(tester);
    expect(host.player.seekTargets, [_s(8)]);
    expect(isOpen(tester), isFalse);
  });

  for (final (size, share) in [
    (const Size(360, 800), .56),
    (const Size(852, 340), .7),
    (const Size(900, 600), .56),
  ]) {
    testWidgets('at 200 % in $size the box stays within its share', (
      tester,
    ) async {
      await open(tester, line: 6, size: size, textScale: 2);
      expect(tester.takeException(), isNull);
      expect(
        tester.getSize(box).height,
        lessThanOrEqualTo(size.height * share),
      );
    });
  }

  testWidgets('the box reads as one button: who, then the whole line', (
    tester,
  ) async {
    await open(tester, line: 6);
    final handle = tester.ensureSemantics();
    playback.report(25000);
    await settle(tester);
    expect(find.bySemanticsLabel(': ${_long(24).text}'), findsOneWidget);
    handle.dispose();
  });

  final scrollOfBox = find.descendant(
    of: find.byType(DialogBox),
    matching: find.byType(Scrollable),
  );

  testWidgets('typed with the clock, marked at its end, still while paused', (
    tester,
  ) async {
    await open(tester, line: 6);
    final sweep = tester.widget<KTextSweep>(
      find.descendant(of: box, matching: find.byType(KTextSweep)),
    );
    expect(sweep.position, isNotNull);
    expect(find.byKey(dialogMarkKey), findsNothing);
    playback.report(65000);
    await settle(tester);
    expect(find.byKey(dialogMarkKey), findsOneWidget);
    playback.report(30000);
    playback.playing.value = false;
    await settle(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(dialogMarkKey), findsOneWidget);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('the sung row stands at 55 % of the log above a grown box', (
    tester,
  ) async {
    await open(tester, line: 12);
    await tester.tap(button);
    await settle(tester);
    final list = tester.getRect(find.byType(SyncedLyricsList));
    final row = tester.getRect(
      find.ancestor(
        of: find.byKey(dialogLogCurrentKey),
        matching: find.byType(DialogLogRow),
      ),
    );
    expect(row.top, closeTo(list.top + .55 * (list.height - row.height), 2));
  });

  testWidgets('a row hidden behind the scene takes no press', (tester) async {
    await open(tester);
    await tester.tapAt(Offset(370, tester.getCenter(logRow('line 4')).dy));
    await tester.pump();
    expect(host.player.seekTargets, isEmpty);
  });

  testWidgets('the third line of the column is fainter and the column is '
      'not read under the log', (tester) async {
    await open(tester);
    expect(
      tester
          .widget<Opacity>(
            find
                .ancestor(
                  of: inColumn('line 0'),
                  matching: find.byType(Opacity),
                )
                .first,
          )
          .opacity,
      .55,
    );
    final handle = tester.ensureSemantics();
    expect(find.semantics.byLabel('line 2'), findsOne);
    await tester.tap(button);
    // While it still fades out.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    // The row of the log alone.
    expect(find.semantics.byLabel('line 2'), findsOne);
    handle.dispose();
  });

  testWidgets('a tall line without word times grows the box to 74 % at most', (
    tester,
  ) async {
    await open(tester, line: 12, size: const Size(400, 500));
    expect(tester.getSize(box).height, lessThanOrEqualTo(500 * .74));
    expect(tester.getSize(box).height, greaterThan(500 * .56));
  });

  testWidgets('the scene has 28 cells across the area', (tester) async {
    await open(tester);
    final scene = find.byType(DialogScene);
    final size = tester.getSize(scene);
    final cover = tester.widget<TrackCover>(
      find.descendant(of: scene, matching: find.byType(TrackCover)),
    );
    expect(cover.decodePixels, (28 * size.longestSide / size.width).round());
  });

  testWidgets('a box that fits leaves a drag alone', (tester) async {
    await open(tester);
    final position = tester.state<ScrollableState>(scrollOfBox).position;
    expect(position.physics.shouldAcceptUserOffset(position), isFalse);
  });

  for (final how in ['a drag', 'the wheel']) {
    testWidgets('$how on a box too short for its line scrolls it', (
      tester,
    ) async {
      await open(tester, line: 12, size: const Size(400, 500));
      final position = tester.state<ScrollableState>(scrollOfBox).position;
      expect(position.maxScrollExtent, greaterThan(0));
      if (how == 'a drag') {
        await tester.drag(box, const Offset(0, -100));
      } else {
        final mouse = TestPointer(1, PointerDeviceKind.mouse);
        mouse.hover(tester.getCenter(box));
        await tester.sendEventToBinding(mouse.scroll(const Offset(0, 50)));
      }
      await tester.pump();
      expect(position.pixels, greaterThan(0));
      expect(host.player.seekTargets, isEmpty);
    });
  }

  testWidgets('hover and press show on the ground of the frame', (
    tester,
  ) async {
    await open(tester);
    final ink = find.descendant(of: box, matching: find.byType(InkWell));
    final surface = Theme.of(tester.element(box)).colorScheme.onSurface;
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    // A highlight rounds its alpha to a byte.
    PaintPattern shows(double alpha) => paints
      ..something((method, arguments) {
        if (method != #drawRRect) return false;
        final color = (arguments[1] as Paint).color;
        return (color.a - alpha).abs() < .005 &&
            color.withValues(alpha: 1).toARGB32() == surface.toARGB32();
      });
    await mouse.moveTo(tester.getCenter(box));
    await settle(tester);
    expect(Material.of(tester.element(ink)), shows(.08));
    expect(Material.of(tester.element(ink)), isNot(shows(.16)));
    await mouse.moveTo(Offset.zero);
    final finger = await tester.press(box);
    // The press is told after a moment, then fades in.
    await settle(tester);
    await settle(tester);
    expect(Material.of(tester.element(ink)), shows(.16));
    await finger.up();
  });

  testWidgets('a translation in place of the line leaves the original above, '
      'both in view', (tester) async {
    await open(tester, trackId: trackOne, extra: translationOverrides());
    await turnTranslationOn(host.container, replace: true);
    final translation = List.filled(6, 'uvwxyz').join(' ');
    host.container
        .read(viewBox.notifier)
        .set(readyView({'line 3': translation}));
    await settle(tester);
    expect(
      tester.getTopLeft(inBox('line 3')).dy,
      lessThan(tester.getTopLeft(inBox(translation)).dy),
    );
    final position = tester.state<ScrollableState>(scrollOfBox).position;
    expect(position.maxScrollExtent, 0);
    final handle = tester.ensureSemantics();
    expect(find.bySemanticsLabel(': line 3, $translation'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('without a name there is no name box', (tester) async {
    await open(tester);
    expect(
      find.descendant(of: find.byType(DialogBox), matching: find.text('')),
      findsNothing,
    );
  });

  testWidgets('the name stays clear of the words at twice the text', (
    tester,
  ) async {
    await open(
      tester,
      textScale: 2,
      trackId: const TrackId(1),
      extra: _singer(),
    );
    final name = find.descendant(
      of: find.byType(DialogBox),
      matching: find.text('Adele'),
    );
    // Its whole row, not squeezed into the room of a small one.
    expect(tester.getSize(name).height, greaterThanOrEqualTo(52));
    expect(
      tester.getRect(name).bottom,
      lessThanOrEqualTo(tester.getRect(inBox('line 3')).top),
    );
  });

  for (final scale in [1.5, 2.0]) {
    testWidgets('the page number and the mark stay under the words at $scale '
        'times the text', (tester) async {
      await open(tester, line: 6, textScale: scale);
      playback.report(65000);
      await settle(tester);
      final words = tester.getRect(scrollOfBox);
      for (final key in [dialogPageKey, dialogMarkKey]) {
        expect(
          tester.getRect(find.byKey(key)).top,
          greaterThanOrEqualTo(words.bottom),
        );
      }
    });
  }

  testWidgets('the built-in mark stands 16 from the edge, the page number 40, '
      'and the name keeps the spacing of its style', (tester) async {
    await open(tester, line: 6, trackId: const TrackId(1), extra: _singer());
    playback.playing.value = false;
    await settle(tester);
    final right = tester.getRect(box).right;
    expect(right - tester.getRect(find.byKey(dialogMarkKey)).right, 16);
    expect(right - tester.getRect(find.byKey(dialogPageKey)).right, 40);
    final name = tester.widget<Text>(
      find.descendant(of: find.byType(DialogBox), matching: find.text('Adele')),
    );
    final spacing = Theme.of(tester.element(box))
        .textTheme
        .labelLarge!
        .letterSpacing;
    expect(spacing, isNot(0));
    expect(name.style!.letterSpacing, spacing);
  });

  testWidgets('grey is cut at the middle tone when hard, else stretched from '
      'the low one to the high one', (tester) async {
    const tones = (low: 30.0, mid: 60.0, high: 90.0);
    await tester.runAsync(() async {
      Future<int> grey(int of, {required bool hard}) async {
        final recorder = ui.PictureRecorder();
        Canvas(recorder).drawRect(
          const Rect.fromLTWH(0, 0, 1, 1),
          Paint()
            ..color = Color.fromARGB(255, of, of, of)
            ..colorFilter = dialogGreyFilter(tones, hard: hard),
        );
        final drawn = await recorder.endRecording().toImage(1, 1);
        final bytes = (await drawn.toByteData())!;
        drawn.dispose();
        return bytes.getUint8(0);
      }

      for (final (of, hard, stretched) in [
        (30, 0, 0),
        (50, 0, 85),
        (62, 100, 136),
        (90, 255, 255),
      ]) {
        expect(await grey(of, hard: true), closeTo(hard, 2), reason: '$of');
        expect(
          await grey(of, hard: false),
          closeTo(stretched, 2),
          reason: '$of',
        );
      }
    });
  });

  testWidgets('the box shows where the keyboard stands', (tester) async {
    await open(tester);
    expect(find.byKey(dialogFocusKey), findsNothing);
    for (var i = 0; i < 4; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      if (find.byKey(dialogFocusKey).evaluate().isNotEmpty) break;
    }
    expect(find.byKey(dialogFocusKey), findsOneWidget);
  });

  testWidgets('Tab goes through the stage before the column beside it', (
    tester,
  ) async {
    final beside = [
      for (var i = 0; i < 3; i++) FocusNode(debugLabel: 'beside $i'),
    ];
    addTearDown(() {
      for (final node in beside) {
        node.dispose();
      }
    });
    await open(
      tester,
      size: const Size(900, 800),
      around: (view) => Row(
        children: [
          SizedBox(
            width: 200,
            // One at the height of the button, of the box and of the next
            // line.
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (final node in beside)
                  TextButton(
                    focusNode: node,
                    onPressed: () {},
                    child: const Text('beside'),
                  ),
              ],
            ),
          ),
          Expanded(child: view),
        ],
      ),
    );
    Future<String> tab() async {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      if (find.byKey(dialogFocusKey).evaluate().isNotEmpty) return 'box';
      final at = FocusManager.instance.primaryFocus!;
      if (beside.contains(at)) return at.debugLabel!;
      final element = at.context! as Element;
      var name = 'other';
      element.visitAncestorElements((ancestor) {
        final key = ancestor.widget.key;
        if (key == dialogLogButtonKey) name = 'log';
        if (key == dialogNextKey) name = 'next';
        return name == 'other';
      });
      return name;
    }

    final button0 = find.descendant(of: button, matching: find.byType(Icon));
    Focus.of(tester.element(button0)).requestFocus();
    await tester.pump();
    expect(
      [await tab(), await tab(), await tab()],
      ['box', 'next', startsWith('beside')],
    );
  });

  testWidgets('a new line does not build the hidden log again', (tester) async {
    await open(tester);
    var built = 0;
    debugOnRebuildDirtyWidget = (element, _) {
      if (element.widget is DialogLogRow) built++;
    };
    addTearDown(() => debugOnRebuildDirtyWidget = null);
    host.setLine(4);
    await tester.pump();
    debugOnRebuildDirtyWidget = null;
    // The line left and the line reached.
    expect(built, lessThanOrEqualTo(2));
  });

  testWidgets('opening the log takes no focus from a text field, and gives '
      'back what it took', (tester) async {
    final field = FocusNode();
    final other = FocusNode();
    addTearDown(field.dispose);
    addTearDown(other.dispose);
    await open(
      tester,
      autoReturn: LyricsAutoReturn.s3,
      around: (view) => Column(
        children: [
          TextField(focusNode: field),
          Focus(focusNode: other, child: const SizedBox(height: 10)),
          Expanded(child: view),
        ],
      ),
      size: const Size(400, 900),
    );
    Future<void> wheel() async {
      final mouse = TestPointer(1, PointerDeviceKind.mouse);
      mouse.hover(tester.getCenter(inColumn('line 2')));
      await tester.sendEventToBinding(mouse.scroll(const Offset(0, 40)));
      await settle(tester);
      expect(isOpen(tester), isTrue);
    }

    Future<void> close() async {
      await tester.pump(const Duration(seconds: 3));
      await settle(tester);
      expect(isOpen(tester), isFalse);
    }

    field.requestFocus();
    await tester.pump();
    await wheel();
    expect(field.hasPrimaryFocus, isTrue);
    await close();
    other.requestFocus();
    await tester.pump();
    await wheel();
    expect(other.hasPrimaryFocus, isFalse);
    await close();
    expect(other.hasPrimaryFocus, isTrue);
  });

  testWidgets('closing the log gives focus back to a node of another scope', (
    tester,
  ) async {
    final other = FocusNode();
    addTearDown(other.dispose);
    await open(
      tester,
      autoReturn: LyricsAutoReturn.s3,
      around: (view) => Column(
        children: [
          Focus(focusNode: other, child: const SizedBox(height: 10)),
          Expanded(child: FocusScope(child: view)),
        ],
      ),
    );
    other.requestFocus();
    await tester.pump();
    final mouse = TestPointer(1, PointerDeviceKind.mouse);
    mouse.hover(tester.getCenter(inColumn('line 2')));
    await tester.sendEventToBinding(mouse.scroll(const Offset(0, 40)));
    await settle(tester);
    expect(other.hasPrimaryFocus, isFalse);
    await tester.pump(const Duration(seconds: 3));
    await settle(tester);
    expect(other.hasPrimaryFocus, isTrue);
  });

  testWidgets('a trackpad fling on the column carries on', (tester) async {
    await open(tester);
    final scroll = tester
        .widget<SyncedLyricsList>(find.byType(SyncedLyricsList))
        .scroll;
    final before = scroll.offset;
    final at = tester.getCenter(inColumn('line 2'));
    final pad = await tester.createGesture(kind: PointerDeviceKind.trackpad);
    await pad.panZoomStart(at);
    for (var i = 1; i <= 4; i++) {
      await pad.panZoomUpdate(
        at,
        pan: Offset(0, -20.0 * i),
        timeStamp: Duration(milliseconds: 10 * i),
      );
      await tester.pump(const Duration(milliseconds: 10));
    }
    await pad.panZoomEnd(timeStamp: const Duration(milliseconds: 41));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(scroll.offset - before, greaterThan(100));
  });

  testWidgets('a right-to-left line starts from the right in the column and '
      'the log', (tester) async {
    const arabic = 'مرحبا';
    await open(
      tester,
      line: 1,
      lyrics: Lyrics(
        lines: [
          const LyricLine(Duration.zero, arabic),
          LyricLine(_s(4), 'next'),
        ],
        synced: true,
        origin: LyricsOrigin.lrc,
      ),
    );
    for (final text in [inColumn(arabic), logRow(arabic)]) {
      expect(tester.widget<Text>(text).textDirection, TextDirection.rtl);
    }
  });

  testWidgets('a right-to-left row of the column and the next one stand at the '
      'right', (tester) async {
    const first = 'مرحبا';
    const next = 'شكرا';
    await open(
      tester,
      line: 1,
      lyrics: Lyrics(
        lines: [
          const LyricLine(Duration.zero, first),
          LyricLine(_s(4), 'line 1'),
          LyricLine(_s(8), next),
        ],
        synced: true,
        origin: LyricsOrigin.lrc,
      ),
    );
    final column = tester.getRect(find.byKey(dialogColumnKey));
    expect(tester.getRect(inColumn(first)).right, column.right - KSpace.x3);
    final row = find.descendant(
      of: find.byKey(dialogNextKey),
      matching: find.byType(RichText),
    );
    expect(
      tester.getRect(row).right,
      tester.getRect(find.byKey(dialogNextKey)).right - KSpace.x3,
    );
  });

  testWidgets('a translation that arrives reaches the log', (tester) async {
    await open(tester, trackId: trackOne, extra: translationOverrides());
    await turnTranslationOn(host.container);
    await settle(tester);
    await tester.tap(button);
    await settle(tester);
    host.container.read(viewBox.notifier).set(readyView({'line 3': 'uvw'}));
    await settle(tester);
    expect(
      find.descendant(
        of: find.byType(DialogLogRow),
        matching: find.textContaining('uvw', findRichText: true),
      ),
      findsOneWidget,
    );
  });

  testWidgets('a reading that arrives under the open log does not move the '
      'box', (tester) async {
    AsyncValue<LyricsReading?> answer = const AsyncLoading();
    await open(
      tester,
      extra: [
        lyricsReadingLangProvider.overrideWith((ref, key) => ReadingLang.ko),
        lyricsReadingProvider.overrideWith((ref, key) => answer),
      ],
    );
    final closed = tester.getSize(box).height;
    await tester.tap(button);
    await settle(tester);
    answer = AsyncData(
      LyricsReading(
        source: const InlineReadingSource(),
        language: 'ko',
        byText: {
          'line 3': LineReading(text: List.filled(20, 'uvwxyz').join(' ')),
        },
      ),
    );
    host.container.invalidate(lyricsReadingProvider);
    await settle(tester);
    // The log is built again with it, and the box stays.
    expect(
      find.descendant(
        of: find.byType(DialogLogRow),
        matching: find.textContaining('uvwxyz', findRichText: true),
      ),
      findsOneWidget,
    );
    expect(tester.getSize(box).height, closed);
    await tester.tap(button);
    await settle(tester);
    expect(tester.getSize(box).height, greaterThan(closed));
  });

  testWidgets('a reading still coming has its row already', (tester) async {
    await open(tester);
    final without = tester.getSize(box).height;
    await tester.pumpWidget(const SizedBox());
    await open(
      tester,
      extra: [
        lyricsReadingLangProvider.overrideWith((ref, key) => ReadingLang.ko),
        lyricsReadingProvider.overrideWith(
          (ref, key) => const AsyncLoading<LyricsReading?>(),
        ),
      ],
    );
    expect(tester.getSize(box).height, greaterThan(without));
  });

  testWidgets('a row with furigana is measured, however short', (tester) async {
    late DialogFit plain;
    late DialogFit annotated;
    final lines = [
      for (var i = 0; i < 45; i++) _long(i),
      const LyricLine(Duration.zero, 'ab'),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            DialogFit fit(bool Function(int)? ruby) => dialogFit(
              context,
              lines: lines,
              line: (i) => KRubyText(
                lines[i].text,
                spans: [
                  if (i == 45) const KRubySpan(start: 0, end: 2, text: 'xy'),
                ],
                style: const TextStyle(fontSize: 20),
              ),
              reading: (_) => null,
              ruby: ruby,
              translated: false,
              width: 300,
              maxHeight: 1000,
            );
            plain = fit(null);
            annotated = fit((i) => i == 45);
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    expect(annotated.height, greaterThan(plain.height));
  });

  testWidgets('short of room, added rows go before rows of words', (
    tester,
  ) async {
    late DialogFit roomy;
    late DialogFit tight;
    var measured = 0;
    final lines = [for (var i = 0; i < 10000; i++) _long(i)];
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            DialogFit fit(double maxHeight) => dialogFit(
              context,
              lines: lines,
              line: (i) {
                measured++;
                return KRubyText(
                  lines[i].text,
                  spans: const [],
                  style: const TextStyle(fontSize: 20),
                );
              },
              reading: (_) => null,
              translated: true,
              width: 300,
              maxHeight: maxHeight,
            );
            roomy = fit(1000);
            measured = 0;
            tight = fit(roomy.height - 1);
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    expect((roomy.rows, roomy.subRows), (3, 2));
    expect((tight.rows, tight.subRows), (3, 1));
    expect(measured, lessThanOrEqualTo(dialogMeasured));
  });

  testWidgets('a skin puts its ground, words and frame on the box', (
    tester,
  ) async {
    await open(
      tester,
      around: (view) => LyricsSceneScope(
        files: LyricsSceneFiles('x', (_) async => null),
        child: view,
      ),
      skin: const LyricsSpec(
        kind: LyricsSkinKind.dialog,
        dialog: LyricsDialog(
          light: (
            background: 0x102030,
            text: 0xfafafa,
            primary: null,
            secondary: null,
          ),
          frame: (
            image: 'assets/frame.png',
            darkImage: null,
            slice: 18,
            inset: 9,
            edge: DialogFrameEdge.stretch,
          ),
          scene: [
            (
              image: 'assets/a.png',
              darkImage: null,
              drift: 0,
              pixelated: false,
            ),
          ],
        ),
      ),
    );
    final painter = tester.widget<CustomPaint>(box).painter;
    expect(painter, isA<DialogFramePainter>());
    expect((painter! as DialogFramePainter).fill, const Color(0xFF102030));
    final words = tester.widget<Text>(
      find.descendant(of: box, matching: find.text('line 3')),
    );
    expect(words.style!.color, const Color(0xFFFAFAFA));
    expect(find.byType(DialogSkinScene), findsOneWidget);
    expect(find.byType(DialogScene), findsNothing);
  });

  /// Opens the lyrics with a skin of [dialog] whose pictures decode, unless
  /// [broken].
  Future<void> openSkin(
    WidgetTester tester, {
    LyricsDialog dialog = _moving,
    LyricsSkinFont font = LyricsSkinFont.sans,
    bool broken = false,
    Brightness brightness = Brightness.light,
    TrackId? trackId,
    List<Override> extra = const [],
    _Loader? loader,
    Lyrics? lyrics,
    Size size = const Size(400, 800),
    double textScale = 1,
  }) async {
    final image = (await tester.runAsync(
      () => createTestImage(width: 48, height: 52, cache: false),
    ))!;
    addTearDown(image.dispose);
    await open(
      tester,
      trackId: trackId,
      brightness: brightness,
      lyrics: lyrics,
      size: size,
      textScale: textScale,
      extra: [
        seekSkinLoaderProvider.overrideWithValue(
          (loader?..image = image) ?? _Loader(image),
        ),
        ...extra,
      ],
      around: (view) => LyricsSceneScope(
        files: LyricsSceneFiles('x', (_) async => broken ? null : Uint8List(1)),
        child: view,
      ),
      skin: LyricsSpec(kind: LyricsSkinKind.dialog, font: font, dialog: dialog),
    );
    await settle(tester);
  }

  /// Where the first tile of the scene is drawn.
  double sceneAt(WidgetTester tester) {
    final scene = find.byType(DialogSkinScene, skipOffstage: false);
    final paint = tester.widget<CustomPaint>(
      find.descendant(
        of: scene,
        matching: find.byType(CustomPaint, skipOffstage: false),
        skipOffstage: false,
      ),
    );
    final canvas = TestRecordingCanvas();
    paint.painter!.paint(canvas, const Size(400, 800));
    final tile = canvas.invocations
        .map((call) => call.invocation)
        .firstWhere((call) => call.memberName == #drawImageRect);
    return (tile.positionalArguments[2] as Rect).left;
  }

  Future<void> play(WidgetTester tester, [int frames = 10]) async {
    for (var i = 0; i < frames; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('the scene of a skin slides with the song, and stands with the '
      'log open, paused and covered', (tester) async {
    /// A second report ahead of the first: the song is seen moving.
    Future<void> moving(int ms) async {
      playback.report(ms);
      await tester.pump();
      playback.report(ms + 100);
      await tester.pump();
    }

    await openSkin(tester);
    await moving(12500);
    var at = sceneAt(tester);
    await play(tester);
    expect(sceneAt(tester), isNot(at));

    await tester.tap(button);
    await settle(tester);
    at = sceneAt(tester);
    // The song runs on under the log.
    await moving(13500);
    await play(tester);
    expect(sceneAt(tester), at);
    await tester.tap(button);
    await settle(tester);

    playback.playing.value = false;
    await settle(tester);
    at = sceneAt(tester);
    await play(tester);
    expect(sceneAt(tester), at);
    playback.playing.value = true;
    await moving(15000);
    at = sceneAt(tester);
    await play(tester);
    expect(sceneAt(tester), isNot(at));

    unawaited(
      Navigator.of(tester.element(box))
          .push(MaterialPageRoute<void>(builder: (_) => const Scaffold())),
    );
    await tester.pumpAndSettle();
    at = sceneAt(tester);
    await play(tester);
    expect(sceneAt(tester), at);
  });

  testWidgets('the scene slides under lyrics without a word time', (
    tester,
  ) async {
    await openSkin(tester, lyrics: syncedLyrics(12));
    playback.report(12500);
    await tester.pump();
    playback.report(12600);
    await tester.pump();
    final at = sceneAt(tester);
    await play(tester);
    expect(sceneAt(tester), isNot(at));
  });

  testWidgets('a sliding scene and a moving mark build nothing and repaint '
      'neither the box nor the log', (tester) async {
    await openSkin(tester);
    playback.report(12500);
    await tester.pump();
    playback.report(12600);
    await tester.pump();
    expect(
      find.descendant(
        of: find.byKey(dialogMarkKey),
        matching: find.byType(CustomPaint),
      ),
      paints..drawImageRect(),
    );
    final frame = tester.renderObject(box);
    final log = tester.renderObject(find.byType(SyncedLyricsList));
    final mark = tester.renderObject(
      find.descendant(
        of: find.byKey(dialogMarkKey),
        matching: find.byType(CustomPaint),
      ),
    );
    final scene = sceneAt(tester);
    final built = <Type>{};
    final painted = <RenderObject>{};
    debugOnRebuildDirtyWidget = (element, _) =>
        built.add(element.widget.runtimeType);
    debugOnProfilePaint = painted.add;
    try {
      await play(tester);
    } finally {
      debugOnRebuildDirtyWidget = null;
      debugOnProfilePaint = null;
    }
    expect(sceneAt(tester), isNot(scene));
    expect(
      built.intersection({
        DialogStage,
        DialogBox,
        DialogLogRow,
        SyncedLyricsList,
      }),
      isEmpty,
    );
    expect(painted, contains(mark));
    expect(painted, isNot(contains(frame)));
    expect(painted, isNot(contains(log)));
  });

  testWidgets('the scene is decoded at the size a tall area draws it', (
    tester,
  ) async {
    final loader = _Loader();
    await openSkin(tester, loader: loader);
    final display = tester.view.display;
    final grow =
        display.size.longestSide / display.devicePixelRatio / dialogTileHeight;
    expect(grow, greaterThan(1));
    expect(loader.boxes, contains(closeTo(dialogTileWidth * grow, .01)));
  });

  testWidgets('a picture of a skin that cannot be read drops the skin', (
    tester,
  ) async {
    await openSkin(tester, broken: true);
    expect(host.container.read(lyricsSceneFailuresProvider), {'x'});
  });

  testWidgets('a skin sets every row and the name in its font and size', (
    tester,
  ) async {
    await openSkin(
      tester,
      font: LyricsSkinFont.vt323,
      trackId: const TrackId(1),
      extra: [
        trackInfoProvider.overrideWith(
          (ref, id) => Stream.value(
            const TrackInfo(
              id: TrackId(1),
              title: 'Song',
              status: TrackAvailability.present,
              relPath: 'song.flac',
              artist: 'Adele',
              artists: ['Adele'],
            ),
          ),
        ),
        customCoverFileProvider.overrideWith((ref, item) => Stream.value(null)),
      ],
    );
    final family = lyricsSkinFamily(LyricsSkinFont.vt323);
    TextStyle style(Finder finder) => tester.widget<Text>(finder).style!;
    for (final (finder, size) in [
      (inColumn('line 2'), 15 * 1.3),
      (
        find.descendant(
          of: find.byType(DialogBox),
          matching: find.text('Adele'),
        ),
        14 * 1.3,
      ),
    ]) {
      expect(style(finder).fontSize, closeTo(size, .01));
      expect(style(finder).fontFamily, family);
      expect(style(finder).fontWeight, FontWeight.w400);
    }
    final next = tester.widget<Text>(
      find.descendant(
        of: find.byKey(dialogNextKey),
        matching: find.byType(Text),
      ),
    );
    final said = (next.textSpan! as TextSpan).style!;
    expect(said.fontSize, closeTo(13 * 1.3, .01));
    expect(said.fontFamily, family);

    await tester.tap(button);
    await settle(tester);
    expect(style(logRow('line 2')).fontSize, closeTo(15 * 1.3, .01));
  });

  for (final (ground, text, solid) in [
    (0x102030, 0xfafafa, .86),
    (0x747474, 0xffffff, 1.0),
  ]) {
    testWidgets('the rows over the scene are $solid solid on '
        '#${ground.toRadixString(16)}', (tester) async {
      await openSkin(
        tester,
        dialog: LyricsDialog(
          light: (
            background: ground,
            text: text,
            primary: null,
            secondary: null,
          ),
        ),
      );
      final column = tester.widget<Material>(
        find
            .ancestor(of: inColumn('line 2'), matching: find.byType(Material))
            .first,
      );
      expect(column.color!.a, closeTo(solid, .01));
      expect(
        tester.widget<Material>(find.byKey(dialogNextKey)).color!.a,
        closeTo(solid, .01),
      );
      // The oldest row of the column fades only where the scene may show.
      expect(
        find.descendant(
          of: find.byKey(dialogColumnKey),
          matching: find.byType(Opacity),
        ),
        solid < 1 ? findsOneWidget : findsNothing,
      );
    });
  }

  testWidgets('a skin with square corners squares the name, the picture and '
      'the rows, not the buttons', (tester) async {
    await openSkin(
      tester,
      trackId: const TrackId(1),
      extra: _singer(),
      dialog: const LyricsDialog(corners: DialogCorners.square),
    );
    const square = BorderRadius.all(Radius.circular(2));
    final name = find.descendant(
      of: find.byType(DialogBox),
      matching: find.text('Adele'),
    );
    expect(
      tester
          .widgetList<DecoratedBox>(
            find.ancestor(of: name, matching: find.byType(DecoratedBox)),
          )
          .map((box) => (box.decoration as BoxDecoration).borderRadius),
      contains(square),
    );
    final picture = tester.widget<DialogPortrait>(find.byType(DialogPortrait));
    expect(picture.corner, square);
    expect(
      tester.widget<Material>(find.byKey(dialogNextKey)).borderRadius,
      square,
    );
    expect(tester.widget<ButtonStyleButton>(button).style!.shape, isNull);
    final row = find.descendant(
      of: find.byKey(dialogColumnKey),
      matching: find.byType(Material),
    );
    expect(tester.widget<Material>(row.first).borderRadius, square);
    final ring = find.descendant(
      of: find.byType(DialogPortraitFrame),
      matching: find.byType(DecoratedBox),
    );
    expect(
      (tester.widget<DecoratedBox>(ring.first).decoration as BoxDecoration)
          .borderRadius,
      square,
    );
    expect(
      tester
          .widget<ClipRRect>(
            find
                .descendant(of: ring.first, matching: find.byType(ClipRRect))
                .first,
          )
          .borderRadius,
      square,
    );
  });

  testWidgets('the faces of the skins keep rows of 29 and do not cut stacked '
      'marks', (tester) async {
    const marks = 'Ỗ Ễ Ẵ Ặ ỹ ự';
    await tester.runAsync(() async {
      for (final (font, family, file) in [
        (LyricsSkinFont.vt323, 'HilodyTerm', 'VT323-Regular'),
        (LyricsSkinFont.alegreya, 'HilodyAlegreya', 'Alegreya-SemiBold'),
        (LyricsSkinFont.itim, 'HilodyItim', 'Itim-Regular'),
      ]) {
        final bytes = File('assets/fonts/$file.ttf').readAsBytesSync();
        await (FontLoader(
          family,
        )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
        final type = dialogType(font);
        final size = 20 * type.scale;
        final text = TextPainter(
          text: TextSpan(
            text: marks,
            style: TextStyle(
              fontFamily: family,
              fontSize: size,
              height: type.height,
              color: const Color(0xFF000000),
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        expect(text.height, closeTo(29, .6), reason: family);
        const top = 20.0;
        final recorder = ui.PictureRecorder();
        text.paint(Canvas(recorder), const Offset(0, top));
        final image = await recorder.endRecording().toImage(200, 70);
        final rgba = (await image.toByteData())!;
        final inked = [
          for (var y = 0; y < 70; y++)
            if (Iterable<int>.generate(200)
                .any((x) => rgba.getUint8((y * 200 + x) * 4 + 3) > 60))
              y,
        ];
        image.dispose();
        final over = (size * type.over).ceilToDouble();
        expect(inked.first, greaterThanOrEqualTo(top - over), reason: family);
        expect(inked.last, lessThan(top + text.height), reason: family);
        text.dispose();
      }
    });
  });

  testWidgets('the rows of a skin leave room over them for marks that rise', (
    tester,
  ) async {
    await openSkin(tester, font: LyricsSkinFont.vt323);
    final words = find.descendant(of: box, matching: find.text('line 3'));
    expect(tester.widget<Text>(words).style!.height, 29 / 26);
    final scroll = find.descendant(
      of: box,
      matching: find.byType(SingleChildScrollView),
    );
    final over = tester.getTopLeft(words).dy - tester.getTopLeft(scroll).dy;
    expect(over, (26 * .24).ceilToDouble());
  });

  testWidgets('a skin with a large face grows the small rows less', (
    tester,
  ) async {
    await openSkin(
      tester,
      font: LyricsSkinFont.vt323,
      trackId: trackOne,
      extra: translationOverrides(),
    );
    await turnTranslationOn(host.container);
    host.container.read(viewBox.notifier).set(readyView({'line 3': 'uvwxyz'}));
    await settle(tester);
    expect(
      tester
          .widget<Text>(
            find.descendant(
              of: find.byType(DialogBox),
              matching: find.text('uvwxyz'),
            ),
          )
          .style!
          .fontSize,
      closeTo(14 * 1.2, .01),
    );
  });

  testWidgets('colours given for the dark theme alone draw in it', (
    tester,
  ) async {
    await openSkin(
      tester,
      brightness: Brightness.dark,
      dialog: const LyricsDialog(
        dark: (
          background: 0x102030,
          text: 0xfafafa,
          primary: null,
          secondary: null,
        ),
      ),
    );
    final words = tester.widget<Text>(
      find.descendant(of: box, matching: find.text('line 3')),
    );
    expect(words.style!.color, const Color(0xFFFAFAFA));
  });

  for (final drawn in [true, false]) {
    final source = drawn ? 'a picture of the singer' : 'the cover alone';
    testWidgets('a standing portrait with $source', (tester) async {
      await openSkin(
        tester,
        trackId: const TrackId(1),
        extra: [
          ..._singer().skip(1),
          customCoverFileProvider.overrideWith(
            (ref, item) => Stream.value(drawn ? File('singer.png') : null),
          ),
        ],
        dialog: const LyricsDialog(
          portrait: (
            place: DialogPlace.stand,
            shape: DialogShape.soft,
            cells: 0,
            duotone: null,
            hard: false,
          ),
        ),
      );
      final picture = tester.widget<DialogPortrait>(
        find.byType(DialogPortrait),
      );
      expect(picture.stands, drawn);
      expect(picture.spec.shape, drawn ? DialogShape.soft : DialogShape.round);
      expect(picture.spec.place, drawn ? DialogPlace.stand : DialogPlace.above);
      // The size of a round picture above the frame.
      if (!drawn) expect(picture.side, 84);
      await tester.tap(button);
      await settle(tester);
      final fade = tester.widget<AnimatedOpacity>(
        find
            .ancestor(
              of: find.byType(DialogPortrait),
              matching: find.byType(AnimatedOpacity),
            )
            .first,
      );
      expect(fade.opacity, 0);
    });
  }

  const standing = LyricsDialog(
    portrait: (
      place: DialogPlace.stand,
      shape: DialogShape.soft,
      cells: 0,
      duotone: null,
      hard: false,
    ),
  );
  List<Override> late(Stream<File?> files) => [
    ..._singer().skip(1),
    customCoverFileProvider.overrideWith((ref, item) => files),
  ];

  for (final drawn in [true, false]) {
    final answer = drawn ? 'a picture of the singer' : 'none';
    testWidgets('a standing portrait waits for the answer, then $answer', (
      tester,
    ) async {
      final files = StreamController<File?>();
      addTearDown(files.close);
      await openSkin(
        tester,
        trackId: const TrackId(1),
        extra: late(files.stream),
        dialog: standing,
      );
      final portrait = find.byType(DialogPortrait);
      (Rect, Rect, Rect, DialogPlace) layout() => (
        tester.getRect(box),
        tester.getRect(find.byKey(dialogColumnKey)),
        tester.getRect(portrait),
        tester.widget<DialogPortrait>(portrait).spec.place,
      );
      final drawing = find.descendant(
        of: portrait,
        matching: find.byType(DialogPortraitFrame),
      );
      final waiting = layout();
      expect(waiting.$4, DialogPlace.stand);
      expect(drawing, findsNothing);

      files.add(drawn ? File('singer.png') : null);
      await settle(tester);
      expect(drawing, findsOneWidget);
      final answered = layout();
      if (drawn) {
        expect(answered, waiting);
      } else {
        expect(answered.$4, DialogPlace.above);
      }
      files.add(drawn ? File('singer.png') : null);
      await settle(tester);
      expect(layout(), answered);
    });
  }

  testWidgets('a cover that moves above the frame late takes its room from '
      'the rows of words', (tester) async {
    Future<Size> boxSize(DialogPlace place) async {
      await tester.pumpWidget(const SizedBox());
      await openSkin(
        tester,
        trackId: const TrackId(1),
        extra: late(Stream.value(null)),
        dialog: LyricsDialog(
          portrait: (
            place: place,
            shape: DialogShape.round,
            cells: 0,
            duotone: null,
            hard: false,
          ),
        ),
        size: const Size(400, 260),
      );
      return tester.getSize(box);
    }

    // A round cover above from the first frame, and one that starts standing.
    expect(await boxSize(DialogPlace.stand), await boxSize(DialogPlace.above));
  });

  testWidgets('very large text leaves no negative room over the rows', (
    tester,
  ) async {
    await openSkin(tester, font: LyricsSkinFont.vt323, textScale: 4);
    expect(tester.takeException(), isNull);
  });

  for (final place in DialogPlace.values) {
    final stays = place == DialogPlace.inside;
    testWidgets('with the log open the ${place.name} portrait '
        '${stays ? 'stays' : 'goes'}', (tester) async {
      await openSkin(
        tester,
        trackId: const TrackId(1),
        extra: _singer(),
        dialog: LyricsDialog(
          portrait: (
            place: place,
            shape: DialogShape.square,
            cells: 16,
            duotone: null,
            hard: false,
          ),
        ),
      );
      await tester.tap(button);
      await settle(tester);
      expect(isOpen(tester), isTrue);
      final fade = tester.widget<AnimatedOpacity>(
        find
            .ancestor(
              of: find.byType(DialogPortrait),
              matching: find.byType(AnimatedOpacity),
            )
            .first,
      );
      expect(fade.opacity, stays ? 1 : 0);
    });
  }

  for (final place in DialogPlace.values) {
    testWidgets('the portrait of a skin stands ${place.name}', (tester) async {
      const tones = (low: 30.0, mid: 60.0, high: 90.0);
      await openSkin(
        tester,
        trackId: const TrackId(1),
        extra: [
          trackInfoProvider.overrideWith((ref, id) => Stream.value(null)),
          portraitTonesProvider.overrideWith((ref, id) async => tones),
          // Only a picture of the singer stands.
          lyricPortraitProvider.overrideWith(
            (ref, id) => (
              artist: File('singer.png'),
              cover: TrackArt.ofOrNone(null),
              searching: false,
            ),
          ),
        ],
        dialog: LyricsDialog(
          frame: const (
            image: 'assets/frame.png',
            darkImage: null,
            slice: 30,
            inset: 9,
            edge: DialogFrameEdge.stretch,
          ),
          portrait: (
            place: place,
            shape: DialogShape.arch,
            cells: 16,
            duotone: (0x102030, 0xf0f0f0),
            hard: true,
          ),
        ),
      );
      // A frame 30 dp thick: the words, the mark and the page stand further in.
      final painter =
          tester.widget<CustomPaint>(box).painter! as DialogFramePainter;
      expect(painter.words.left, 22.5);
      expect(painter.words.top, 22.5);
      final mark = tester.getRect(find.byKey(dialogMarkKey));
      expect(tester.getRect(box).bottom - mark.bottom, 15);
      expect(tester.getRect(box).right - mark.right, 22.5);
      final portrait = find.byType(DialogPortrait);
      final shown = tester.widget<DialogPortrait>(portrait);
      expect(shown.stands, place == DialogPlace.stand);
      final picture = tester.getRect(portrait);
      final top = tester.getRect(box).top;
      switch (place) {
        case DialogPlace.inside:
          // Past the frame of the skin, the words beside it.
          expect(picture.top, greaterThanOrEqualTo(top + 22));
          expect(
            tester
                .getRect(
                  find.descendant(of: box, matching: find.text('line 3')),
                )
                .left,
            greaterThan(picture.right),
          );
        case DialogPlace.above:
          expect(picture.top, lessThan(top));
          expect(picture.height, picture.width + 12);
        case DialogPlace.stand:
          expect(picture.top, lessThan(top));
          // Nothing of the picture reaches the edge of the fade.
          final drawn = tester.getRect(
            find
                .descendant(of: portrait, matching: find.byType(ColorFiltered))
                .first,
          );
          expect(drawn, picture.deflate(1));
          // The fade is over before it reaches any side.
          final mask = tester.widget<ShaderMask>(
            find.descendant(of: portrait, matching: find.byType(ShaderMask)),
          );
          await tester.runAsync(() async {
            final area = Offset.zero & picture.size;
            final recorder = ui.PictureRecorder();
            Canvas(recorder)
                .drawRect(area, Paint()..shader = mask.shaderCallback(area));
            final drawn = await recorder.endRecording().toImage(
              area.width.toInt(),
              area.height.toInt(),
            );
            final bytes = (await drawn.toByteData())!;
            int alpha(int x, int y) =>
                bytes.getUint8((y * drawn.width + x) * 4 + 3);
            final (wide, high) = (drawn.width, drawn.height);
            expect(alpha(0, (high * .56).round()), lessThan(8));
            expect(alpha(wide - 1, (high * .56).round()), lessThan(8));
            expect(alpha(wide ~/ 2, 0), lessThan(8));
            expect(alpha(wide ~/ 2, high ~/ 2), 255);
            drawn.dispose();
          });
      }
      expect(
        tester
            .widgetList<ColorFiltered>(
              find.descendant(
                of: portrait,
                matching: find.byType(ColorFiltered),
              ),
            )
            .map((filtered) => filtered.colorFilter),
        contains(dialogGreyFilter(tones, hard: true)),
      );
    });
  }

  for (final (name, text) in [
    ('two rows', 'and every radio we pass tonight is playing songs'),
    ('one row', 'say my name'),
  ]) {
    testWidgets('a picture inside the frame has even room in a song of $name', (
      tester,
    ) async {
      await tester.runAsync(() async {
        final bytes = File('assets/fonts/VT323-Regular.ttf').readAsBytesSync();
        await (FontLoader(
          'HilodyTerm',
        )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
      });
      await openSkin(
        tester,
        font: LyricsSkinFont.vt323,
        trackId: const TrackId(1),
        extra: _singer(),
        lyrics: Lyrics(
          lines: [for (var i = 0; i < 6; i++) LyricLine(_s(i * 4), text)],
          synced: true,
          origin: LyricsOrigin.lrc,
        ),
        dialog: const LyricsDialog(
          frame: (
            image: 'assets/frame.png',
            darkImage: null,
            slice: 18,
            inset: 9,
            edge: DialogFrameEdge.stretch,
          ),
          portrait: (
            place: DialogPlace.inside,
            shape: DialogShape.square,
            cells: 16,
            duotone: null,
            hard: false,
          ),
        ),
      );
      final frame = tester.getRect(box);
      final picture = tester.getRect(find.byType(DialogPortrait));
      expect(picture.top - frame.top, 20);
      expect(frame.bottom - picture.bottom, 20);
      // The mockup's margins around the picture: 20 + 72 + 20.
      expect(frame.height, 112);
    });
  }
}
