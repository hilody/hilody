import 'dart:io';

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:hilody_ui/src/widgets/setup/k_seek_style_card_parts.dart'
    show SeekStyleOptionsMark;
import 'package:material_ui/material_ui.dart';

import '../support/finders.dart';
import '../support/host.dart';

enum _Kind { bars, wave, flat }

/// A group of three cards: the first and last may be the fallback, the
/// middle one needs the waveform. The chosen card shows the ⚙ mark.
class _Harness extends StatefulWidget {
  const _Harness({this.initial = _Kind.bars, this.longName = false});

  final _Kind initial;
  final bool longName;

  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> {
  late _Kind selected = widget.initial;
  final fallback = _Kind.flat;
  final reopened = <_Kind>[];
  final longPressed = <_Kind>[];

  KPreviewOption<_Kind> _option(_Kind kind, String title) =>
      KPreviewOption<_Kind>(
        value: kind,
        preview: const SizedBox(height: 40),
        title: title,
        caption: 'Mô tả',
        fallback: fallback == kind,
        fallbackLabel: 'Kiểu dự phòng',
        selectedHint: '$title, đang dùng. Chạm để tuỳ chỉnh',
        onReselect: () => reopened.add(kind),
        onLongPress: () => longPressed.add(kind),
      );

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      child: KPreviewCardGroup<_Kind>(
        selected: selected,
        onChanged: (v) => setState(() => selected = v),
        options: [
          _option(_Kind.bars, widget.longName ? 'Vạch rất dài' * 6 : 'Vạch'),
          _option(_Kind.wave, 'Dạng sóng'),
          _option(_Kind.flat, 'Thanh phẳng'),
        ],
      ),
    );
  }
}

_HarnessState _state(WidgetTester tester) =>
    tester.state<_HarnessState>(find.byType(_Harness));

/// The card that holds primary focus ('' when none does).
String stop(WidgetTester tester) {
  final focus = FocusManager.instance.primaryFocus;
  final cards = tester.widgetList<KSeekStyleCard>(find.byType(KSeekStyleCard));
  for (final card in cards) {
    if (card.focusNode == focus) return 'card ${card.title}';
  }
  return 'other';
}

/// Presses Tab until [wanted] holds focus (at most a few times).
Future<void> tabTo(WidgetTester tester, String wanted) async {
  for (var i = 0; i < 8; i++) {
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    if (stop(tester) == wanted) return;
  }
  fail('Tab never reached "$wanted"');
}

Finder _inCard(String title, Finder what) => find.descendant(
  of: find.ancestor(
    of: find.text(title),
    matching: find.byType(KSeekStyleCard),
  ),
  matching: what,
);

Finder _star(String title) =>
    _inCard(title, find.byIcon(KIcons.fallbackStarFilled));

Finder _options(String title) => _inCard(title, find.byIcon(KIcons.customise));

