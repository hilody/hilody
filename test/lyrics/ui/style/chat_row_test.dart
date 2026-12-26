import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/lyrics_style_choice.dart';
import 'package:hilody/src/lyrics/domain/lyrics.dart';
import 'package:hilody/src/lyrics/domain/lyrics_display_prefs.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/domain/lyrics_style.dart';
import 'package:hilody/src/lyrics/state/lyrics_settings.dart';
import 'package:hilody/src/lyrics/ui/lyrics_body.dart';
import 'package:hilody/src/lyrics/ui/lyrics_line.dart';
import 'package:hilody/src/lyrics/ui/style/chat_row.dart';
import 'package:hilody/src/lyrics/ui/translation/line_translation.dart';
import 'package:hilody/src/lyrics/ui/translation/translated_line_text.dart';
import 'package:hilody/src/playback/domain/playback_views.dart';
import 'package:hilody/src/playback/state/playback_position_provider.dart';
import 'package:hilody/src/playback/state/track_info_providers.dart';
import 'package:hilody/src/text/domain/line_reading.dart';
import 'package:hilody/src/text/domain/ruby_span.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../lyrics_ui_host.dart';
import '../translation/translation_ui_host.dart';

/// Two stanzas of two lines, a music-only stretch of 10 s, then the first
/// stanza again. Ends with an empty line.
final _song = Lyrics(
  lines: [
    for (final (s, t) in [
      (0, 'Line 0'),
      (4, 'Line 1'),
      (8, ''),
      (9, 'Line 3'),
      (12, ''),
      (22, 'Line 0'),
      (26, 'Line 1'),
      (30, ''),
    ])
      LyricLine(Duration(seconds: s), t),
  ],
  synced: true,
  origin: LyricsOrigin.tag,
);

/// Three lines sung word by word.
final _worded = Lyrics(
  lines: [
    for (var i = 0; i < 3; i++)
      LyricLine(
        Duration(seconds: i * 4),
        'Line $i',
        words: [
          LyricWord(
            Duration(seconds: i * 4),
            Duration(seconds: i * 4 + 2),
            0,
            6,
          ),
        ],
      ),
  ],
  synced: true,
  origin: LyricsOrigin.lrc,
);

Finder _bubble(Finder line) =>
    find.descendant(of: line, matching: find.byKey(chatBubbleKey));

Finder _row(int i) =>
    find.byWidgetPredicate((w) => w is LyricsLine && w.index == i);

BoxDecoration _box(WidgetTester tester, int i) =>
    tester.widget<AnimatedContainer>(_bubble(_row(i))).decoration!
        as BoxDecoration;

ColorScheme _scheme(WidgetTester tester) =>
    Theme.of(tester.element(find.byType(LyricsBody))).colorScheme;

