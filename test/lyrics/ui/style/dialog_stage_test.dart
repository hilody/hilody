import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/lyrics.dart';
import 'package:hilody/src/lyrics/domain/lyrics_display_prefs.dart';
import 'package:hilody/src/lyrics/domain/lyrics_style.dart';
import 'package:hilody/src/lyrics/ui/style/dialog_box.dart';
import 'package:hilody/src/lyrics/ui/style/dialog_log_row.dart';
import 'package:hilody/src/lyrics/ui/style/dialog_stage.dart';
import 'package:hilody/src/lyrics/ui/synced_lyrics_view.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../lyric_playback.dart';
import '../lyrics_ui_host.dart';

Duration _s(num seconds) => Duration(milliseconds: (seconds * 1000).round());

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
  }) async {
    playback = LyricPlayback();
    addTearDown(playback.dispose);
    playback.playing.value = true;
    playback.report(line * 4000);
    host = LyricsUiHost(extra: playback.overrides);
    await host.pump(
      tester,
      SyncedLyricsView(
        style: LyricsStyle.dialog,
        lyrics: _lyrics(),
        lineSize: 25,
        sidePadding: 24,
        viewportHeight: size.height,
        dim: LyricsDim.light,
        align: LyricsAlign.start,
        autoReturn: autoReturn,
      ),
      size: size,
      textScale: textScale,
      disableAnimations: still,
    );
    host.setLine(line);
    await settleScroll(tester);
    await settleScroll(tester);
  }

  final box = find.byKey(dialogBoxKey);
  final button = find.byKey(dialogLogButtonKey);
  bool isOpen(WidgetTester tester) =>
      find.text('Back to the sung line').evaluate().isNotEmpty;

  Finder inBox(String text) => find.descendant(
    of: find.byType(DialogBox),
    matching: find.textContaining(text, findRichText: true),
  );
  Finder inColumn(String text) => find.descendant(
    of: find.byKey(dialogColumnKey),
    matching: find.text(text),
  );

  /// The row of the log that holds [text].
  Finder logRow(String text) => find.descendant(
    of: find.byType(DialogLogRow),
    matching: find.text(text),
  );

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
    expect(
      find.bySemanticsLabel(': ${_long(24).text}'),
      findsOneWidget,
    );
    handle.dispose();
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
}