void main() {
  testWidgets('semantics: chosen card says how to customise it', (
    tester,
  ) async {
    useWindow(tester, const Size(500, 900));
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(host(const _Harness()));
    expect(bySemanticsSelected('Vạch'), findsOneWidget);
    expect(bySemanticsSelected('Thanh phẳng'), findsNothing);
    expect(
      tester.getSemantics(find.byType(KSeekStyleCard).first),
      matchesSemantics(
        label: 'Vạch',
        hint: 'Vạch, đang dùng. Chạm để tuỳ chỉnh. Mô tả',
        isSelected: true,
        hasSelectedState: true,
        isInMutuallyExclusiveGroup: true,
        isFocusable: true,
        hasTapAction: true,
        hasLongPressAction: true,
      ),
    );
    // The ★ card says so, and it is no node of its own.
    expect(
      tester.getSemantics(find.byType(KSeekStyleCard).last),
      matchesSemantics(
        label: 'Thanh phẳng',
        hint: 'Kiểu dự phòng. Mô tả',
        hasSelectedState: true,
        isInMutuallyExclusiveGroup: true,
        isFocusable: true,
        hasTapAction: true,
        hasLongPressAction: true,
      ),
    );
    handle.dispose();
  });

  testWidgets('exactly one ⚙ (chosen card) and one ★, no button inside', (
    tester,
  ) async {
    useWindow(tester, const Size(500, 900));
    await tester.pumpWidget(host(const _Harness()));
    expect(find.byIcon(KIcons.customise), findsOneWidget);
    expect(_options('Vạch'), findsOneWidget);
    expect(find.byIcon(KIcons.fallbackStarFilled), findsOneWidget);
    expect(_star('Thanh phẳng'), findsOneWidget);
    expect(find.byType(KIconButton), findsNothing);
    // The ★ sits before the title, the ⚙ after it.
    expect(
      tester.getRect(_star('Thanh phẳng')).right,
      lessThanOrEqualTo(tester.getRect(find.text('Thanh phẳng')).left + 0.5),
    );
    expect(
      tester.getRect(_options('Vạch')).left,
      greaterThanOrEqualTo(tester.getRect(find.text('Vạch')).right - 0.5),
    );
  });

  testWidgets('choosing another card moves the ⚙; ★ stays', (tester) async {
    useWindow(tester, const Size(500, 900));
    await tester.pumpWidget(host(const _Harness()));
    await tester.tap(find.text('Thanh phẳng'));
    await tester.pump();
    expect(_state(tester).selected, _Kind.flat);
    expect(find.byIcon(KIcons.customise), findsOneWidget);
    expect(_options('Thanh phẳng'), findsOneWidget);
    expect(_star('Thanh phẳng'), findsOneWidget);
  });

  testWidgets('Tab walks card to card, nothing in between', (tester) async {
    useWindow(tester, const Size(500, 900));
    await tester.pumpWidget(host(const _Harness()));
    final stops = <String>[];
    for (var i = 0; i < 3; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      stops.add(stop(tester));
    }
    expect(stops, ['card Vạch', 'card Dạng sóng', 'card Thanh phẳng']);
    expect(_state(tester).selected, _Kind.bars, reason: 'Tab never chooses');
  });

  testWidgets('arrow keys on a card move the choice', (tester) async {
    useWindow(tester, const Size(500, 900));
    await tester.pumpWidget(host(const _Harness(initial: _Kind.wave)));
    await tabTo(tester, 'card Dạng sóng');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(_state(tester).selected, _Kind.bars);
  });

  testWidgets('Enter and Space on the chosen card reopen it', (tester) async {
    useWindow(tester, const Size(500, 900));
    await tester.pumpWidget(host(const _Harness(initial: _Kind.wave)));
    await tabTo(tester, 'card Dạng sóng');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(_state(tester).selected, _Kind.wave);
    expect(_state(tester).reopened, [_Kind.wave]);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(_state(tester).reopened, [_Kind.wave, _Kind.wave]);
  });

  testWidgets('Enter and Space on an unselected card select it', (
    tester,
  ) async {
    useWindow(tester, const Size(500, 900));
    await tester.pumpWidget(host(const _Harness()));
    await tabTo(tester, 'card Dạng sóng');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(_state(tester).selected, _Kind.wave);
    await tabTo(tester, 'card Thanh phẳng');
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(_state(tester).selected, _Kind.flat);
    expect(_state(tester).reopened, isEmpty);
  });

  testWidgets('a tap on an unchosen card chooses it', (tester) async {
    useWindow(tester, const Size(500, 900));
    await tester.pumpWidget(host(const _Harness()));
    await tester.tap(find.text('Dạng sóng'));
    await tester.pump();
    expect(_state(tester).selected, _Kind.wave);
    expect(_state(tester).reopened, isEmpty);
  });

  testWidgets('re-tapping the chosen card fires the reselect callback', (
    tester,
  ) async {
    useWindow(tester, const Size(500, 900));
    await tester.pumpWidget(host(const _Harness()));
    await tester.tap(find.text('Vạch'));
    await tester.pump();
    expect(_state(tester).reopened, [_Kind.bars]);
    expect(_state(tester).selected, _Kind.bars);
  });

  testWidgets(
    'long-pressing any card fires onLongPress without changing selection',
    (tester) async {
      useWindow(tester, const Size(500, 900));
      await tester.pumpWidget(host(const _Harness()));
      await tester.longPress(find.text('Dạng sóng'));
      await tester.pump();
      expect(_state(tester).longPressed, [_Kind.wave]);
      expect(_state(tester).selected, _Kind.bars);
    },
  );

  testWidgets('every card is as tall as the others, with or without marks', (
    tester,
  ) async {
    useWindow(tester, const Size(500, 900));
    await tester.pumpWidget(host(const _Harness()));
    final heights = {
      for (final c in tester.widgetList(find.byType(KSeekStyleCard)))
        tester.getSize(find.byWidget(c)).height,
    };
    expect(heights, hasLength(1));
  });

  testWidgets(
    '200 % text, long name: one line with …, marks keep their place',
    (tester) async {
      useWindow(tester, const Size(400, 900));
      await tester.pumpWidget(
        host(const _Harness(longName: true), textScale: 2),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      final cards = find.byType(KSeekStyleCard);
      expect(
        tester.getTopLeft(cards.at(1)).dx,
        tester.getTopLeft(cards.at(0)).dx,
        reason: 'one column',
      );
      final long = find.text('Vạch rất dài' * 6);
      final title = tester.widget<Text>(long);
      expect(title.maxLines, 1);
      expect(title.overflow, TextOverflow.ellipsis);
      final card = tester.getRect(cards.first);
      final mark = tester.getRect(_options('Vạch rất dài' * 6));
      final text = tester.getRect(long);
      expect(mark.right, lessThanOrEqualTo(card.right));
      expect(mark.left, greaterThanOrEqualTo(text.right - 0.5));
      expect(mark.size, const Size.square(seekStyleOptionsSize));
      expect(
        mark.center.dy,
        closeTo(text.center.dy, 1),
        reason: 'on the title line',
      );
      // The ★ of another card keeps its size at 200 % too.
      expect(
        tester.getSize(_star('Thanh phẳng')),
        const Size.square(seekStyleStarSize),
      );
    },
  );

  testWidgets('renders in light, dark and with animations off', (tester) async {
    useWindow(tester, const Size(500, 900));
    for (final (_, brightness, scale) in hostVariants) {
      await tester.pumpWidget(
        host(const _Harness(), brightness: brightness, textScale: scale),
      );
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(host(const _Harness(), reduceMotion: true));
    expect(tester.takeException(), isNull);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('cards of a row are as tall as each other whatever the '
        'caption length (text x$scale)', (tester) async {
      useWindow(tester, const Size(400, 1200));
      KPreviewOption<int> option(int v, String caption) => KPreviewOption<int>(
        value: v,
        preview: const SizedBox(height: 40),
        title: 'Kiểu $v',
        caption: caption,
        fallbackLabel: 'Kiểu dự phòng',
        selectedHint: 'Kiểu $v, đang dùng',
        onReselect: () {},
      );
      await tester.pumpWidget(
        host(
          SingleChildScrollView(
            child: KPreviewCardGroup<int>(
              selected: 0,
              onChanged: (_) {},
              options: [
                option(0, 'Ngắn'),
                option(
                  1,
                  scale == 1 ? 'Mô tả hơi dài hơn thường lệ' : 'Mô tả dài hơn',
                ),
                option(2, 'Ngắn'),
                option(3, 'Ngắn'),
              ],
            ),
          ),
          textScale: scale,
        ),
      );
      final cards = find.byType(KSeekStyleCard);
      final first = tester.getSize(cards.at(0)).height;
      expect(tester.getSize(cards.at(1)).height, first);
      expect(tester.getSize(cards.at(2)).height, first);
      expect(tester.takeException(), isNull);
    });
  }

  for (final scale in [1.0, 2.0]) {
    testWidgets('a caption of three or more lines is clamped to two with an '
        'ellipsis and the card keeps its height (text x$scale)', (
      tester,
    ) async {
      useWindow(tester, const Size(400, 1600));
      final long = List.filled(40, 'mô tả rất dài').join(' ');
      KPreviewOption<int> option(int v, String caption) => KPreviewOption<int>(
        value: v,
        preview: const SizedBox(height: 40),
        title: 'Kiểu $v',
        caption: caption,
        fallbackLabel: 'Kiểu dự phòng',
        selectedHint: 'Kiểu $v, đang dùng',
        onReselect: () {},
      );
      await tester.pumpWidget(
        host(
          SingleChildScrollView(
            child: KPreviewCardGroup<int>(
              selected: 0,
              onChanged: (_) {},
              options: [
                option(0, 'Một\nHai'),
                option(1, long),
                option(2, 'Ngắn'),
              ],
            ),
          ),
          textScale: scale,
        ),
      );
      final cards = find.byType(KSeekStyleCard);
      final twoLines = tester.getSize(cards.at(0)).height;
      expect(tester.getSize(cards.at(1)).height, twoLines);
      expect(tester.getSize(cards.at(2)).height, twoLines);

      final caption = find.descendant(
        of: cards.at(1),
        matching: find.byWidgetPredicate(
          (w) => w is Text && w.data == long,
          skipOffstage: false,
        ),
      );
      final text = tester.widget<Text>(caption);
      expect(text.maxLines, 2);
      expect(text.overflow, TextOverflow.ellipsis);
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(of: caption, matching: find.byType(RichText)),
      );
      expect(paragraph.didExceedMaxLines, isTrue);
      expect(tester.takeException(), isNull);
    });
  }

  group('customisable false and no caption', () {
    Widget card({
      required bool customisable,
      required bool selected,
      String? caption,
      bool reduceMotion = false,
    }) => host(
      Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 200,
          child: KSeekStyleCard(
            preview: const SizedBox(height: 40),
            title: 'Cột',
            caption: caption,
            customisable: customisable,
            selected: selected,
            onTap: () {},
          ),
        ),
      ),
      reduceMotion: reduceMotion,
    );

    Border? border(WidgetTester tester) {
      final box = tester.widget<DecoratedBox>(
        find
            .descendant(
              of: find.byType(KSeekStyleCard),
              matching: find.byType(DecoratedBox),
            )
            .first,
      );
      final shape = (box.decoration as ShapeDecoration).shape;
      return Border.fromBorderSide((shape as RoundedRectangleBorder).side);
    }

    double tickOpacity(WidgetTester tester) => tester
        .widget<AnimatedOpacity>(
          find.ancestor(
            of: find.byType(KCheckMark),
            matching: find.byType(AnimatedOpacity),
          ),
        )
        .opacity;

    testWidgets(
      'chosen: tick on the name line, no options mark, 2 px primary',
      (tester) async {
        await tester.pumpWidget(card(customisable: false, selected: true));
        await tester.pumpAndSettle();
        expect(find.byType(SeekStyleOptionsMark), findsNothing);
        expect(byCheckState(KCheckState.on), findsOneWidget);
        final mark = tester.getRect(find.byType(KCheckMark));
        final name = tester.getRect(find.text('Cột'));
        expect(mark.size, const Size(18, 18));
        expect(mark.left, greaterThanOrEqualTo(name.right));
        final cardRect = tester.getRect(find.byType(KSeekStyleCard));
        expect(mark.right, lessThan(cardRect.right));
        expect(mark.right, greaterThan(cardRect.right - 20));
        final b = border(tester)!.top;
        expect(b.width, 2);
        expect(
          b.color,
          Theme.of(tester.element(find.text('Cột'))).colorScheme.primary,
        );
      },
    );

    testWidgets('not chosen: no mark and 1 px outlineVariant border', (
      tester,
    ) async {
      await tester.pumpWidget(card(customisable: false, selected: false));
      await tester.pumpAndSettle();
      expect(tickOpacity(tester), 0, reason: 'no ring when not chosen');
      final b = border(tester)!.top;
      expect(b.width, 1);
      expect(
        b.color,
        Theme.of(tester.element(find.text('Cột'))).colorScheme.outlineVariant,
      );
    });

    testWidgets('the border never moves the card', (tester) async {
      await tester.pumpWidget(card(customisable: false, selected: false));
      final off = tester.getSize(find.byType(KSeekStyleCard));
      final title = tester.getTopLeft(find.text('Cột'));
      await tester.pumpWidget(card(customisable: false, selected: true));
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(KSeekStyleCard)), off);
      expect(tester.getTopLeft(find.text('Cột')), title);
    });

    testWidgets('customisable keeps the options mark and no border', (
      tester,
    ) async {
      await tester.pumpWidget(card(customisable: true, selected: true));
      expect(find.byType(SeekStyleOptionsMark), findsOneWidget);
      await tester.pumpWidget(card(customisable: true, selected: false));
      expect(border(tester)!.top.color, const Color(0x00000000));
    });

    testWidgets('a null caption reserves no lines and adds no hint', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(card(customisable: false, selected: false));
      final bare = tester.getSize(find.byType(KSeekStyleCard)).height;
      expect(tester.getSemantics(find.byType(KSeekStyleCard)).hint, isEmpty);
      await tester.pumpWidget(
        card(customisable: false, selected: false, caption: 'Mô tả'),
      );
      expect(
        tester.getSize(find.byType(KSeekStyleCard)).height,
        greaterThan(bare + 20),
      );
      handle.dispose();
    });

    testWidgets('reduced motion: the tick is there at once', (tester) async {
      await tester.pumpWidget(
        card(customisable: false, selected: true, reduceMotion: true),
      );
      expect(tickOpacity(tester), 1);
    });
  });

  group('plain card names in the real picker widths', () {
    setUpAll(() async {
      // The test font is far wider than the bundled one: load the real face.
      final loader = FontLoader('Nunito');
      for (final f in ['Regular', 'Medium', 'Bold']) {
        final bytes = File('../../assets/fonts/Nunito-$f.ttf')
            .readAsBytesSync();
        loader.addFont(Future.value(ByteData.sublistView(bytes)));
      }
      await loader.load();
    });

    const names = [
      ('Trên bìa', 'Cột số, không bìa'),
      ('On the cover', 'Number column, no cover'),
    ];
    // (label, group width, compact): the 344 panel and a 360 phone sheet.
    const places = [
      ('desktop panel', 344.0 - 24, true),
      ('phone sheet', 328.0, false),
    ];

    Widget group(
      double width,
      bool compact,
      String chosen,
      List<String> titles, {
      double textScale = 1,
    }) => host(
      Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: width,
          child: KPreviewCardGroup<String>(
            compact: compact,
            selected: chosen,
            onChanged: (_) {},
            options: [
              for (final n in titles)
                KPreviewOption<String>(
                  value: n,
                  preview: const SizedBox(height: 40),
                  title: n,
                  customisable: false,
                ),
            ],
          ),
        ),
      ),
      textScale: textScale,
    );

    double cardHeight(WidgetTester tester) =>
        tester.getSize(find.byType(KSeekStyleCard).first).height;

    for (final scale in [1.0, 1.5]) {
      for (final (place, width, compact) in places) {
        for (final (a, b) in names) {
          for (final chosen in [a, b]) {
            testWidgets('$place, "$a" / "$b", "$chosen" chosen, text x$scale', (
              tester,
            ) async {
              await tester.pumpWidget(
                group(width, compact, chosen, [a, b], textScale: scale),
              );
              await tester.pumpAndSettle();
              expect(tester.takeException(), isNull);
              for (final element in find.byType(RichText).evaluate()) {
                final text = (element.widget as RichText).text.toPlainText();
                if (text != a && text != b) continue;
                final paragraph = element.renderObject! as RenderParagraph;
                expect(paragraph.didExceedMaxLines, isFalse, reason: text);
                // The whole name is painted: every laid-out line box sits
                // inside the paragraph, and the paragraph inside its card.
                final boxes = paragraph.getBoxesForSelection(
                  TextSelection(baseOffset: 0, extentOffset: text.length),
                );
                final bottom = boxes
                    .map((x) => x.bottom)
                    .reduce((m, v) => v > m ? v : m);
                expect(bottom, lessThanOrEqualTo(paragraph.size.height + 0.5));
                final rect =
                    paragraph.localToGlobal(Offset.zero) & paragraph.size;
                final card = find
                    .ancestor(
                      of: find.byWidget(element.widget),
                      matching: find.byType(KSeekStyleCard),
                    )
                    .first;
                final cardRect = tester.getRect(card);
                expect(cardRect.contains(rect.topLeft), isTrue, reason: text);
                expect(
                  cardRect.contains(rect.bottomRight - const Offset(.5, .5)),
                  isTrue,
                  reason: text,
                );
              }
              final before = cardHeight(tester);
              await tester.pumpWidget(
                group(width, compact, chosen == a ? b : a, [
                  a,
                  b,
                ], textScale: scale),
              );
              await tester.pumpAndSettle();
              expect(
                cardHeight(tester),
                before,
                reason: 'choosing: same height',
              );
            });
          }
        }
      }
    }

    testWidgets('plain cards stack one per row, each as wide as the group', (
      tester,
    ) async {
      await tester.pumpWidget(
        group(328, false, 'Trên bìa', ['Trên bìa', 'Cột số, không bìa']),
      );
      await tester.pumpAndSettle();
      final a = tester.getRect(find.byType(KSeekStyleCard).first);
      final b = tester.getRect(find.byType(KSeekStyleCard).last);
      expect(a.width, 328);
      expect(b.width, 328);
      expect(b.top, greaterThan(a.bottom), reason: 'one column');
    });

    testWidgets('a name takes one line at the real widths', (tester) async {
      for (final (_, width, compact) in places) {
        for (final (a, b) in names) {
          await tester.pumpWidget(group(width, compact, a, [a, b]));
          await tester.pumpAndSettle();
          final line = tester.getSize(find.text(a)).height;
          expect(tester.getSize(find.text(b)).height, line, reason: b);
        }
      }
    });

    test('the plain look has no unreadable state', () {
      expect(
        () => KSeekStyleCard(
          preview: const SizedBox(),
          title: 'x',
          selected: false,
          customisable: false,
          unreadable: true,
          onTap: () {},
        ),
        throwsAssertionError,
      );
      expect(
        () => KPreviewOption<int>(
          value: 1,
          preview: const SizedBox(),
          title: 'x',
          customisable: false,
          unreadable: true,
        ),
        throwsAssertionError,
      );
    });
  });

  group('fill and padding of the two looks', () {
    Widget card({required bool customisable, Brightness? brightness}) => host(
      Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 300,
          child: KSeekStyleCard(
            preview: const SizedBox(key: Key('pic'), height: 20, width: 1000),
            title: 'Cột',
            customisable: customisable,
            selected: false,
            onTap: () {},
          ),
        ),
      ),
      brightness: brightness ?? Brightness.light,
    );

    Color fill(WidgetTester tester) {
      final box = tester.widget<DecoratedBox>(
        find
            .descendant(
              of: find.byType(KSeekStyleCard),
              matching: find.byType(DecoratedBox),
            )
            .first,
      );
      return (box.decoration as ShapeDecoration).color!;
    }

    ColorScheme scheme(WidgetTester tester) =>
        Theme.of(tester.element(find.byType(KSeekStyleCard))).colorScheme;

    for (final b in Brightness.values) {
      testWidgets(
        'seek look: surfaceContainerLow card, picture 12 in (${b.name})',
        (tester) async {
          await tester.pumpWidget(card(customisable: true, brightness: b));
          expect(fill(tester), scheme(tester).surfaceContainerLow);
          final dx =
              tester.getRect(find.byKey(const Key('pic'))).left -
              tester.getRect(find.byType(KSeekStyleCard)).left;
          // 12 padding, in the well.
          expect(dx, closeTo(12, 0.1));
        },
      );

      testWidgets('plain look: surface card, picture 10 in (${b.name})', (
        tester,
      ) async {
        await tester.pumpWidget(card(customisable: false, brightness: b));
        expect(fill(tester), scheme(tester).surface);
        final dx =
            tester.getRect(find.byKey(const Key('pic'))).left -
            tester.getRect(find.byType(KSeekStyleCard)).left;
        expect(dx, closeTo(10, 0.1));
      });
    }

    for (final selected in [false, true]) {
      testWidgets(
        'plain look at 0.8 text scale (selected: $selected) lays out cleanly',
        (tester) async {
          await tester.pumpWidget(
            host(
              Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 300,
                  child: KSeekStyleCard(
                    preview: const SizedBox(height: 20),
                    title: 'Plain title',
                    customisable: false,
                    selected: selected,
                    onTap: () {},
                  ),
                ),
              ),
              textScale: 0.8,
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        },
      );
    }
  });
}