void main() {
  late LyricsUiHost host;
  late StreamController<PlaybackPosition> position;

  Future<void> open(
    WidgetTester tester, {
    Lyrics? lyrics,
    int line = 1,
    LyricsAlign align = LyricsAlign.style,
    LyricsDim dim = LyricsDim.light,
    KLyricsSurface surface = KLyricsSurface.screen,
    Size size = const Size(400, 800),
    double textScale = 1,
    bool disableAnimations = false,
    bool translation = false,
    bool reply = false,
    bool replace = false,
    bool translationOff = false,
  }) async {
    position = StreamController.broadcast();
    addTearDown(position.close);
    host = LyricsUiHost(
      lyrics: LyricsShown(lyrics ?? _song),
      line: line,
      extra: [
        trackInfoProvider.overrideWith((ref, id) => Stream.value(null)),
        playbackPositionProvider.overrideWith((ref) => position.stream),
        if (translation || translationOff)
          ...translationOverrides(target: 'vi'),
      ],
    );
    final c = host.container;
    await c
        .read(lyricsStyleChoiceProvider.notifier)
        .set(BuiltinLyricsStyle(LyricsStyle.chat));
    await c.read(lyricsAlignProvider.notifier).set(align);
    await c.read(lyricsDimProvider.notifier).set(dim);
    await c.read(lyricsChatReplyProvider.notifier).set(reply);
    if (translation) {
      await turnTranslationOn(c, replace: replace);
      c.read(viewBox.notifier).set(readyView({'Oh': 'Ồ'}));
    }
    await host.pump(
      tester,
      LyricsBody(surface: surface),
      size: size,
      textScale: textScale,
      disableAnimations: disableAnimations,
    );
    await settleScroll(tester);
  }

  for (final dim in LyricsDim.values) {
    testWidgets('a sung line with word times keeps 80 percent of its unsung '
        'words at ${dim.name} dim', (tester) async {
      await open(tester, lyrics: _worded, dim: dim);
      KTextSweep sweep(String text) => tester.widget(
        find.ancestor(of: find.text(text), matching: find.byType(KTextSweep)),
      );
      expect(sweep('Line 1').unsung, 0.8);
      expect(sweep('Line 1').position, isNotNull);
      expect(sweep('Line 0').position, isNull);
      expect(sweep('Line 2').position, isNull);
    });
  }

  testWidgets('a reply is not swept, and reduced motion sweeps nothing', (
    tester,
  ) async {
    await open(tester, lyrics: _worded, translation: true, reply: true);
    host.container.read(viewBox.notifier).set(readyView({'Line 1': 'Hai'}));
    await settleScroll(tester);
    expect(find.text('Hai'), findsOneWidget);
    expect(
      find.ancestor(of: find.text('Hai'), matching: find.byType(KTextSweep)),
      findsNothing,
    );
    await tester.pumpWidget(const SizedBox());
    await open(tester, lyrics: _worded, disableAnimations: true);
    expect(find.byType(KTextSweep), findsNothing);
  });

  testWidgets('a jump there and back leaves every row in its state', (
    tester,
  ) async {
    final lyrics = syncedLyrics(20);
    await open(tester, lyrics: lyrics, line: 5);
    void expectStates(int current) {
      final scheme = _scheme(tester);
      for (var i = 4; i <= 9; i++) {
        final box = _box(tester, i);
        final border = (box.border! as Border).top.color;
        if (i == current) {
          expect(box.color, anyOf(scheme.primary, scheme.tertiary));
        } else if (i < current) {
          expect(
            box.color,
            anyOf(scheme.surfaceContainerHighest, scheme.tertiaryContainer),
          );
        } else {
          expect(box.color, Colors.transparent, reason: 'row $i');
          expect(border, scheme.onSurface.withValues(alpha: .38));
        }
      }
    }

    expectStates(5);
    host.setLine(9);
    await settleScroll(tester);
    expectStates(9);
    host.setLine(5);
    await settleScroll(tester);
    expectStates(5);
  });

  testWidgets('a new style reaches the open lyrics, still at the sung line', (
    tester,
  ) async {
    await open(tester, lyrics: syncedLyrics(60), line: 30);
    final style = host.container.read(lyricsStyleChoiceProvider.notifier);
    await style.set(BuiltinLyricsStyle(LyricsStyle.list));
    await settleScroll(tester);
    expect(find.byKey(chatBubbleKey), findsNothing);
    await style.set(BuiltinLyricsStyle(LyricsStyle.chat));
    await settleScroll(tester);
    await settleScroll(tester);
    expect(tester.getRect(_bubble(_row(30))).bottom, closeTo(576, 2));
  });

  testWidgets('a translation answers on the right, both lines one button', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final lyrics = Lyrics(
      lines: [
        for (var i = 0; i < 30; i++) LyricLine(Duration(seconds: i * 4), 'Oh'),
      ],
      synced: true,
      origin: LyricsOrigin.tag,
    );
    await open(
      tester,
      lyrics: lyrics,
      line: 12,
      translation: true,
      reply: true,
    );
    await settleScroll(tester);
    Finder answer(int i) =>
        find.descendant(of: _row(i), matching: find.byKey(chatReplyKey));
    // Line 12 opens the fourth stanza, one of the second side without replies.
    expect(tester.getRect(_bubble(_row(12))).left, 14 + 34 + 8);
    expect(tester.getRect(answer(12)).right, 400 - 14);
    expect(_box(tester, 12).color, _scheme(tester).primary);
    // The foot of the two bubbles stands at 84 %.
    expect(tester.getRect(_row(12)).bottom, closeTo(800 * .84, 1));
    expect(find.text('Ồ'), findsWidgets);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Oh, Ồ').first),
      isSemantics(isButton: true),
    );
    expect(find.bySemanticsLabel('Ồ'), findsNothing);
    await tester.tap(answer(11));
    await tester.pump();
    expect(host.player.seekTargets, [const Duration(seconds: 44)]);
    await settleScroll(tester);
    handle.dispose();
  });

  testWidgets(
    'one bubble without a translation and when it replaces the line',
    (tester) async {
      final lyrics = Lyrics(
        lines: const [
          LyricLine(Duration.zero, 'Oh'),
          LyricLine(Duration(seconds: 4), 'Ah'),
        ],
        synced: true,
        origin: LyricsOrigin.tag,
      );
      await open(
        tester,
        lyrics: lyrics,
        line: 0,
        translation: true,
        reply: true,
      );
      expect(find.byKey(chatReplyKey), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await open(
        tester,
        lyrics: lyrics,
        line: 0,
        translation: true,
        reply: true,
        replace: true,
      );
      expect(find.byKey(chatReplyKey), findsNothing);
      expect(find.text('Ồ'), findsOneWidget);
    },
  );

  // Rows of one to three text rows with long translations: taller than the
  // list's estimate, and short enough for the far line to be glided to.
  Future<void> openTranslatedLate(WidgetTester tester) async {
    String words(int i) => 'L$i ${'ab ' * (3 * (i % 3))}'.trim();
    await open(
      tester,
      lyrics: syncedLyrics(60, text: words),
      line: 30,
      translationOff: true,
    );
    host.container
        .read(viewBox.notifier)
        .set(
          readyView({
            for (var i = 0; i < 60; i++)
              words(i): 'd$i ${'chu ' * (8 + i % 2)}'.trim(),
          }),
        );
    await turnTranslationOn(host.container);
    await settleScroll(tester);
    await settleScroll(tester);
  }

  Future<void> glideFrames(WidgetTester tester, int frames) async {
    for (var i = 0; i < frames; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  testWidgets('a far seek right after turning translation on still stands the '
      'foot', (tester) async {
    await openTranslatedLate(tester);
    for (final to in [8, 30, 20]) {
      host.setLine(to);
      await glideFrames(tester, 40);
      await settleScroll(tester);
      expect(
        tester.getRect(_bubble(_row(to))).bottom,
        closeTo(576, 2),
        reason: 'line $to',
      );
    }
  });

  testWidgets('a glide that ended off its place is put right without a jolt', (
    tester,
  ) async {
    await openTranslatedLate(tester);
    for (final to in [8, 30]) {
      host.setLine(to);
      await glideFrames(tester, 40);
      await settleScroll(tester);
    }
    host.setLine(20);
    double foot() => tester.getRect(_bubble(_row(20))).bottom;
    final feet = <double>[];
    for (var i = 0; i < 80; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      if (_bubble(_row(20)).evaluate().isNotEmpty) feet.add(foot());
    }
    final steps = [
      for (var i = 1; i < feet.length; i++) (feet[i] - feet[i - 1]).abs(),
    ];
    // Once the glide has slowed down, nothing jumps any more.
    final slow = steps.indexWhere((step) => step < 2, 5);
    expect(slow, isNonNegative);
    expect(steps.skip(slow).reduce(math.max), lessThan(20));
    expect(feet.last, closeTo(576, 2));
    await settleScroll(tester);
  });

  testWidgets('a finger put down during a glide keeps the lines where they '
      'are', (tester) async {
    await openTranslatedLate(tester);
    double offset() =>
        tester.state<ScrollableState>(find.byType(Scrollable)).position.pixels;
    host.setLine(27);
    await glideFrames(tester, 5);
    final finger = await tester.startGesture(const Offset(200, 400));
    final held = offset();
    await glideFrames(tester, 40);
    expect(offset(), held);
    await finger.up();
    await settleScroll(tester);
  });

  testWidgets('pressing a bubble seeks to its line', (tester) async {
    await open(tester);
    await tester.tap(_bubble(_row(3)));
    await tester.pump();
    expect(host.player.seekTargets, [const Duration(seconds: 9)]);
    await settleScroll(tester);
  });

  testWidgets('the keyboard puts a ring around the focused bubble', (
    tester,
  ) async {
    await open(tester);
    Iterable<KFocusRing> ringed() => tester
        .widgetList<KFocusRing>(find.byType(KFocusRing))
        .where((ring) => ring.focused);
    expect(ringed(), isEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(ringed(), hasLength(1));
  });

  testWidgets('stanzas take sides, with a colour each', (tester) async {
    await open(tester);
    final scheme = _scheme(tester);
    // Line 1 is sung, line 3 is the second voice.
    expect(tester.getRect(_bubble(_row(0))).left, 14 + 34 + 8);
    expect(tester.getRect(_bubble(_row(3))).right, 400 - 14 - 34 - 8);
    expect(_box(tester, 1).color, scheme.primary);
    host.setLine(3);
    await settleScroll(tester);
    expect(_box(tester, 3).color, scheme.tertiary);
    expect(_box(tester, 1).color, scheme.surfaceContainerHighest);
  });

  testWidgets('left alignment keeps both colours on the left', (tester) async {
    await open(tester, align: LyricsAlign.start, line: 3);
    expect(tester.getRect(_bubble(_row(3))).left, 14 + 34 + 8);
    expect(_box(tester, 3).color, _scheme(tester).tertiary);
  });

  testWidgets('centred alignment has no pictures', (tester) async {
    await open(tester, align: LyricsAlign.center);
    expect(find.byKey(chatAvatarKey), findsNothing);
    expect(tester.getCenter(_bubble(_row(3))).dx, closeTo(200, .5));
    // Nor a corner that would point at one.
    expect(
      _box(tester, 3).borderRadius,
      const BorderRadius.all(Radius.circular(22)),
    );
  });

  testWidgets('the picture stands by the first line of a stanza and the '
      'music-only bubble', (tester) async {
    await open(tester);
    for (final (i, there) in [(0, 1), (1, 0), (3, 1), (4, 1), (5, 1)]) {
      expect(
        find.descendant(of: _row(i), matching: find.byKey(chatAvatarKey)),
        findsNWidgets(there),
        reason: 'row $i',
      );
    }
  });

  testWidgets('time above a new stanza, the repeat note once, no bubble for '
      'a short stretch or the end', (tester) async {
    await open(tester);
    Finder inRow(int i, String text) =>
        find.descendant(of: _row(i), matching: find.text(text));
    // Line 3 follows a 1 s stretch: a header, no bubble before it.
    expect(inRow(3, '0:09'), findsOneWidget);
    expect(tester.getSize(_row(2)).height, 0);
    expect(tester.getSize(_row(7)).height, 0);
    // After the music-only bubble there is no header.
    expect(inRow(5, '0:22'), findsNothing);
    expect(inRow(5, 'Sung again, time 2'), findsOneWidget);
    expect(find.text('Sung again, time 2'), findsOneWidget);
    expect(inRow(0, '0:00'), findsNothing);
  });

  testWidgets('a music-only stretch counts its seconds down', (tester) async {
    await open(tester, line: 4);
    expect(find.text('10 s'), findsOneWidget);
    position.add(
      const PlaybackPosition(
        entryId: 1,
        position: Duration(milliseconds: 15500),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('7 s'), findsOneWidget);
    host.setLine(5);
    await settleScroll(tester);
    // Past: the three dots alone.
    final bubble = _bubble(_row(4));
    expect(
      find.descendant(of: bubble, matching: find.byType(Text)),
      findsNothing,
    );
    expect(
      tester.getSize(bubble).width,
      // 16 on each side, three dots and the gaps between them.
      lessThan(80),
    );
  });

  testWidgets('each line is one button; the decorations are not read', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final lyrics = Lyrics(
      lines: [
        for (var i = 0; i < 8; i++)
          LyricLine(Duration(seconds: i * 4), i == 6 ? '' : 'Oh'),
      ],
      synced: true,
      origin: LyricsOrigin.tag,
    );
    await open(tester, lyrics: lyrics, line: 0, translation: true);
    expect(find.bySemanticsLabel('Oh, Ồ'), findsWidgets);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Oh, Ồ').first),
      isSemantics(isButton: true),
    );
    expect(find.bySemanticsLabel(RegExp(r'\d:\d\d|Sung again')), findsNothing);
    handle.dispose();
  });

  testWidgets('a bubble hugs a short line with its translation', (
    tester,
  ) async {
    final lyrics = Lyrics(
      lines: const [LyricLine(Duration.zero, 'Oh')],
      synced: true,
      origin: LyricsOrigin.tag,
    );
    await open(tester, lyrics: lyrics, line: 0, translation: true);
    expect(find.text('Ồ'), findsOneWidget);
    expect(tester.getSize(_bubble(_row(0))).width, lessThan(120));
    // Both rows of a bubble: 80 %, whatever the list rule says.
    expect(
      DefaultTextStyle.of(tester.element(find.text('Ồ'))).style.color!.a,
      closeTo(.8, .01),
    );
  });

  testWidgets('the words are readable on every bubble and dim by state', (
    tester,
  ) async {
    for (final (dim, past) in [
      (LyricsDim.light, 1.0),
      (LyricsDim.strong, .7),
      (LyricsDim.off, 1.0),
    ]) {
      await open(tester, lyrics: syncedLyrics(5), line: 2, dim: dim);
      final scheme = _scheme(tester);
      Color ink(int i) =>
          DefaultTextStyle.of(tester.element(find.text('Line $i')))
              .style
              .color!;
      expect(ink(2), scheme.onPrimary);
      expect(ink(1).a, closeTo(past, .01), reason: '$dim');
      expect(ink(3).a, closeTo(.8, .01), reason: '$dim');
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a bubble is at most the column less 84, 560 on the tab', (
    tester,
  ) async {
    final long = syncedLyrics(3, text: (i) => 'word ' * 60);
    await open(tester, lyrics: long);
    expect(tester.getSize(_bubble(_row(0))).width, 400 - 28 - 84);
    await tester.pumpWidget(const SizedBox());
    await open(
      tester,
      lyrics: long,
      surface: KLyricsSurface.tab,
      size: const Size(1400, 800),
    );
    final rect = tester.getRect(_bubble(_row(0)));
    expect(rect.width, 560);
    // The column is 760 wide, in the middle.
    expect(rect.left, (1400 - 760) / 2 + 34 + 8);
  });

  testWidgets('large text on a narrow screen: no pictures, nothing overflows', (
    tester,
  ) async {
    await open(
      tester,
      lyrics: syncedLyrics(3, text: (i) => 'averylongword' * 8),
      size: const Size(320, 640),
      textScale: 2,
    );
    expect(tester.takeException(), isNull);
    expect(find.byKey(chatAvatarKey), findsNothing);
    expect(
      tester.getSize(_bubble(_row(1))).width,
      closeTo((320 - 28) * .96, .5),
    );
  });

  testWidgets('reduced motion schedules no frame after a line change', (
    tester,
  ) async {
    for (final reduced in [true, false]) {
      await open(
        tester,
        lyrics: syncedLyrics(20),
        line: 5,
        disableAnimations: reduced,
      );
      host.setLine(6);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1));
      expect(tester.binding.hasScheduledFrame, !reduced);
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a hugging line lays out furigana, a reading and a translation '
      'or its bar', (tester) async {
    for (final translation in const [
      LineTranslation(text: 'Đông Kinh'),
      LineTranslation(pending: true),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildHilodyTheme(brightness: Brightness.light),
          home: Scaffold(
            body: Center(
              child: TranslatedLineText(
                original: '東京',
                translation: translation,
                translationStyle: const TextStyle(
                  fontSize: 12,
                  color: Colors.black,
                ),
                originalStyle: const TextStyle(fontSize: 10),
                reading: const LineReading(
                  ruby: [RubySpan(start: 0, end: 2, text: 'とうきょう')],
                  text: 'tokyo',
                ),
                textAlign: TextAlign.start,
                duration: Duration.zero,
                hug: true,
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      final width = tester.getSize(find.byType(TranslatedLineText)).width;
      expect(width, greaterThan(20));
      expect(width, lessThan(200));
    }
  });
}
