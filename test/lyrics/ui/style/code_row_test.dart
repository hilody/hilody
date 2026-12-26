import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/lyrics/domain/code_name.dart';
import 'package:hilody/src/lyrics/domain/lyrics.dart';
import 'package:hilody/src/lyrics/domain/lyrics_display_prefs.dart';
import 'package:hilody/src/lyrics/domain/online/online_lyrics_ref.dart';
import 'package:hilody/src/lyrics/domain/reading/reading_prefs.dart';
import 'package:hilody/src/lyrics/domain/translation/translation_size.dart';
import 'package:hilody/src/lyrics/state/lyrics_settings.dart';
import 'package:hilody/src/lyrics/state/reading/reading_settings.dart';
import 'package:hilody/src/lyrics/state/translation/translation_settings.dart';
import 'package:hilody/src/lyrics/ui/lyrics_line.dart';
import 'package:hilody/src/lyrics/ui/plain_lyrics_view.dart';
import 'package:hilody/src/lyrics/ui/style/code_look.dart';
import 'package:hilody/src/lyrics/ui/style/code_row.dart';
import 'package:hilody/src/lyrics/ui/style/deck_code.dart';
import 'package:hilody/src/lyrics/ui/style/lyric_rows.dart';
import 'package:hilody/src/lyrics/ui/style/lyrics_style_look.dart';
import 'package:hilody/src/lyrics/ui/translation/line_translation.dart';
import 'package:hilody/src/lyrics/ui/style/code_art.dart';
import 'package:hilody/src/lyrics/ui/style/code_caret.dart';
import 'package:hilody/src/lyrics/ui/style/code_colors.dart';
import 'package:hilody/src/lyrics/ui/style/code_skin.dart';
import 'package:hilody/src/lyrics/ui/style/code_ground.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/state/track_info_providers.dart';
import 'package:hilody/src/plugins/domain/package/lyrics_spec.dart';
import 'package:hilody/src/plugins/domain/package/seekbar_spec.dart';
import 'package:hilody/src/text/domain/line_reading.dart';
import 'package:hilody/src/text/domain/ruby_span.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../lyrics_ui_host.dart';

Duration _s(int seconds) => Duration(seconds: seconds);

/// A short line, one with quotes and word times, a long one, and two breaks.
final _lines = [
  LyricLine(
    Duration.zero,
    'She said "go"',
    words: [
      LyricWord(Duration.zero, _s(1), 0, 3),
      LyricWord(_s(1), _s(2), 4, 8),
      LyricWord(_s(2), _s(3), 9, 13),
    ],
  ),
  LyricLine(
    _s(4),
    'We traded maps for coffee stains and a photograph of somewhere warm',
    words: [LyricWord(_s(4), _s(9), 0, 66)],
  ),
  LyricLine(_s(10), 'Slow down'),
  LyricLine(_s(14), ''),
  LyricLine(_s(24), 'Late'),
  LyricLine(_s(26), ''),
  LyricLine(_s(27), 'Night'),
];

/// A line of one letter [length] times that has a picture, of the letters from
/// [first].
String pictured(int length, {int first = 97}) =>
    [for (var i = 0; i < 26; i++) String.fromCharCode(first + i) * length]
        .firstWhere((text) => (codeHash(text) >> 5) % 3 == 0);

