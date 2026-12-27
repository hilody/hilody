import 'dart:math' as math;
import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/lyrics.dart';
import 'package:hilody/src/lyrics/domain/lyrics_intro_gap.dart';
import 'package:hilody/src/lyrics/domain/lyrics_style.dart';
import 'package:hilody/src/lyrics/ui/lyric_sweep.dart';
import 'package:hilody/src/lyrics/ui/lyrics_gap_mark.dart';
import 'package:hilody/src/lyrics/domain/lyrics_display_prefs.dart';
import 'package:hilody/src/lyrics/ui/lyrics_line.dart';
import 'package:hilody/src/lyrics/ui/style/code_row.dart';
import 'package:hilody/src/lyrics/ui/synced_lyrics_scroll.dart';
import 'package:hilody/src/lyrics/ui/synced_lyrics_view.dart';
import 'package:hilody/src/playback/domain/playback_views.dart';
import 'package:hilody/src/playback/state/playback_position_provider.dart';
import 'package:hilody/src/playback/state/track_info_providers.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'lyric_playback.dart';
import 'lyrics_ui_host.dart';
import '../support/viet_code_skin.dart';

import 'package:hilody/src/plugins/domain/package/lyrics_spec.dart';

const _label = 'Back to current line';
final _back = find.byType(IconButton);
final _arrow = find.descendant(of: _back, matching: find.byType(Icon));
final _list = find.byType(Scrollable);

Widget _view(
  Lyrics lyrics, {
  double height = 800,
  LyricsAutoReturn autoReturn = LyricsAutoReturn.off,
  LyricsAlign align = LyricsAlign.start,
  LyricsDim dim = LyricsDim.light,
  double size = 25,
  LyricsStyle style = LyricsStyle.list,
  LyricsSpec? skin,
  double unsung = lyricUnsung,
}) => SyncedLyricsView(
  style: style,
  skin: skin,
  unsung: unsung,
  lyrics: lyrics,
  lineSize: size,
  sidePadding: 24,
  column: 400,
  viewportHeight: height,
  dim: dim,
  align: align,
  autoReturn: autoReturn,
);

double _offset(WidgetTester tester) =>
    tester.state<ScrollableState>(find.byType(Scrollable)).position.pixels;

Future<void> _dragLyrics(WidgetTester tester) async {
  await tester.drag(_list, const Offset(0, -150));
  await tester.pump();
}

/// Two lines sung word by word around one that is not.
Lyrics _wordLyrics({String first = 'one two'}) => Lyrics(
  lines: [
    LyricLine(
      Duration.zero,
      first,
      words: [
        const LyricWord(Duration.zero, Duration(seconds: 2), 0, 3),
        LyricWord(
          const Duration(seconds: 2),
          const Duration(seconds: 4),
          4,
          first.length,
        ),
      ],
    ),
    const LyricLine(Duration(seconds: 4), 'plain line'),
  ],
  synced: true,
  origin: LyricsOrigin.lrc,
);

/// Three lines, 10 s apart, whose first word starts a second into the line.
Lyrics _timedLyrics() => Lyrics(
  lines: [
    for (var i = 0; i < 3; i++)
      LyricLine(
        Duration(seconds: i * 10),
        'line $i',
        words: [
          LyricWord(
            Duration(seconds: i * 10 + 1),
            Duration(seconds: i * 10 + 2),
            0,
            4,
          ),
          LyricWord(
            Duration(seconds: i * 10 + 2),
            Duration(seconds: i * 10 + 3),
            5,
            6,
          ),
        ],
      ),
  ],
  synced: true,
  origin: LyricsOrigin.lrc,
);