void main() {
  late LyricsUiHost host;
  late ValueNotifier<int> active;
  late ValueNotifier<Duration> clock;
  late List<int> taps;

  setUp(() {
    active = ValueNotifier(-1);
    clock = ValueNotifier(Duration.zero);
    taps = [];
  });

  Future<void> pump(
    WidgetTester tester, {
    String? translation,
    double width = 400,
    double textScale = 1,
    bool hint = false,
    bool still = false,
    bool replace = false,
    List<LyricLine>? lines,
    LineReading? reading,
    ValueListenable<KLocateSide>? browsing,
    ValueListenable<bool>? shown,
    LyricsSpec? skin,
    Map<String, ui.Image>? art,
  }) async {
    final rows = lines ?? _lines;
    host = LyricsUiHost(
      extra: [trackInfoProvider.overrideWith((ref, id) => Stream.value(null))],
    );
    if (hint) {
      await host.container.read(lyricsHintProvider.notifier).set(true);
    }
    final look = CodeLyricsLook(rows, skin: skin);
    if (browsing != null) {
      look.attach(
        active: active,
        scroll: active,
        clock: clock,
        browsing: browsing,
        follow: () {},
      );
    }
    final list = SingleChildScrollView(
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++)
            LyricsLine(
              index: i,
              line: rows[i],
              active: active,
              onTap: () => taps.add(i),
              size: 25,
              dim: LyricsDim.light,
              align: LyricsAlign.start,
              look: look,
              trackId: const TrackId(1),
              column: width,
              translation: translation == null || i != 0
                  ? null
                  : LineTranslation(text: translation, replace: replace),
              reading: i == 0 ? reading : null,
              clock: clock,
            ),
        ],
      ),
    );
    final body = skin == null
        ? list
        : art == null
        ? look.backdrop(list)
        : CodeArtScope(images: art, child: list);
    await host.pump(
      tester,
      shown == null
          ? body
          : ValueListenableBuilder(
              valueListenable: shown,
              child: body,
              builder: (context, on, child) =>
                  TickerMode(enabled: on, child: child!),
            ),
      size: Size(width, 900),
      textScale: textScale,
      disableAnimations: still,
    );
    await tester.pumpAndSettle();
  }

  Future<void> skinned(
    WidgetTester tester,
    LyricsCode code, {
    List<LyricLine>? lines,
    String? translation,
    Map<String, ui.Image>? art,
    bool still = false,
  }) => pump(
    tester,
    lines: lines,
    translation: translation,
    art: art,
    still: still,
    skin: LyricsSpec(kind: LyricsSkinKind.code, code: code),
  );

  Finder row(int index) => find.byType(CodeRow).at(index);

  Finder within(int index, Type type) =>
      find.descendant(of: row(index), matching: find.byType(type));

  double opacity(WidgetTester tester, int index) => tester
      .widget<FadeTransition>(within(index, FadeTransition).first)
      .opacity
      .value;

  KTextSweep sweep(WidgetTester tester, int index) =>
      tester.widget<KTextSweep>(within(index, KTextSweep));

  List<double> heights(WidgetTester tester) => [
    for (var i = 0; i < _lines.length; i++) tester.getSize(row(i)).height,
  ];

  test('the shape of a statement goes by the whole line', () {
    CodeShape shape(double head, double whole, {bool own = false}) =>
        codeShape(head: head, whole: whole, column: 400, own: own);
    expect(shape(96, 900), CodeShape.hang);
    expect(shape(96.5, 400), CodeShape.one);
    expect(shape(96.5, 401), CodeShape.broken);
    expect(shape(20, 100, own: true), CodeShape.broken);
  });

  test('quote marks of the words become the other pair, unit for unit', () {
    expect(codeQuotes('she said "a" then “b”'), 'she said “a” then “b”');
    expect(codeQuotes('{fn} "'), '{fn} “');
  });

  testWidgets('a row keeps its height however far it is typed', (tester) async {
    for (final (width, scale) in [(400.0, 1.0), (360.0, 2.0)]) {
      active = ValueNotifier(-1);
      await pump(tester, width: width, textScale: scale);
      final before = heights(tester);
      // The last one leaves every line before it a sung one.
      for (final (line, at) in [
        (0, 0),
        (0, 1500),
        (0, 9000),
        (1, 4000),
        (6, 0),
      ]) {
        active.value = line;
        clock.value = Duration(milliseconds: at);
        await tester.pumpAndSettle();
        expect(heights(tester), before, reason: '$width $scale $line $at');
      }
      expect(
        find.byKey(codeNumberKey),
        scale == 1 ? findsNWidgets(_lines.length) : findsNothing,
      );
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a screen reader is told the words and the translation only', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pump(tester, translation: 'Cô ấy bảo đi');
    // Not sung yet, and still there.
    expect(
      find.bySemanticsLabel('She said "go", Cô ấy bảo đi'),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('Slow down'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('a line not sung takes no tap but that of a screen reader', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pump(tester);
    await tester.tap(row(2), warnIfMissed: false);
    expect(taps, isEmpty);
    tester.semantics.tap(find.semantics.byLabel('Slow down'));
    expect(taps, [2]);
    active.value = 2;
    await tester.pumpAndSettle();
    await tester.tap(row(2));
    expect(taps, [2, 2]);
    semantics.dispose();
  });

  testWidgets('sung lines fade by distance, and one sought back over is gone '
      'at once', (tester) async {
    await pump(tester);
    active.value = 6;
    await tester.pumpAndSettle();
    expect(
      [for (var i = 0; i < _lines.length; i++) opacity(tester, i)],
      [0.58, 0.58, 0.58, 0.64, 0.8, 0.9, 1],
    );
    active.value = 1;
    await tester.pump();
    expect(opacity(tester, 2), 0);
    expect(opacity(tester, 6), 0);
    expect(opacity(tester, 1), 1);
    expect(opacity(tester, 0), lessThan(1));
  });

  testWidgets('a line change does not build the words of older lines again', (
    tester,
  ) async {
    await pump(tester);
    active.value = 2;
    await tester.pumpAndSettle();
    final first = sweep(tester, 0);
    active.value = 4;
    await tester.pumpAndSettle();
    expect(sweep(tester, 0), same(first));
  });

  testWidgets('the hint shows what is not sung faintly', (tester) async {
    await pump(tester, hint: true);
    active.value = 0;
    await tester.pumpAndSettle();
    expect(sweep(tester, 0).unsung, codeHintUnsung);
    await host.container.read(lyricsHintProvider.notifier).set(false);
    await tester.pumpAndSettle();
    expect(sweep(tester, 0).unsung, 0);
  });

  testWidgets('only the sung line has a caret, which blinks at rest and not '
      'while covered', (tester) async {
    await pump(tester);
    active.value = 2;
    await tester.pumpAndSettle();
    expect(sweep(tester, 0).caret, isNull);
    final on = sweep(tester, 2).caret!.on;
    // Past its rest after the last move, then half by half.
    await tester.pump(const Duration(milliseconds: 500));
    final first = on.value;
    await tester.pump(const Duration(milliseconds: 530));
    expect(on.value, !first);
    await tester.pump(const Duration(milliseconds: 530));
    expect(on.value, first);
    active.value = 4;
    await tester.pumpAndSettle();
    expect(sweep(tester, 2).caret, isNull);
  });

  testWidgets('paused, the caret asks for two frames a second at most', (
    tester,
  ) async {
    await pump(tester);
    active.value = 1;
    clock.value = _s(5);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    // Each turn of the blink is one frame, and nothing else asks for one.
    var turns = 0;
    void turned() => turns++;
    final on = sweep(tester, 1).caret!.on..addListener(turned);
    for (var i = 0; i < 100; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      expect(tester.binding.hasScheduledFrame, isFalse);
    }
    on.removeListener(turned);
    expect(turns, inInclusiveRange(5, 10));
  });

  testWidgets('with animations off the caret stands', (tester) async {
    await pump(tester, still: true);
    // A line with word times and one without.
    for (final line in [1, 2]) {
      active.value = line;
      await tester.pumpAndSettle();
      final on = sweep(tester, line).caret!.on;
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 530));
        expect(on.value, isTrue, reason: '$line');
      }
      expect(tester.binding.hasScheduledFrame, isFalse);
    }
  });

  testWidgets('a break counts down in eight cells; a short one is empty', (
    tester,
  ) async {
    await pump(tester);
    active.value = 3;
    await tester.pumpAndSettle();
    expect(find.textContaining('10 s', findRichText: true), findsOneWidget);
    final cells = find.descendant(of: row(3), matching: find.byKey(codeGapKey));
    expect(
      cells,
      paints
        ..rect()
        ..rect()
        ..rect()
        ..rect()
        ..rect()
        ..rect()
        ..rect()
        ..rect(),
    );
    final text = find.descendant(of: row(3), matching: find.byType(RichText));
    expect(
      tester.getCenter(cells).dy,
      closeTo(tester.getCenter(text.last).dy, 2),
    );
    // The caret after the seconds blinks.
    final caret = find.byKey(codeGapCaretKey);
    final seen = <bool>{};
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 530));
      seen.add(
        ((paints..rect()) as Matcher).matches(tester.renderObject(caret), {}),
      );
    }
    expect(seen, {true, false});
    expect(tester.getSize(row(5)).height, greaterThan(20));
    expect(
      find.descendant(of: row(5), matching: find.byKey(codeGapKey)),
      findsNothing,
    );
  });

  testWidgets(
    'lyrics without times are a finished file, with nothing to press',
    (tester) async {
      final semantics = tester.ensureSemantics();
      host = LyricsUiHost(
        extra: [
          trackInfoProvider.overrideWith((ref, id) => Stream.value(null)),
        ],
      );
      await host.pump(
        tester,
        PlainLyricsView(
          lyrics: plainLyrics(3, text: (i) => i == 1 ? '' : 'line $i'),
          lineSize: 25,
          sidePadding: 24,
          align: LyricsAlign.start,
          look: CodeLyricsLook(const []),
          column: 400,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(CodeRow), findsNWidgets(3));
      expect(find.byType(InkWell), findsNothing);
      expect(sweep(tester, 0).caret, isNull);
      expect(find.textContaining('.', findRichText: true), findsWidgets);
      expect(
        tester.getSemantics(find.bySemanticsLabel('line 0')),
        isSemantics(isButton: false),
      );
      semantics.dispose();
    },
  );

  testWidgets('the card holds whole rows, whatever its height and text size', (
    tester,
  ) async {
    for (final (room, scale) in [(96.0, 1.0), (96.0, 2.0), (300.0, 1.0)]) {
      host = LyricsUiHost(
        extra: [
          trackInfoProvider.overrideWith((ref, id) => Stream.value(null)),
        ],
      );
      await host.pump(
        tester,
        Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 360,
            child: CodeDeck(
              rows: lyricRows(_lines),
              card: LyricsDeckCard(
                trackId: const TrackId(1),
                lines: _lines,
                index: 0,
                at: 0,
                sung: _lines[0],
                room: room,
                width: 360,
                visible: false,
                big: scale > 1,
                bare: false,
                replies: false,
                original: _lines[0].text,
                readingText: null,
                translated: 'Cô ấy bảo đi',
                pending: false,
                replace: false,
                rtl: null,
                locale: null,
                position: ValueNotifier(_s(8)),
                words: _lines[0].words,
                readingWords: const [],
              ),
            ),
          ),
        ),
        textScale: scale,
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '$room $scale');
      final box = tester.getRect(find.byType(CodeDeck));
      expect(box.height, room);
      // Nobody sees the page: the caret does not blink.
      final on = sweep(tester, 0).caret!.on;
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 530));
        expect(on.value, isTrue, reason: '$room $scale $i');
      }
      if (room > 200) {
        final translation = find.textContaining('Cô ấy', findRichText: true);
        expect(tester.getRect(translation).bottom, lessThan(box.bottom));
      }
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('name, call and code read 3 to 1 on the ground of any cover', (
    tester,
  ) async {
    const covers = <List<Color>?>[
      null,
      [Color(0xFFFF6D00), Color(0xFFFFAB00)],
      [Color(0xFFFFF59D), Color(0xFFFFFFFF)],
      [Color(0xFF7F0000), Color(0xFFB71C1C)],
      [Color(0xFFE53935), Color(0xFF43A047), Color(0xFF1E88E5)],
      [Color(0xFF6A1B9A), Color(0xFFFDD835)],
    ];
    for (final brightness in Brightness.values) {
      for (final (i, cover) in covers.indexed) {
        final scheme = ColorScheme.fromSeed(
          seedColor: cover?.first ?? const Color(0xFF6750A4),
          brightness: brightness,
        );
        final look = CodeLyricsLook(_lines);
        final host = LyricsUiHost(
          extra: [
            trackInfoProvider.overrideWith((ref, id) => Stream.value(null)),
          ],
        );
        await host.pump(
          tester,
          Theme(
            data: ThemeData(colorScheme: scheme),
            child: CoverTintBackground(
              palette: cover,
              child: Column(
                children: [
                  // A sung line, then the one being sung.
                  for (final index in [0, 1])
                    LyricsLine(
                      index: index,
                      line: _lines[index],
                      active: ValueNotifier(1),
                      onTap: () {},
                      size: 25,
                      dim: LyricsDim.light,
                      align: LyricsAlign.start,
                      look: look,
                      trackId: const TrackId(1),
                      column: 400,
                      clock: clock,
                    ),
                ],
              ),
            ),
          ),
          brightness: brightness,
        );
        await tester.pumpAndSettle();
        final paint = KPageGround.maybeOf(tester.element(row(0)))!;
        final grounds = <Color>[
          for (final (j, stop) in paint.stops.indexed) ...[
            Color.alphaBlend(stop, scheme.surface),
            if (j > 0)
              Color.alphaBlend(
                Color.lerp(paint.stops[j - 1], stop, .5)!,
                scheme.surface,
              ),
          ],
        ];
        for (final index in [0, 1]) {
          final band =
              tester
                      .widget<DecoratedBox>(
                        find.descendant(
                          of: row(index),
                          matching: find.byKey(codeRowKey),
                        ),
                      )
                      .decoration
                  as BoxDecoration;
          final head = tester
              .widgetList<Text>(within(index, Text))
              .map((t) => t.textSpan)
              .whereType<TextSpan>()
              .expand((t) => [t, ...?t.children?.whereType<TextSpan>()])
              .firstWhere((t) => t.children?.length == 4);
          final spans = head.children!.cast<TextSpan>();
          final colors = [
            spans[0].style!.color!,
            spans[2].style!.color!,
            head.style!.color!,
          ];
          for (final ground in grounds) {
            final behind = band.color == null
                ? ground
                : Color.alphaBlend(band.color!, ground);
            for (final color in colors) {
              final seen = Color.alphaBlend(
                color.withValues(alpha: index == 0 ? .58 : 1),
                behind,
              );
              expect(
                contrastRatio(seen, behind),
                greaterThanOrEqualTo(3),
                reason: '$brightness cover $i line $index $color on $behind',
              );
            }
          }
        }
        await tester.pumpWidget(const SizedBox());
      }
    }
  });

  testWidgets('a line taller than the card starts at its start, or follows '
      'its caret, a whole row at a time', (tester) async {
    const text =
        'We traded maps for coffee stains and a photograph of somewhere warm';
    final timed = [
      for (var i = 0, from = 0; i < 12; i++)
        LyricWord(_s(i), _s(i + 1), from, from = from + (i < 11 ? 6 : 1)),
    ];
    for (final words in [const <LyricWord>[], timed]) {
      for (final (room, scale) in [(96.0, 1.0), (72.0, 1.0), (96.0, 2.0)]) {
        final line = LyricLine(Duration.zero, text, words: words);
        final host = LyricsUiHost(
          extra: [
            trackInfoProvider.overrideWith((ref, id) => Stream.value(null)),
          ],
        );
        await host.pump(
          tester,
          Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 312,
              child: CodeDeck(
                rows: lyricRows([line]),
                card: LyricsDeckCard(
                  trackId: const TrackId(1),
                  lines: [line],
                  index: 0,
                  at: 0,
                  sung: line,
                  room: room,
                  width: 312,
                  visible: true,
                  big: scale > 1,
                  bare: false,
                  replies: false,
                  original: text,
                  readingText: null,
                  translated: null,
                  pending: false,
                  replace: false,
                  rtl: null,
                  locale: null,
                  position: ValueNotifier(_s(60)),
                  words: words,
                  readingWords: const [],
                ),
              ),
            ),
          ),
          textScale: scale,
        );
        await tester.pump();
        await tester.pump();
        final reason = '${words.length} words, $room at $scale';
        final deck = tester.getRect(find.byType(CodeDeck));
        final clip = tester.widget<ClipRect>(
          find
              .descendant(
                of: find.byType(CodeDeck),
                matching: find.byType(ClipRect),
              )
              .first,
        );
        final bottom = deck.top + clip.clipper!.getClip(deck.size).height;
        final paragraph = tester.renderObject<RenderParagraph>(
          find.descendant(
            of: find.byType(KTextSweep),
            matching: find.byType(RichText),
          ),
        );
        final rows = [
          for (final box in paragraph.getBoxesForSelection(
            const TextSelection(baseOffset: 0, extentOffset: text.length),
            boxHeightStyle: ui.BoxHeightStyle.max,
          ))
            box.toRect().shift(paragraph.localToGlobal(Offset.zero)),
        ];
        for (final row in rows) {
          for (final edge in [deck.top, bottom]) {
            expect(
              row.top < edge - 1 && row.bottom > edge + 1,
              isFalse,
              reason: '$reason: $row cut at $edge',
            );
          }
        }
        if (words.isEmpty) {
          expect(rows.first.top, greaterThan(deck.top), reason: reason);
          // With line times only the caret still blinks.
          final on = tester
              .widget<KTextSweep>(find.byType(KTextSweep))
              .caret!
              .on;
          final seen = <bool>{};
          for (var i = 0; i < 4; i++) {
            await tester.pump(const Duration(milliseconds: 530));
            seen.add(on.value);
          }
          expect(seen, {true, false}, reason: reason);
        } else {
          expect(rows.last.top, greaterThan(deck.top - 1), reason: reason);
          expect(rows.last.bottom, lessThan(bottom + 1), reason: reason);
        }
        await tester.pumpWidget(const SizedBox());
      }
    }
  });

  testWidgets('while the user scrolls, a line to come shows and seeks', (
    tester,
  ) async {
    final browsing = ValueNotifier(KLocateSide.none);
    addTearDown(browsing.dispose);
    await pump(tester, browsing: browsing);
    active.value = 0;
    await tester.pumpAndSettle();
    expect(opacity(tester, 2), 0);
    browsing.value = KLocateSide.below;
    await tester.pumpAndSettle();
    expect(opacity(tester, 2), 0.8);
    await tester.tap(row(2));
    expect(taps, [2]);
    browsing.value = KLocateSide.none;
    await tester.pumpAndSettle();
    expect(opacity(tester, 2), 0);
    await tester.tap(row(2), warnIfMissed: false);
    expect(taps, [2]);
  });

  testWidgets('the quote marks of the words are drawn as the other pair', (
    tester,
  ) async {
    await pump(tester);
    expect(
      find.textContaining('She said “go”', findRichText: true),
      findsOneWidget,
    );
  });

  testWidgets('a replacing translation is the words, the line a comment; a '
      'reading is a comment too', (tester) async {
    await pump(
      tester,
      translation: 'Cô ấy bảo đi',
      replace: true,
      reading: const LineReading(text: 'shi sed go'),
    );
    final words = find.descendant(
      of: within(0, KTextSweep),
      matching: find.textContaining('Cô ấy bảo đi', findRichText: true),
    );
    expect(words, findsOneWidget);
    for (final comment in ['// She said "go"', '// shi sed go']) {
      expect(find.textContaining(comment, findRichText: true), findsOneWidget);
    }
    expect(find.textContaining('// Cô ấy', findRichText: true), findsNothing);
  });

  testWidgets('right to left words and words with readings above them take a '
      'row of their own', (tester) async {
    for (final (text, reading) in [
      ('اللي فات', null),
      ('漢字', const LineReading(ruby: [RubySpan(start: 0, end: 2, text: 'か')])),
    ]) {
      final semantics = tester.ensureSemantics();
      await pump(
        tester,
        lines: [LyricLine(Duration.zero, text)],
        reading: reading,
      );
      active.value = 0;
      await tester.pumpAndSettle();
      final head = find.textContaining('.', findRichText: true).first;
      expect(
        tester.getRect(within(0, KTextSweep).first).top,
        greaterThanOrEqualTo(tester.getRect(head).bottom - 1),
        reason: text,
      );
      expect(find.bySemanticsLabel(text), findsOneWidget);
      semantics.dispose();
      active.value = -1;
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a covered view blinks no caret', (tester) async {
    final shown = ValueNotifier(true);
    addTearDown(shown.dispose);
    await pump(tester, shown: shown);
    active.value = 2;
    await tester.pumpAndSettle();
    shown.value = false;
    await tester.pump();
    final on = sweep(tester, 2).caret!.on;
    final first = on.value;
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 530));
      expect(on.value, first, reason: '$i');
    }
  });

  testWidgets('the code grows no further than to 130 %', (tester) async {
    await pump(tester, textScale: 2);
    final head = tester
        .widgetList<Text>(within(0, Text))
        .map((t) => t.textSpan)
        .whereType<TextSpan>()
        .expand((t) => [t, ...?t.children?.whereType<TextSpan>()])
        .firstWhere((t) => t.children?.length == 4);
    expect(
      const TextScaler.linear(2).scale(head.style!.fontSize!),
      closeTo(25 * 0.56 * 1.3, 0.01),
    );
  });

  testWidgets('a statement closed on its own row: the quote stays with the '
      'words, and the row is typed with the caret when they end', (
    tester,
  ) async {
    for (final (text, reading) in [
      ('اللي فات', null),
      ('漢字', const LineReading(ruby: [RubySpan(start: 0, end: 1, text: 'か')])),
    ]) {
      active = ValueNotifier(-1);
      clock = ValueNotifier(Duration.zero);
      await pump(
        tester,
        lines: [
          LyricLine(
            Duration.zero,
            text,
            words: [LyricWord(Duration.zero, _s(2), 0, text.length)],
          ),
        ],
        reading: reading,
      );
      active.value = 0;
      await tester.pumpAndSettle();
      final sweeps = within(0, KTextSweep);
      expect(sweeps, findsNWidgets(2), reason: text);
      final words = tester.renderObject<RenderParagraph>(
        find
            .descendant(of: sweeps.first, matching: find.byType(RichText))
            .first,
      );
      expect(words.text.toPlainText(), endsWith('"'), reason: text);
      expect(find.text(');'), findsOneWidget, reason: text);
      bool caret(int i) =>
          tester.widget<KTextSweep>(sweeps.at(i)).caret!.on.value;
      expect(
        tester.widget<KTextSweep>(sweeps.last).spans.single.start,
        _s(2),
        reason: text,
      );
      expect((caret(0), caret(1)), (true, false), reason: text);
      clock.value = _s(3);
      await tester.pump();
      expect((caret(0), caret(1)), (false, true), reason: text);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets("comments are as the mockup's and follow the user's sizes", (
    tester,
  ) async {
    double sizeOf(String text) {
      final rich = tester.widget<RichText>(
        find.textContaining(text, findRichText: true),
      );
      // The line's own span, under the default style of the text.
      final own = (rich.text as TextSpan).children!.single as TextSpan;
      return own.style!.fontSize!;
    }

    await pump(
      tester,
      translation: 'Cô ấy bảo đi',
      reading: const LineReading(text: 'shi sed go'),
    );
    expect(sizeOf('// Cô ấy'), closeTo(14, 0.01));
    expect(sizeOf('// shi sed'), closeTo(14, 0.01));
    await host.container
        .read(translationSizeProvider.notifier)
        .set(TranslationSize.large);
    await host.container
        .read(readingSizeProvider.notifier)
        .set(ReadingSize.small);
    await tester.pumpAndSettle();
    expect(sizeOf('// Cô ấy'), closeTo(14 * 0.75 / 0.62, 0.01));
    expect(sizeOf('// shi sed'), closeTo(14 * 0.42 / 0.5, 0.01));
  });

  testWidgets('a statement set beside its call stays on that row', (
    tester,
  ) async {
    await pump(
      tester,
      width: 393,
      lines: [for (var n = 1; n <= 30; n++) LyricLine(_s(n), 'a' * n)],
    );
    var beside = 0;
    for (var i = 0; i < 30; i++) {
      final head = find.descendant(
        of: row(i),
        matching: find.textContaining('song.', findRichText: true),
      );
      final words = tester.getRect(within(i, KTextSweep));
      if (words.top - tester.getRect(head).top > 10) continue;
      beside++;
      expect(words.height, lessThan(20 * 1.45 * 1.5), reason: '${i + 1}');
    }
    expect(beside, greaterThan(3));
  });

  testWidgets('a caret stopped while dark stands shown', (tester) async {
    final shown = ValueNotifier(true);
    addTearDown(shown.dispose);
    await pump(tester, shown: shown);
    active.value = 2;
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 500));
    final on = sweep(tester, 2).caret!.on;
    expect(on.value, isFalse);
    shown.value = false;
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(sweep(tester, 2).caret!.on.value, isTrue);
  });

  testWidgets('comments stand right under right to left words, and large text '
      'indents nothing', (tester) async {
    await pump(
      tester,
      lines: const [LyricLine(Duration.zero, 'اللي فات')],
      translation: 'Đã qua',
    );
    final comment = find.textContaining('// Đã qua', findRichText: true);
    expect(tester.widget<RichText>(comment).textAlign, TextAlign.right);
    await tester.pumpWidget(const SizedBox());

    final long = [_lines[1]];
    await pump(tester, lines: long, textScale: 2);
    final head = find.textContaining('song.', findRichText: true);
    final opening = find.descendant(
      of: row(0),
      matching: find.textContaining(RegExp(r'^"$'), findRichText: true),
    );
    expect(
      tester.getTopLeft(opening).dx,
      closeTo(tester.getTopLeft(head).dx, 0.5),
    );
  });

  testWidgets('the credit under lyrics without times keeps its margin', (
    tester,
  ) async {
    host = LyricsUiHost(
      extra: [trackInfoProvider.overrideWith((ref, id) => Stream.value(null))],
    );
    await host.pump(
      tester,
      PlainLyricsView(
        lyrics: Lyrics(
          lines: const [LyricLine(Duration.zero, 'one')],
          synced: false,
          origin: LyricsOrigin.online,
          online: const OnlineLyricsRef(
            providerId: 'somewhere',
            providerName: 'Somewhere',
            remoteId: '1',
            how: OnlineHow.auto,
          ),
        ),
        lineSize: 25,
        sidePadding: 24,
        align: LyricsAlign.start,
        look: CodeLyricsLook(const []),
        column: 400,
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .getTopLeft(find.textContaining('Somewhere', findRichText: true))
          .dx,
      greaterThanOrEqualTo(24),
    );
  });

  testWidgets('on a wide screen a row is pressed only within its column', (
    tester,
  ) async {
    await pump(tester, width: 1200);
    active.value = 0;
    await tester.pumpAndSettle();
    final well = tester.getRect(
      find.descendant(of: row(0), matching: find.byType(InkWell)),
    );
    expect(well.width, 760);
    expect(well.center.dx, 600);
    await tester.tapAt(Offset(100, well.center.dy));
    expect(taps, isEmpty);
    await tester.tapAt(Offset(300, well.center.dy));
    expect(taps, [0]);
  });

  testWidgets('a script the code font lacks is written in the font of the '
      'list', (tester) async {
    for (final (text, own) in [
      ('Đêm ơi, một người', true),
      ('اللي فات', false),
      ('Ночь', false),
    ]) {
      await pump(
        tester,
        lines: [LyricLine(Duration.zero, text)],
        translation: text,
      );
      final app = Theme.of(tester.element(row(0)))
          .textTheme
          .bodyLarge!
          .fontFamily;
      for (final found in [
        find.descendant(of: row(0), matching: find.byType(KTextSweep)).first,
        find.textContaining('// ', findRichText: true),
      ]) {
        final rich = tester.widget<RichText>(
          found.evaluate().single.widget is RichText
              ? found
              : find
                    .descendant(of: found, matching: find.byType(RichText))
                    .first,
        );
        final span = (rich.text as TextSpan).children!.first as TextSpan;
        expect(
          span.style!.fontFamily,
          own ? codeFontFamily : app,
          reason: text,
        );
      }
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a skin brings its templates, face and colours', (tester) async {
    await pump(
      tester,
      skin: const LyricsSpec(
        kind: LyricsSkinKind.code,
        font: LyricsSkinFont.vt323,
        code: LyricsCode(
          light: _dark,
          statement: (head: r'$ {fn} ', open: '"', close: '"', tail: ';'),
          comment: (before: '# ', after: ''),
          functions: ['shout'],
          numbers: false,
          activeLine: CodeActiveLine.marker,
        ),
      ),
      translation: 'Đi đi',
    );
    active.value = 0;
    await tester.pumpAndSettle();

    expect(find.byKey(codeNumberKey), findsNothing);
    // The colours of a skin do not follow the ground of the page.
    expect(within(0, KGroundColors<CodeColors>), findsNothing);
    final head = find.textContaining(r'$ shout', findRichText: true);
    expect(head, findsNWidgets(_lines.where((l) => !l.isGap).length));
    expect(find.textContaining('# Đi đi', findRichText: true), findsOneWidget);
    final words = tester.widget<RichText>(
      find.descendant(
        of: find.descendant(of: row(0), matching: find.byType(KTextSweep)),
        matching: find.byType(RichText),
      ),
    );
    final style = (words.text as TextSpan).children!.first as TextSpan;
    expect(style.style!.fontFamily, 'HilodyTerm');
    expect(style.style!.fontSize, 25 * 1.08);
    expect(style.style!.color, const Color(0xFFF0F0F0));
    // The marker lies behind the words, so it shows as far as they are typed.
    final spans = style.children!.cast<TextSpan>();
    expect(spans.first.style!.backgroundColor, const Color(0xFF303030));
    // The closing quote would vanish on a marker of its own colour.
    expect(spans[1].style!.backgroundColor, Colors.transparent);
    expect(spans[2].style!.backgroundColor, Colors.transparent);
    final painter =
        tester.widget<CustomPaint>(find.byKey(codeGroundKey)).painter!
            as CodeGroundPainter;
    expect(painter.grounds, const [Color(0xFF101010)]);
  });

  testWidgets('a marker lies behind words with readings, not behind the '
      'readings', (tester) async {
    active.value = 0;
    await pump(
      tester,
      lines: const [LyricLine(Duration.zero, '漢字')],
      reading: const LineReading(ruby: [RubySpan(start: 0, end: 2, text: 'か')]),
      skin: const LyricsSpec(
        kind: LyricsSkinKind.code,
        code: LyricsCode(light: _dark, activeLine: CodeActiveLine.marker),
      ),
    );
    final words = find.byType(KRubyText);
    expect(
      tester.widget<KRubyText>(words).style!.backgroundColor,
      const Color(0xFF303030),
    );
    final reading = tester.widget<RichText>(
      find.descendant(of: words, matching: find.text('か', findRichText: true)),
    );
    expect(reading.text.style!.backgroundColor, Colors.transparent);
  });

  testWidgets('the colours of a skin are lifted to read on its texture too', (
    tester,
  ) async {
    active.value = 0;
    await skinned(
      tester,
      const LyricsCode(
        light: (
          background: [0x000000],
          text: 0xFFFFFF,
          primary: null,
          secondary: null,
          function: null,
          // 3.3 to 1 on the ground, 2.6 to 1 on a dot.
          code: SkinRgbColor(0x606060),
          comment: null,
          accent: null,
          line: null,
          pattern: 0x202020,
        ),
        texture: CodeTexture.dots,
      ),
    );
    final quote = tester.widget<Text>(
      find.descendant(of: row(0), matching: find.text('"')),
    );
    expect(
      contrastRatio(quote.style!.color!, const Color(0xFF202020)),
      greaterThanOrEqualTo(3),
    );
  });

  testWidgets('the ground is painted once, whatever line is sung', (
    tester,
  ) async {
    await pump(
      tester,
      skin: const LyricsSpec(
        kind: LyricsSkinKind.code,
        code: LyricsCode(light: _dark, texture: CodeTexture.scanlines),
      ),
    );
    final before = CodeGroundPainter.paints;
    for (final line in [0, 1, 2]) {
      active.value = line;
      clock.value = _lines[line].time;
      await tester.pumpAndSettle();
    }
    // What draws around it paints again: the ground keeps its own layer.
    tester.renderObject(find.byType(CodeGround)).markNeedsPaint();
    await tester.pump();
    expect(CodeGroundPainter.paints, before);
  });

  testWidgets('about one sung line in three has a picture, and no row grows '
      'for it', (tester) async {
    final image = await tester.runAsync(
      () => createTestImage(width: 8, height: 8),
    );
    final lines = [for (var i = 0; i < 12; i++) LyricLine(_s(i), 'la $i')];
    const skin = LyricsSpec(
      kind: LyricsSkinKind.code,
      code: LyricsCode(pictures: ['assets/a.png']),
    );
    List<double> tall() => [
      for (var i = 0; i < 12; i++) tester.getSize(row(i)).height,
    ];
    // The last one is sung: with no clock it stands typed, as the others.
    active.value = 11;
    await pump(tester, lines: lines, skin: skin, art: const {});
    expect(find.byType(RawImage), findsNothing);
    final before = tall();
    await tester.pumpWidget(const SizedBox());

    await pump(tester, lines: lines, skin: skin, art: {'assets/a.png': image!});
    final pictured = [
      for (var i = 0; i < 12; i++)
        if ((codeHash('la $i') >> 5) % 3 == 0) i,
    ];
    expect(pictured, isNotEmpty);
    expect(find.byType(RawImage), findsNWidgets(pictured.length));
    expect(tall(), before);
  });

  testWidgets('a skin glows only once the line is typed, and no row grows', (
    tester,
  ) async {
    await pump(
      tester,
      skin: const LyricsSpec(
        kind: LyricsSkinKind.code,
        code: LyricsCode(glow: 4),
      ),
    );
    List<Shadow>? glow() {
      final words = tester.widget<RichText>(
        find
            .descendant(
              of: within(0, KTextSweep),
              matching: find.byType(RichText),
            )
            .first,
      );
      return ((words.text as TextSpan).children!.first as TextSpan)
          .style!
          .shadows;
    }

    active.value = 0;
    final before = heights(tester);
    for (final (at, lit) in [(500, false), (2999, false), (3000, true)]) {
      clock.value = Duration(milliseconds: at);
      await tester.pumpAndSettle();
      expect(glow(), lit ? hasLength(1) : isNull, reason: '$at');
      expect(heights(tester), before);
    }
    // Sought back into the line: it goes again.
    clock.value = _s(1);
    await tester.pumpAndSettle();
    expect(glow(), isNull);
  });

  testWidgets('a still picture of a skin needs nothing of the app', (
    tester,
  ) async {
    final look = CodeLyricsLook(
      _lines,
      skin: const LyricsSpec(
        kind: LyricsSkinKind.code,
        code: LyricsCode(light: _dark),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Material(
          child: look.stillPicture(
            LyricsLine(
              index: 0,
              line: _lines.first,
              active: ValueNotifier(0),
              onTap: () {},
              size: 20,
              dim: LyricsDim.light,
              align: LyricsAlign.style,
              look: look,
              column: 368,
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.byKey(codeGroundKey), findsOneWidget);
  });

  testWidgets('a picture waits for the sung line to be typed, and takes only '
      'the room left on its last row', (tester) async {
    final image = await tester.runAsync(
      () => createTestImage(width: 8, height: 8),
    );
    const code = LyricsCode(
      statement: (head: '', open: '"', close: '"', tail: ''),
      pictures: ['assets/a.png'],
    );
    Future<void> line(String text) async {
      await tester.pumpWidget(const SizedBox());
      await skinned(
        tester,
        code,
        art: {'assets/a.png': image!},
        lines: [
          LyricLine(
            Duration.zero,
            text,
            words: [LyricWord(Duration.zero, _s(2), 0, text.length)],
          ),
        ],
      );
    }

    active.value = 0;
    // One row, filled to its end; then the same letters over two rows.
    await line(pictured(15));
    clock.value = _s(3);
    await tester.pumpAndSettle();
    expect(find.byType(RawImage), findsNothing);

    clock.value = _s(1);
    await line(pictured(20));
    expect(find.byType(RawImage), findsNothing);
    final before = tester.getSize(row(0)).height;
    clock.value = _s(2);
    await tester.pumpAndSettle();
    expect(find.byType(RawImage), findsOneWidget);
    expect(tester.getSize(row(0)).height, before);
  });

  testWidgets('a picture taller than the closing row is not cut', (
    tester,
  ) async {
    final image = await tester.runAsync(
      () => createTestImage(width: 8, height: 8),
    );
    active.value = 0;
    await pump(
      tester,
      lines: [LyricLine(Duration.zero, pictured(3))],
      reading: const LineReading(ruby: [RubySpan(start: 0, end: 1, text: 'k')]),
      skin: const LyricsSpec(
        kind: LyricsSkinKind.code,
        code: LyricsCode(pictures: ['assets/a.png']),
      ),
      art: {'assets/a.png': image!},
    );
    final picture = find.byType(RawImage);
    final stack = find
        .ancestor(of: picture, matching: find.byType(Stack))
        .first;
    expect(
      tester.getTopLeft(picture).dy,
      lessThan(tester.getTopLeft(stack).dy),
    );
    expect(tester.widget<Stack>(stack).clipBehavior, Clip.none);
  });

  testWidgets('no picture with large text or right to left words', (
    tester,
  ) async {
    final image = await tester.runAsync(
      () => createTestImage(width: 8, height: 8),
    );
    active.value = 0;
    for (final (text, scale) in [
      (pictured(2), 2.0),
      (pictured(2, first: 0x628), 1.0),
    ]) {
      await pump(
        tester,
        textScale: scale,
        lines: [LyricLine(Duration.zero, text)],
        skin: const LyricsSpec(
          kind: LyricsSkinKind.code,
          code: LyricsCode(
            statement: (head: '', open: '"', close: '"', tail: ');'),
            pictures: ['assets/a.png'],
          ),
        ),
        art: {'assets/a.png': image!},
      );
      expect(find.byType(RawImage), findsNothing, reason: '$text $scale');
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('the sung line on the card has no picture', (tester) async {
    final image = await tester.runAsync(
      () => createTestImage(width: 8, height: 8),
    );
    final line = LyricLine(Duration.zero, pictured(3));
    host = LyricsUiHost(
      extra: [trackInfoProvider.overrideWith((ref, id) => Stream.value(null))],
    );
    await host.pump(
      tester,
      CodeArtScope(
        images: {'assets/a.png': image!},
        child: CodeDeck(
          drawing: CodeDrawing.of(
            const LyricsSpec(
              kind: LyricsSkinKind.code,
              code: LyricsCode(pictures: ['assets/a.png']),
            ),
          ),
          rows: lyricRows([line]),
          card: LyricsDeckCard(
            trackId: const TrackId(1),
            lines: [line],
            index: 0,
            at: 0,
            sung: line,
            room: 300,
            width: 360,
            visible: true,
            big: false,
            bare: false,
            replies: false,
            original: line.text,
            readingText: null,
            translated: null,
            pending: false,
            replace: false,
            rtl: null,
            locale: null,
            position: ValueNotifier(_s(60)),
            words: const [],
            readingWords: const [],
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(RawImage), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('on ruled paper every part of a row is whole lines tall', (
    tester,
  ) async {
    active.value = 0;
    await skinned(
      tester,
      const LyricsCode(light: _dark, texture: CodeTexture.ruled),
      translation: 'Đi đi',
    );
    // 25 sp, 0.8 of it, rows 1.45 tall.
    const step = 29.0;
    for (var i = 0; i < _lines.length; i++) {
      if (_lines[i].isGap) continue;
      final height = tester.getSize(row(i)).height;
      final whole = (height / step).round() * step;
      expect(height, closeTo(whole, .5), reason: 'line $i');
    }
    expect(
      find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is CodeRuledPainter,
      ),
      findsWidgets,
    );
  });

  testWidgets('the indent guide stands 6 dp in and pushes no word', (
    tester,
  ) async {
    Offset words() => tester.getTopLeft(within(1, KTextSweep).first);
    await skinned(tester, const LyricsCode(light: _dark));
    final bare = words();
    await tester.pumpWidget(const SizedBox());
    await skinned(
      tester,
      const LyricsCode(light: _dark, texture: CodeTexture.guides),
    );
    expect(words(), bare);
    final guide = tester.widget<CustomPaint>(
      find.descendant(
        of: row(1),
        matching: find.byWidgetPredicate(
          (w) => w is CustomPaint && w.painter is CodeGuidePainter,
        ),
      ),
    );
    expect((guide.painter! as CodeGuidePainter).x, 6);
  });

  testWidgets('line numbers not sung are of the code colour, and the focus '
      'ring is of the accent', (tester) async {
    active.value = 1;
    await skinned(
      tester,
      const LyricsCode(
        light: (
          background: [0x101010],
          text: 0xF0F0F0,
          primary: null,
          secondary: null,
          function: null,
          code: SkinRgbColor(0x909090),
          comment: null,
          accent: SkinRgbColor(0x40C0A0),
          line: 0x303030,
          pattern: null,
        ),
      ),
    );
    Color number(int i) => tester
        .widget<Text>(
          find.descendant(of: row(i), matching: find.byKey(codeNumberKey)),
        )
        .style!
        .color!;
    expect(number(0), const Color(0xFF909090));
    expect(number(1), const Color(0xFFF0F0F0));
    // One to come, its words not shown.
    expect(number(2), const Color(0xFF909090));

    tester.widget<InkWell>(within(1, InkWell)).onFocusChange!(true);
    await tester.pump();
    final ring = tester
        .widgetList<DecoratedBox>(within(1, DecoratedBox))
        .where((b) => b.position == DecorationPosition.foreground)
        .map((b) => (b.decoration as BoxDecoration).border)
        .whereType<Border>()
        .single;
    expect(ring.top.color, const Color(0xFF40C0A0));
  });

  testWidgets('a sung line fades no further than the skin colours allow', (
    tester,
  ) async {
    active.value = 2;
    await skinned(
      tester,
      const LyricsCode(
        light: (
          background: [0x000000],
          // 4.6 to 1: at 58 % it would read 2 to 1.
          text: 0x767676,
          primary: null,
          secondary: null,
          function: null,
          code: null,
          comment: null,
          accent: null,
          line: null,
          pattern: null,
        ),
      ),
    );
    expect(opacity(tester, 0), greaterThan(.75));
  });

  testWidgets('a right to left line without a closing row keeps its caret '
      'once sung', (tester) async {
    active.value = 0;
    clock.value = _s(9);
    await skinned(
      tester,
      const LyricsCode(
        statement: (head: r'$ {fn} ', open: '"', close: '"', tail: ''),
      ),
      still: true,
      lines: [
        LyricLine(
          Duration.zero,
          'مرحبا',
          words: [LyricWord(Duration.zero, _s(2), 0, 5)],
        ),
      ],
    );
    expect(sweep(tester, 0).caret!.on.value, isTrue);
  });

  testWidgets('names the words themselves hold are shown as they are', (
    tester,
  ) async {
    active.value = 0;
    await pump(tester, lines: [LyricLine(Duration.zero, 'a {fn} b {artist}')]);
    expect(
      find.textContaining('a {fn} b {artist}', findRichText: true),
      findsOneWidget,
    );
  });

  testWidgets('a pill rounds the sung line', (tester) async {
    active.value = 0;
    await skinned(
      tester,
      const LyricsCode(light: _dark, activeLine: CodeActiveLine.pill),
    );
    final pill =
        tester
                .widget<DecoratedBox>(
                  find.descendant(of: row(0), matching: find.byKey(codeRowKey)),
                )
                .decoration
            as BoxDecoration;
    expect(pill.borderRadius, const BorderRadius.all(Radius.circular(16)));
    expect(pill.color, const Color(0xFF303030));
  });

  testWidgets('each shape of caret, and its picture', (tester) async {
    final image = await tester.runAsync(
      () => createTestImage(width: 8, height: 8),
    );
    final blink = CodeBlink();
    addTearDown(blink.dispose);
    void Function(Canvas) caret(CodeCaretShape shape, [ui.Image? picture]) {
      final made = codeCaret(
        blink,
        Colors.red,
        clock: null,
        end: null,
        closing: false,
        moved: (_, _) {},
        shape: shape,
        fontSize: 20,
        image: picture,
      );
      return (canvas) => made.paint(
        canvas,
        const Rect.fromLTWH(50, 0, 0, 30),
        TextDirection.ltr,
      );
    }

    Object drawn(double width, double top, double height) =>
        paints..rect(rect: Rect.fromLTWH(51, top, width, height));
    expect(caret(CodeCaretShape.bar), drawn(3, 30 * .08, 30 * .84));
    expect(caret(CodeCaretShape.block), drawn(20 * .42, 30 * .14, 30 * .76));
    expect(caret(CodeCaretShape.underline), drawn(20 * .55, 30 * .92 - 3, 3));
    expect(caret(CodeCaretShape.bar, image), paints..drawImageRect());
  });

  test('the ground paints what stands still of each texture, again only when '
      'it changes', () {
    CodeGroundPainter ground(CodeTexture? texture, [int colour = 0]) =>
        CodeGroundPainter(
          grounds: [Color(0xFF000000 | colour)],
          texture: texture,
          pattern: const Color(0xFF202020),
        );
    void Function(Canvas) drawn(CodeTexture texture) =>
        (canvas) => ground(texture).paint(canvas, const Size(100, 100));
    // In the middle of its tile.
    expect(drawn(CodeTexture.dots), paints..circle(x: 14, y: 14, radius: 3));
    expect(drawn(CodeTexture.halo), paints..circle(x: 0, y: 0, radius: 1));
    expect(
      drawn(CodeTexture.scanlines),
      paints
        ..rect()
        ..rect(rect: const Rect.fromLTWH(0, 0, 100, 1)),
    );
    expect(ground(null).shouldRepaint(ground(null)), isFalse);
    expect(ground(null, 1).shouldRepaint(ground(null)), isTrue);
    expect(
      ground(CodeTexture.dots).shouldRepaint(ground(CodeTexture.halo)),
      isTrue,
    );
  });
}

const LyricsCodeColours _dark = (
  background: [0x101010],
  text: 0xF0F0F0,
  primary: null,
  secondary: null,
  function: null,
  code: null,
  comment: null,
  accent: null,
  line: 0x303030,
  pattern: 0x202020,
);