void main() {
  late LyricsUiHost host;

  group('the code style keeps a line taller than the area in view', () {
    const height = 400.0;
    late LyricPlayback playback;

    /// Sixty words a second apart, from 1 s, between two short lines.
    Lyrics tall({required bool timed, int after = 1}) {
      final text = List.filled(60, 'abcd').join(' ');
      return Lyrics(
        lines: [
          const LyricLine(Duration.zero, 'before'),
          LyricLine(
            const Duration(seconds: 1),
            text,
            words: [
              if (timed)
                for (var i = 0; i < 60; i++)
                  LyricWord(
                    Duration(seconds: 1 + i),
                    Duration(seconds: 2 + i),
                    i * 5,
                    i * 5 + 4,
                  ),
            ],
          ),
          for (var i = 0; i < after; i++)
            LyricLine(Duration(seconds: 61 + i), 'after'),
        ],
        synced: true,
        origin: LyricsOrigin.lrc,
      );
    }

    Future<void> open(
      WidgetTester tester, {
      required bool timed,
      int after = 1,
    }) async {
      playback = LyricPlayback();
      addTearDown(playback.dispose);
      playback.playing.value = true;
      playback.report(1000);
      host = LyricsUiHost(
        extra: [
          ...playback.overrides,
          trackInfoProvider.overrideWith((ref, id) => Stream.value(null)),
        ],
      );
      await host.pump(
        tester,
        _view(
          tall(timed: timed, after: after),
          height: height,
          skin: vietCodeSkin,
        ),
        size: const Size(400, height),
      );
      host.setLine(1);
      await settleScroll(tester);
      await settleScroll(tester);
    }

    Finder words() => find.textContaining('abcd', findRichText: true);

    /// The middle of word [i] on screen.
    double wordAt(WidgetTester tester, int i) {
      final paragraph = tester.renderObject<RenderParagraph>(words());
      final box = paragraph
          .getBoxesForSelection(
            TextSelection(baseOffset: i * 5, extentOffset: i * 5 + 4),
          )
          .first;
      return paragraph.localToGlobal(box.toRect().center).dy;
    }

    testWidgets('the row of the caret is followed, off both edges', (
      tester,
    ) async {
      await open(tester, timed: true);
      for (final word in [0, 30, 59]) {
        playback.report(1500 + word * 1000);
        await settleScroll(tester);
        await settleScroll(tester);
        expect(
          wordAt(tester, word),
          inInclusiveRange(height * 0.12, height * 0.88),
          reason: 'word $word',
        );
      }
      // The user reads on their own: nothing moves under them.
      await _dragLyrics(tester);
      await tester.pump(const Duration(seconds: 1));
      final at = _offset(tester);
      playback.report(1500);
      await settleScroll(tester);
      expect(_offset(tester), at);
    });

    testWidgets('the caret moving to another row moves nothing while the user '
        'reads', (tester) async {
      await open(tester, timed: true, after: 40);
      playback.report(1500);
      await settleScroll(tester);
      await settleScroll(tester);
      // The line stays in view, so its caret is still drawn and tells.
      await _dragLyrics(tester);
      await tester.pump(const Duration(seconds: 1));
      final at = _offset(tester);
      for (final word in [12, 24]) {
        playback.report(1500 + word * 1000);
        await settleScroll(tester);
        await settleScroll(tester);
        expect(_offset(tester), at, reason: 'word $word');
      }
    });

    testWidgets('a line without word times stands at the top of the area', (
      tester,
    ) async {
      await open(tester, timed: false);
      double top() => tester.getTopLeft(find.byType(CodeRow).at(1)).dy;
      expect(top(), closeTo(height * 0.12, 0.5));
      final at = _offset(tester);
      playback.report(30000);
      await settleScroll(tester);
      expect(_offset(tester), at);
    });

    testWidgets('the back button glides straight to the row of the caret', (
      tester,
    ) async {
      await open(tester, timed: true, after: 40);
      playback.report(31500);
      await settleScroll(tester);
      await settleScroll(tester);
      final kept = _offset(tester);
      // Far enough that the sung line is built anew.
      await tester.drag(_list, const Offset(0, -2000));
      await tester.pump();
      expect(words(), findsNothing);
      await tester.tap(_back);
      final seen = <double>[];
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 25));
        seen.add(_offset(tester));
      }
      expect(seen.last, closeTo(kept, 1));
      expect(seen.reduce(math.min), greaterThan(kept - 1), reason: '$seen');
    });

    testWidgets('a line that fits stands at 46 %', (tester) async {
      await open(tester, timed: true);
      host.setLine(2);
      await settleScroll(tester);
      await settleScroll(tester);
      expect(
        tester.getTopLeft(find.byType(CodeRow).last).dy,
        closeTo(height * 0.46, 0.5),
      );
    });
  });

  group('a seek shows nothing that is not sung', () {
    late LyricPlayback playback;

    Finder sweepOf(String text) =>
        find.ancestor(of: find.text(text), matching: find.byType(KTextSweep));

    Duration clockOf(WidgetTester tester, String text) =>
        tester.widget<KTextSweep>(sweepOf(text)).position!.value;

    /// How many pixels of the line's text can be seen.
    Future<int> ink(WidgetTester tester, String text) async {
      final render = tester.renderObject<RenderBox>(sweepOf(text));
      final layer = render.debugLayer! as OffsetLayer;
      final data = await tester.runAsync(() async {
        final image = await layer.toImage(Offset.zero & render.size);
        final bytes = await image.toByteData();
        image.dispose();
        return bytes!;
      });
      var seen = 0;
      for (var i = 3; i < data!.lengthInBytes; i += 4) {
        if (data.getUint8(i) > 0) seen++;
      }
      return seen;
    }

    /// Playing the last line, at 21.5 s.
    Future<void> open(WidgetTester tester) async {
      playback = LyricPlayback();
      addTearDown(playback.dispose);
      playback.playing.value = true;
      playback.report(21500);
      host = LyricsUiHost(extra: playback.overrides);
      await host.pump(tester, _view(_timedLyrics(), unsung: 0));
      host.setLine(2);
      await settleScroll(tester);
      playback.report(21500);
      await tester.pump();
    }

    /// [ms] of frames, each with nothing of [text] to be seen.
    Future<void> staysHidden(
      WidgetTester tester,
      String text, [
      int ms = 300,
    ]) async {
      for (var at = 0; at <= ms; at += 30) {
        expect(await ink(tester, text), 0, reason: 'after $at ms');
        await tester.pump(const Duration(milliseconds: 30));
      }
    }

    testWidgets('pressing a sung line, the seek done at once', (tester) async {
      await open(tester);
      expect(await ink(tester, 'line 0'), greaterThan(0));
      await tester.tap(find.text('line 0'));
      playback.report(0);
      await tester.pump();
      await staysHidden(tester, 'line 0');
    });

    testWidgets('a seek back that takes long, with a report of before it', (
      tester,
    ) async {
      await open(tester);
      final seek = Completer<void>();
      host.player.seekGate = seek.future;
      await tester.tap(find.text('line 0'));
      await tester.pump();
      await staysHidden(tester, 'line 0', 240);
      playback.report(21700);
      await tester.pump();
      await staysHidden(tester, 'line 0', 240);
      expect(clockOf(tester, 'line 0'), Duration.zero);
      seek.complete();
      playback.report(0);
      await tester.pump();
      await staysHidden(tester, 'line 0', 90);
      expect(clockOf(tester, 'line 0'), Duration.zero);
      // The song is seen moving: the clock runs again.
      playback.report(200);
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        clockOf(tester, 'line 0'),
        greaterThan(const Duration(milliseconds: 200)),
      );
    });

    for (final (name, seekable) in [
      ('fails', true),
      ('finds the file being opened', false),
    ]) {
      testWidgets('a seek that $name gives back the line and clock', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        await open(tester);
        final seek = Completer<void>();
        host.player.seekGate = seek.future;
        await tester.tap(find.text('line 0'));
        await tester.pump();
        playback.position.value = PlaybackPosition(
          entryId: 1,
          position: const Duration(milliseconds: 21600),
          seekable: seekable,
        );
        await tester.pump();
        seekable ? seek.completeError(StateError('gone')) : seek.complete();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(isSelectedLine(tester, find.text('line 2')), isTrue);
        expect(isSelectedLine(tester, find.text('line 0')), isFalse);
        expect(
          clockOf(tester, 'line 2'),
          greaterThan(const Duration(milliseconds: 21600)),
        );
        handle.dispose();
      });
    }

    testWidgets('the end of an earlier seek does not release the clock', (
      tester,
    ) async {
      await open(tester);
      final first = Completer<void>();
      host.player.seekGate = first.future;
      await tester.tap(find.text('line 1'));
      await settleScroll(tester);
      final second = Completer<void>();
      host.player.seekGate = second.future;
      await tester.tap(find.text('line 0'));
      await tester.pump();
      first.complete();
      await tester.pump();
      playback.report(21700);
      await tester.pump();
      await staysHidden(tester, 'line 0', 90);
      expect(clockOf(tester, 'line 0'), Duration.zero);
      second.complete();
      await tester.pump();
    });

    testWidgets('an earlier seek that fails leaves the newer line', (
      tester,
    ) async {
      await open(tester);
      final first = Completer<void>();
      host.player.seekGate = first.future;
      await tester.tap(find.text('line 1'));
      await settleScroll(tester);
      final second = Completer<void>();
      host.player.seekGate = second.future;
      await tester.tap(find.text('line 0'));
      await tester.pump();
      first.completeError(StateError('no seek'));
      await tester.pump();
      await staysHidden(tester, 'line 0', 90);
      second.complete();
      await tester.pump();
    });

    testWidgets('a seek of the seek bar into a sung line', (tester) async {
      await open(tester);
      final whole = await ink(tester, 'line 0');
      // The line and the clock take the same report.
      host.setLine(0);
      playback.report(2000);
      await tester.pump();
      final sung = await ink(tester, 'line 0');
      expect(sung, inExclusiveRange(0, whole));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 30));
        expect(await ink(tester, 'line 0'), sung, reason: 'frame $i');
      }
    });
  });

  group('word by word', () {
    late LyricPlayback playback;

    Future<void> openWords(
      WidgetTester tester, {
      Lyrics? lyrics,
      bool disableAnimations = false,
    }) async {
      playback = LyricPlayback();
      addTearDown(playback.dispose);
      playback.playing.value = true;
      playback.report(500);
      host = LyricsUiHost(extra: playback.overrides);
      await host.pump(
        tester,
        _view(lyrics ?? _wordLyrics()),
        disableAnimations: disableAnimations,
      );
      await settleScroll(tester);
    }

    Finder sweepOf(String text) =>
        find.ancestor(of: find.text(text), matching: find.byType(KTextSweep));

    testWidgets('a line with word times is wrapped before it is sung', (
      tester,
    ) async {
      await openWords(tester);
      final line = find.ancestor(
        of: find.text('one two'),
        matching: find.byType(LyricsLine),
      );
      final before = tester.getSize(line);
      expect(tester.widget<KTextSweep>(sweepOf('one two')).position, isNull);
      expect(sweepOf('plain line'), findsNothing);
      host.setLine(0);
      await tester.pump();
      await tester.pump(KMotion.lyricStep * 2);
      expect(tester.getSize(line), before);
      expect(tester.widget<KTextSweep>(sweepOf('one two')).position, isNotNull);
    });

    testWidgets('a covered view runs no clock', (tester) async {
      playback = LyricPlayback();
      addTearDown(playback.dispose);
      playback.playing.value = true;
      playback.report(500);
      host = LyricsUiHost(extra: playback.overrides);
      final ticking = ValueNotifier(true);
      addTearDown(ticking.dispose);
      await host.pump(
        tester,
        ValueListenableBuilder(
          valueListenable: ticking,
          builder: (_, enabled, child) =>
              TickerMode(enabled: enabled, child: child!),
          child: _view(_wordLyrics()),
        ),
      );
      host.setLine(0);
      await settleScroll(tester);
      final position = tester.widget<KTextSweep>(sweepOf('one two')).position!;
      Future<Duration> moved() async {
        final from = position.value;
        await tester.pump(const Duration(milliseconds: 100));
        return position.value - from;
      }

      expect(await moved(), greaterThan(Duration.zero));
      ticking.value = false;
      await tester.pump();
      expect(await moved(), Duration.zero);
      ticking.value = true;
      await tester.pump();
      expect(await moved(), greaterThan(Duration.zero));
    });

    testWidgets('a covered view waits, then stands on the sung line without '
        'a glide', (tester) async {
      host = LyricsUiHost();
      final ticking = ValueNotifier(true);
      addTearDown(ticking.dispose);
      await host.pump(
        tester,
        ValueListenableBuilder(
          valueListenable: ticking,
          builder: (_, enabled, child) =>
              TickerMode(enabled: enabled, child: child!),
          child: _view(syncedLyrics(40)),
        ),
      );
      host.setLine(0);
      await settleScroll(tester);
      final before = _offset(tester);
      ticking.value = false;
      await tester.pump();
      host.setLine(8);
      await tester.pump(KMotion.lyricStep * 2);
      expect(_offset(tester), before);
      ticking.value = true;
      await tester.pump();
      await tester.pump();
      final there = _offset(tester);
      expect(there, greaterThan(before));
      await settleScroll(tester);
      expect(_offset(tester), there);
    });

    testWidgets('frames of a sweep rebuild no line', (tester) async {
      await openWords(tester);
      host.setLine(0);
      await settleScroll(tester);
      // Settling took more than the second the clock runs on unreported.
      playback.report(1500);
      await tester.pump();
      final position = tester.widget<KTextSweep>(sweepOf('one two')).position!;
      final from = position.value;
      var rebuilds = 0;
      debugOnRebuildDirtyWidget = (element, _) {
        if (element.widget is LyricsLine) rebuilds++;
      };
      addTearDown(() => debugOnRebuildDirtyWidget = null);
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      debugOnRebuildDirtyWidget = null;
      expect(position.value, greaterThan(from));
      expect(rebuilds, 0);
    });

    testWidgets('a line without words stops the clock', (tester) async {
      await openWords(tester);
      host.setLine(0);
      await settleScroll(tester);
      // Settling took more than the second the clock runs on unreported.
      playback.report(1500);
      await tester.pump();
      final position = tester.widget<KTextSweep>(sweepOf('one two')).position!;
      var from = position.value;
      await tester.pump(const Duration(milliseconds: 100));
      expect(position.value, greaterThan(from));
      host.setLine(1);
      await tester.pumpAndSettle();
      from = position.value;
      await tester.pump(const Duration(milliseconds: 100));
      expect(position.value, from);
    });

    testWidgets('reduced motion sweeps nothing', (tester) async {
      await openWords(tester, disableAnimations: true);
      host.setLine(0);
      await tester.pumpAndSettle();
      expect(find.byType(KTextSweep), findsNothing);
      expect(tester.binding.transientCallbackCount, 0);
    });

    testWidgets('a right to left line keeps its side', (tester) async {
      const text = 'مرحبا hello';
      await openWords(tester, lyrics: _wordLyrics(first: text));
      final shown = tester.widget<Text>(find.text(text));
      expect(shown.textDirection, TextDirection.rtl);
      expect(shown.textAlign, TextAlign.end);
    });
  });

  Future<void> open(
    WidgetTester tester,
    Lyrics lyrics, {
    int line = 4,
    LyricsAutoReturn autoReturn = LyricsAutoReturn.off,
    bool disableAnimations = false,
    double textScale = 1,
    Brightness brightness = Brightness.light,
  }) async {
    host = LyricsUiHost(line: line);
    await host.pump(
      tester,
      _view(lyrics, autoReturn: autoReturn),
      disableAnimations: disableAnimations,
      textScale: textScale,
      brightness: brightness,
    );
    await settleScroll(tester);
  }

  testWidgets('changing font size keeps the current line at its anchor', (
    tester,
  ) async {
    final lyrics = syncedLyrics(80);
    host = LyricsUiHost(line: 30);
    await host.pump(tester, _view(lyrics, size: 20));
    await settleScroll(tester);
    await host.pump(tester, _view(lyrics, size: 28));
    final line = find.ancestor(
      of: find.text('Line 30'),
      matching: find.byType(LyricsLine),
    );
    for (final elapsed in [
      Duration.zero,
      const Duration(milliseconds: 100),
      const Duration(milliseconds: 300),
    ]) {
      await tester.pump(elapsed);
      final rect = tester.getRect(line);
      expect(rect.top + .4 * rect.height, closeTo(800 * .4, 1));
    }
  });

  testWidgets('the current line is the selected one and sits at the anchor', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await open(tester, syncedLyrics(50));
    expect(isSelectedLine(tester, find.text('Line 4')), isTrue);
    expect(isSelectedLine(tester, find.text('Line 5')), isFalse);
    final y = tester.getCenter(find.text('Line 4')).dy;
    expect(y, closeTo(800 * 0.4, 40));
    handle.dispose();
  });

  testWidgets('the glide and line style finish on the same frame', (
    tester,
  ) async {
    await open(tester, syncedLyrics(60), line: 20);
    Color color() =>
        DefaultTextStyle.of(tester.element(find.text('Line 21'))).style.color!;
    final start = _offset(tester);
    final idle = color();
    host.setLine(21);
    await tester.pump();
    await tester.pump(KMotion.lyricStep ~/ 2);
    final middle = _offset(tester);
    final midColor = color();
    expect(middle, greaterThan(start));
    expect(midColor, isNot(idle));
    await tester.pump(KMotion.lyricStep ~/ 2);
    final end = _offset(tester);
    final active = color();
    expect(end, greaterThan(middle));
    expect(midColor, isNot(active));
    expect(
      (middle - start) / (end - start),
      closeTo(KMotion.lyricStepCurve.transform(.5), .001),
    );
    final rect = tester.getRect(
      find.ancestor(
        of: find.text('Line 21'),
        matching: find.byType(LyricsLine),
      ),
    );
    expect(rect.top + .4 * rect.height, closeTo(320, .001));
    expect(active, Theme.of(tester.element(_list)).colorScheme.onSurface);
    expect(
      (midColor.a - idle.a) / (active.a - idle.a),
      closeTo(KMotion.lyricStepCurve.transform(.5), .001),
    );
    // Flutter marks its interpolation done only when elapsed > duration.
    // The final values above must already be painted at exactly one step.
    await tester.pump(const Duration(microseconds: 1));
    expect(
      tester.state<ScrollableState>(_list).position.isScrollingNotifier.value,
      isFalse,
    );
    await tester.pump(KMotion.lyricStep);
    expect(color(), active);
    expect(_offset(tester), end);
  });

  testWidgets('a line change rebuilds exactly two lines, a repeat none', (
    tester,
  ) async {
    await open(tester, syncedLyrics(50));
    var rebuilds = 0;
    // Only rebuilds of lines that existed before count: the glide may bring
    // a new line into the list's cache area, which is a first build.
    final existing = find
        .byType(LyricsLine, skipOffstage: false)
        .evaluate()
        .toSet();
    debugOnRebuildDirtyWidget = (element, _) {
      if (element.widget is LyricsLine && existing.contains(element)) {
        rebuilds++;
      }
    };
    addTearDown(() => debugOnRebuildDirtyWidget = null);
    host.setLine(5);
    await settleScroll(tester);
    expect(rebuilds, 2);
    rebuilds = 0;
    host.setLine(5);
    await settleScroll(tester);
    expect(rebuilds, 0);
  });

  testWidgets('pressing a line seeks to it and makes it current at once', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await open(tester, syncedLyrics(50));
    await tester.tap(find.text('Line 7'));
    await tester.pump();
    expect(host.player.seekTargets, [const Duration(seconds: 28)]);
    expect(isSelectedLine(tester, find.text('Line 7')), isTrue);
    expect(isSelectedLine(tester, find.text('Line 4')), isFalse);
    handle.dispose();
  });

  testWidgets('pressing a line does nothing while the file is not open', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    host = LyricsUiHost(
      line: 4,
      extra: [
        playbackPositionProvider.overrideWith(
          (ref) => Stream.value(
            const PlaybackPosition(
              entryId: 1,
              position: Duration.zero,
              seekable: false,
            ),
          ),
        ),
      ],
    );
    await host.pump(tester, _view(syncedLyrics(50)));
    await settleScroll(tester);
    await tester.tap(find.text('Line 7'));
    await tester.pump();
    expect(host.player.seekTargets, isEmpty);
    expect(isSelectedLine(tester, find.text('Line 7')), isFalse);
    expect(isSelectedLine(tester, find.text('Line 4')), isTrue);
    handle.dispose();
  });

  testWidgets('a drag stops auto-scroll and shows the back button', (
    tester,
  ) async {
    await open(tester, syncedLyrics(50));
    expect(_back, findsNothing);
    await _dragLyrics(tester);
    expect(_back, findsOneWidget);
    final before = _offset(tester);
    host.setLine(10);
    await settleScroll(tester);
    expect(_offset(tester), before);
  });

  testWidgets('the mouse wheel does the same', (tester) async {
    await open(tester, syncedLyrics(50));
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(pointer.hover(tester.getCenter(_list)));
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, 120)));
    await tester.pump();
    expect(_back, findsOneWidget);
  });

  testWidgets('the button is icon only, labelled, at the bottom right', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await open(tester, syncedLyrics(50));
    await _dragLyrics(tester);
    expect(find.text(_label), findsNothing);
    expect(find.byTooltip(_label), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    final area = tester.getRect(find.byType(SyncedLyricsView));
    final button = tester.getRect(find.byType(IconButton));
    expect(button.size, const Size.square(48));
    expect(area.right - button.right, closeTo(16, 0.5));
    expect(area.bottom - button.bottom, closeTo(16, 0.5));
    handle.dispose();
  });

  testWidgets('the arrow points to the current line and flips with scroll', (
    tester,
  ) async {
    await open(tester, syncedLyrics(50));
    IconData arrow() => tester.widgetList<Icon>(_arrow).last.icon!;
    // Content dragged up: the current line is now above the anchor.
    await _dragLyrics(tester);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(arrow(), KIcons.arrowUp);
    // Dragged back down past where it was: the line is below.
    await tester.drag(_list, const Offset(0, 400));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(arrow(), KIcons.arrowDown);
    expect(tester.widgetList(_arrow), hasLength(1));
  });

  testWidgets('the back button brings the line back and goes away', (
    tester,
  ) async {
    await open(tester, syncedLyrics(50));
    final anchored = _offset(tester);
    await _dragLyrics(tester);
    expect(_offset(tester), isNot(closeTo(anchored, 1)));
    await tester.tap(_back);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(_back, findsNothing);
    expect(_offset(tester), closeTo(anchored, 1));
  });

  testWidgets('taking over and giving back are told to listeners', (
    tester,
  ) async {
    await open(tester, syncedLyrics(50));
    final view =
        tester.state(find.byType(SyncedLyricsView)) as SyncedLyricsScroll;
    final told = <bool>[];
    view.pausedChanges.addListener(() => told.add(view.paused));
    await _dragLyrics(tester);
    await tester.tap(_back);
    await tester.pump(const Duration(seconds: 1));
    expect(told, [true, false]);
  });

  testWidgets('auto-return 3 s: back after 3 s without input', (tester) async {
    await open(tester, syncedLyrics(50), autoReturn: LyricsAutoReturn.s3);
    final anchored = _offset(tester);
    await _dragLyrics(tester);
    await tester.pump(const Duration(milliseconds: 2900));
    expect(_back, findsOneWidget);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(seconds: 1));
    expect(_back, findsNothing);
    expect(_offset(tester), closeTo(anchored, 1));
  });

  testWidgets('auto-return off: the back button stays however long we wait', (
    tester,
  ) async {
    await open(tester, syncedLyrics(50));
    await _dragLyrics(tester);
    await tester.pump(const Duration(seconds: 30));
    expect(_back, findsOneWidget);
  });

  testWidgets('two line changes 100 ms apart are not the user', (tester) async {
    await open(tester, syncedLyrics(50));
    host.setLine(5);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    host.setLine(6);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(seconds: 1));
    expect(_back, findsNothing);
    expect(find.text('Line 6'), findsOneWidget);
  });

  testWidgets('an enclosing scrollable never moves', (tester) async {
    host = LyricsUiHost(line: 4);
    final outer = ScrollController();
    addTearDown(outer.dispose);
    await host.pump(
      tester,
      ListView(
        controller: outer,
        children: [
          SizedBox(height: 500, child: _view(syncedLyrics(50), height: 500)),
          const SizedBox(height: 2000),
        ],
      ),
    );
    await settleScroll(tester);
    for (final line in [5, 6, 20]) {
      host.setLine(line);
      await settleScroll(tester);
    }
    expect(outer.offset, 0);
  });

  testWidgets('a resize puts the line back at once, without a glide', (
    tester,
  ) async {
    host = LyricsUiHost(line: 4);
    await host.pump(tester, _view(syncedLyrics(50)));
    await settleScroll(tester);
    final tall = _offset(tester);
    await host.pump(tester, _view(syncedLyrics(50), height: 400));
    // One frame for the layout and one for the post-frame reveal: no wait.
    await tester.pump();
    final short = _offset(tester);
    expect(short, isNot(closeTo(tall, 1)));
    expect(tester.hasRunningAnimations, isFalse);
  });

  // The line whose reveal point is nearest the anchor, and how far off it is.
  ({String text, double away}) read(WidgetTester tester) {
    final list = tester.getRect(_list);
    final lines = find.byType(LyricsLine).evaluate().map((e) {
      final line = find.byWidget(e.widget);
      final rect = tester.getRect(line);
      return (
        away: (rect.top + .4 * rect.height - list.top - .4 * list.height).abs(),
        text: tester
            .widget<Text>(
              find.descendant(of: line, matching: find.byType(Text)).first,
            )
            .data!,
      );
    }).toList()..sort((a, b) => a.away.compareTo(b.away));
    return (text: lines.first.text, away: lines.first.away);
  }

  for (final distance in [300.0, 700.0, 1100.0, 1500.0]) {
    testWidgets('a turn after scrolling $distance keeps the line read at the '
        'anchor', (tester) async {
      await open(tester, syncedLyrics(80));
      await tester.drag(_list, Offset(0, -distance));
      await tester.pumpAndSettle();
      final before = read(tester).text;
      await host.pump(
        tester,
        _view(syncedLyrics(80), height: 320, size: 22),
        size: const Size(400, 320),
      );
      await tester.pump();
      await tester.pump();
      final after = read(tester);
      expect(after.text, before);
      expect(after.away, lessThanOrEqualTo(2));
      expect(_back, findsOneWidget);
    });
  }

  testWidgets('a second resize while the line is put back is honoured', (
    tester,
  ) async {
    final height = ValueNotifier(800.0);
    addTearDown(height.dispose);
    host = LyricsUiHost(line: 4);
    await host.pump(
      tester,
      ValueListenableBuilder(
        valueListenable: height,
        builder: (_, h, _) => Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            height: h,
            child: _view(syncedLyrics(80), height: h),
          ),
        ),
      ),
    );
    await settleScroll(tester);
    await tester.drag(_list, const Offset(0, -700));
    await tester.pumpAndSettle();
    final before = read(tester).text;
    // One frame apart, as late system insets are.
    for (final next in [320.0, 280.0]) {
      height.value = next;
      await tester.pump();
    }
    await tester.pump();
    await tester.pump();
    final after = read(tester);
    expect(after.text, before);
    expect(after.away, lessThanOrEqualTo(2));
  });

  testWidgets('animations off: the line jumps and nothing keeps running', (
    tester,
  ) async {
    await open(tester, syncedLyrics(50), disableAnimations: true);
    host.setLine(12);
    await tester.pump();
    await tester.pump();
    expect(tester.hasRunningAnimations, isFalse);
    expect(tester.getCenter(find.text('Line 12')).dy, closeTo(320, 40));
  });

  testWidgets('one line', (tester) async {
    await open(tester, syncedLyrics(1), line: 0);
    expect(find.text('Line 0'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('1000 lines, scrolled to the last', (tester) async {
    host = LyricsUiHost(line: 0);
    await host.pump(tester, _view(syncedLyrics(1000)));
    await settleScroll(tester);
    host.setLine(999);
    await settleScroll(tester);
    expect(find.text('Line 999'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final brightness in Brightness.values) {
    testWidgets('200 % text, a 120-character line, ${brightness.name}', (
      tester,
    ) async {
      final long = 'Một dòng lời rất dài bằng tiếng Việt ' * 3;
      expect(long.length, greaterThan(110));
      await open(
        tester,
        syncedLyrics(6, text: (i) => i == 2 ? long.trim() : 'Line $i'),
        line: 2,
        textScale: 2,
        brightness: brightness,
      );
      expect(tester.takeException(), isNull);
      expect(find.textContaining('Một dòng lời'), findsOneWidget);
    });
  }

  testWidgets('a gap line is a pressable note row that seeks', (tester) async {
    host = LyricsUiHost(line: 0);
    final lyrics = Lyrics(
      lines: const [
        LyricLine(Duration(seconds: 0), 'First'),
        LyricLine(Duration(seconds: 4), ''),
        LyricLine(Duration(seconds: 9), 'Second'),
      ],
      synced: true,
      origin: LyricsOrigin.lrc,
    );
    await host.pump(tester, _view(lyrics));
    await settleScroll(tester);
    await tester.tap(find.bySemanticsLabel('Instrumental break'));
    await tester.pump();
    expect(host.player.seekTargets, [const Duration(seconds: 4)]);
  });

  testWidgets('tapping the intro gap seeks to zero', (tester) async {
    host = LyricsUiHost(line: 0);
    final lyrics = withIntroGap(
      const Lyrics(
        lines: [
          LyricLine(Duration(seconds: 30), 'First'),
          LyricLine(Duration(seconds: 34), 'Second'),
        ],
        synced: true,
        origin: LyricsOrigin.tag,
      ),
    );
    await host.pump(tester, _view(lyrics));
    await settleScroll(tester);
    await tester.tap(find.bySemanticsLabel('Instrumental break'));
    await tester.pump();
    expect(host.player.seekTargets, [Duration.zero]);
  });

  testWidgets('a failed seek puts the highlight back on the real line', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await open(tester, syncedLyrics(50));
    host.player.seekError = StateError('engine gone');
    await tester.tap(find.text('Line 7'));
    await tester.pump();
    await tester.pump();
    expect(host.player.seekTargets, hasLength(1));
    expect(isSelectedLine(tester, find.text('Line 7')), isFalse);
    expect(isSelectedLine(tester, find.text('Line 4')), isTrue);
    handle.dispose();
  });

  testWidgets('with centred alignment the gap notes are centred too', (
    tester,
  ) async {
    host = LyricsUiHost(line: 0);
    final lyrics = Lyrics(
      lines: const [
        LyricLine(Duration.zero, 'First'),
        LyricLine(Duration(seconds: 4), ''),
        LyricLine(Duration(seconds: 9), 'Second'),
      ],
      synced: true,
      origin: LyricsOrigin.lrc,
    );
    Finder dots() => find.descendant(
      of: find.byType(LyricsGapMark),
      matching: find.byType(Icon),
    );
    await host.pump(tester, _view(lyrics, align: LyricsAlign.center));
    await settleScroll(tester);
    final middle = dots().at(1);
    expect(tester.getCenter(middle).dx, closeTo(200, 2));
    await host.pump(tester, _view(lyrics));
    await settleScroll(tester);
    expect(tester.getCenter(dots().at(1)).dx, lessThan(100));
  });

  group('the chat style stands the foot of the sung line at 72 %', () {
    Finder row(int i) => find.ancestor(
      of: find.text('Line $i'),
      matching: find.byType(LyricsLine),
    );
    // 72 % of the 800 dp high view.
    const foot = 576.0;

    Future<void> chat(
      WidgetTester tester,
      Lyrics lyrics, {
      required int line,
      double height = 800,
      double size = 25,
      double textScale = 1,
    }) async {
      await host.pump(
        tester,
        _view(lyrics, style: LyricsStyle.chat, height: height, size: size),
        size: Size(400, height),
        textScale: textScale,
      );
      await settleScroll(tester);
      await settleScroll(tester);
    }

    testWidgets('the song starts at the top, nothing scrolled', (tester) async {
      for (final line in [-1, 0]) {
        host = LyricsUiHost(line: line);
        await chat(tester, syncedLyrics(40), line: line);
        expect(_offset(tester), 0);
        expect(tester.getRect(row(0)).top, 12);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('opened in the middle, after a far seek, a turn and a new '
        'size', (tester) async {
      final lyrics = syncedLyrics(80);
      host = LyricsUiHost(line: 40);
      await chat(tester, lyrics, line: 40);
      expect(tester.getRect(row(40)).bottom, closeTo(foot, 1));

      host.setLine(79);
      await settleScroll(tester);
      await settleScroll(tester);
      expect(tester.getRect(row(79)).bottom, closeTo(foot, 1));

      await chat(tester, lyrics, line: 79, height: 500);
      expect(tester.getRect(row(79)).bottom, closeTo(360, 1));

      await chat(tester, lyrics, line: 79, height: 500, size: 32);
      expect(tester.getRect(row(79)).bottom, closeTo(360, 1));
    });

    testWidgets('a far seek over tall lines still stands the foot', (
      tester,
    ) async {
      final long = syncedLyrics(80, text: (i) => 'Line $i ${'word ' * 30}');
      host = LyricsUiHost(line: 5);
      await chat(tester, long, line: 5);
      host.setLine(60);
      await settleScroll(tester);
      await settleScroll(tester);
      final rect = tester.getRect(
        find.ancestor(
          of: find.textContaining('Line 60 '),
          matching: find.byType(LyricsLine),
        ),
      );
      expect(rect.height, greaterThan(800 * .3));
      expect(rect.bottom, closeTo(foot, 1));
    });

    testWidgets('a hidden empty line takes no room before it is built', (
      tester,
    ) async {
      // One line and three empty ones too short to show, 100 times over.
      final lyrics = Lyrics(
        lines: [
          for (var i = 0; i < 400; i++)
            LyricLine(Duration(seconds: i), i % 4 == 0 ? 'Line $i' : ''),
        ],
        synced: true,
        origin: LyricsOrigin.lrc,
      );
      host = LyricsUiHost(line: 0);
      await chat(tester, lyrics, line: 0);
      final position = tester
          .state<ScrollableState>(find.byType(Scrollable))
          .position;
      // A shown row with its time above is under 110.
      expect(position.maxScrollExtent, lessThan(100 * 110 + 800));
    });

    testWidgets("a larger text size of the device keeps the sung line's "
        'foot', (tester) async {
      final lyrics = syncedLyrics(80);
      host = LyricsUiHost(line: 40);
      await chat(tester, lyrics, line: 40);
      await chat(tester, lyrics, line: 40, textScale: 2);
      expect(tester.getRect(row(40)).bottom, closeTo(foot, 1));
    });

    testWidgets('a line taller than the room keeps its top at 12 %', (
      tester,
    ) async {
      final long = syncedLyrics(
        60,
        text: (i) => i == 30 ? 'very long words ' * 20 : 'Line $i',
      );
      host = LyricsUiHost(line: 30);
      await chat(tester, long, line: 30);
      final tall = find.ancestor(
        of: find.textContaining('very long'),
        matching: find.byType(LyricsLine),
      );
      expect(tester.getRect(tall).height, greaterThan(800 * .6));
      expect(tester.getRect(tall).top, closeTo(96, 1));

      // The plain list keeps its own rule: the 40 % point of the line.
      await tester.pumpWidget(const SizedBox());
      host = LyricsUiHost(line: 30);
      await host.pump(tester, _view(long));
      await settleScroll(tester);
      final rect = tester.getRect(tall);
      expect(rect.top + .4 * rect.height, closeTo(320, 1));
    });
  });
}
