import 'dart:ui' show Tristate;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/finders.dart';
import '../support/host.dart';

enum _Bar { wave, flat }

const _options = [
  KPreviewOption<_Bar>(
    value: _Bar.wave,
    preview: SizedBox(height: 40),
    title: 'Dạng sóng',
    caption: 'Vẽ theo âm thanh của bài.',
  ),
  KPreviewOption<_Bar>(
    value: _Bar.flat,
    preview: SizedBox(height: 40),
    title: 'Thanh phẳng',
    caption: 'Một thanh đơn giản.',
  ),
];

Widget _group(_Bar selected, ValueChanged<_Bar> onChanged) =>
    KPreviewCardGroup<_Bar>(
      options: _options,
      selected: selected,
      onChanged: onChanged,
    );

void main() {
  testWidgets('only the chosen card reports selected, as a radio group', (
    tester,
  ) async {
    useWindow(tester, const Size(500, 800));
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(host(_group(_Bar.wave, (_) {})));
    expect(bySelected('Dạng sóng'), findsOneWidget);
    expect(bySelected('Thanh phẳng'), findsNothing);
    expect(
      tester.getSemantics(find.byType(KSeekStyleCard).first),
      matchesSemantics(
        label: 'Dạng sóng',
        hint: 'Vẽ theo âm thanh của bài.',
        isSelected: true,
        hasSelectedState: true,
        isInMutuallyExclusiveGroup: true,
        isFocusable: true,
        hasTapAction: true,
      ),
    );
    handle.dispose();
  });

  testWidgets('a tap chooses the other card', (tester) async {
    useWindow(tester, const Size(500, 800));
    final chosen = <_Bar>[];
    await tester.pumpWidget(host(_group(_Bar.wave, chosen.add)));
    await tester.tap(find.text('Thanh phẳng'));
    expect(chosen, [_Bar.flat]);
  });

  testWidgets('arrow keys move the choice and the focus', (tester) async {
    useWindow(tester, const Size(500, 800));
    var selected = _Bar.wave;
    late StateSetter set;
    await tester.pumpWidget(
      host(
        StatefulBuilder(
          builder: (context, setState) {
            set = setState;
            return _group(selected, (v) => set(() => selected = v));
          },
        ),
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(selected, _Bar.flat);
    expect(bySelected('Thanh phẳng'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(selected, _Bar.flat, reason: 'stops at the last card');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(selected, _Bar.wave);
  });

  /// Number of cards on the first row of six cards in a window of [size].
  Future<int> firstRowCount(
    WidgetTester tester,
    Size size, {
    double textScale = 1,
  }) async {
    useWindow(tester, size);
    await tester.pumpWidget(
      host(
        KPreviewCardGroup<int>(
          options: [
            for (var i = 0; i < 6; i++)
              KPreviewOption<int>(
                value: i,
                preview: const SizedBox(height: 20),
                title: 'Kiểu $i',
                caption: 'Chú thích $i',
              ),
          ],
          selected: 0,
          onChanged: (_) {},
        ),
        textScale: textScale,
      ),
    );
    final top = tester.getTopLeft(find.text('Kiểu 0')).dy;
    var count = 0;
    for (var i = 0; i < 6; i++) {
      if (tester.getTopLeft(find.text('Kiểu $i')).dy == top) count++;
    }
    expect(tester.takeException(), isNull);
    return count;
  }

  testWidgets('mobile shell: two columns, also on a wide phone', (
    tester,
  ) async {
    expect(await firstRowCount(tester, const Size(400, 900)), 2);
    expect(await firstRowCount(tester, const Size(1100, 900)), 2);
  });

  testWidgets('desktop shell: three columns', (tester) async {
    expect(await firstRowCount(tester, const Size(1200, 900)), 3);
    expect(await firstRowCount(tester, const Size(1600, 900)), 3);
  });

  testWidgets('text scale 200 % or more: one column on both shells', (
    tester,
  ) async {
    expect(await firstRowCount(tester, const Size(400, 900), textScale: 2), 1);
    expect(await firstRowCount(tester, const Size(1400, 900), textScale: 2), 1);
    expect(
      await firstRowCount(tester, const Size(400, 900), textScale: 1.9),
      2,
    );
  });

  testWidgets('two options on the desktop shell fill one row of two columns', (
    tester,
  ) async {
    useWindow(tester, const Size(1400, 900));
    await tester.pumpWidget(host(_group(_Bar.wave, (_) {})));
    final wave = tester.getSize(find.text('Dạng sóng')).width;
    expect(
      tester.getTopLeft(find.text('Thanh phẳng')).dx,
      greaterThan(tester.getTopLeft(find.text('Dạng sóng')).dx + wave),
    );
    expect(
      tester.getTopLeft(find.text('Thanh phẳng')).dx,
      lessThan(1400 / 2 + 40),
    );
  });

  for (final (name, brightness, scale) in hostVariants) {
    testWidgets('renders without overflow ($name), 200 % too', (tester) async {
      useWindow(tester, const Size(360, 800));
      await tester.pumpWidget(
        host(
          _group(_Bar.flat, (_) {}),
          brightness: brightness,
          textScale: scale,
        ),
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(host(_group(_Bar.flat, (_) {}), textScale: 2));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the preview sits in a lighter inset well, not selectable', (
    tester,
  ) async {
    useWindow(tester, const Size(500, 800));
    await tester.pumpWidget(host(_group(_Bar.wave, (_) {})));
    final card = tester.getRect(
      find.ancestor(
        of: find.text('Dạng sóng'),
        matching: find.byType(KSeekStyleCard),
      ),
    );
    final wells = find.descendant(
      of: find.byType(KPreviewCardGroup<_Bar>),
      matching: find.byWidgetPredicate(
        (w) =>
            w is DecoratedBox &&
            w.decoration is BoxDecoration &&
            (w.decoration as BoxDecoration).borderRadius == KRadius.md,
      ),
    );
    expect(wells, findsWidgets);
    final well = tester.getRect(wells.first);
    expect(well.left, greaterThan(card.left));
    expect(well.right, lessThan(card.right));
    expect(bySelected('Dạng sóng'), findsOneWidget);
  });

  testWidgets('animations off: the choice shows at once', (tester) async {
    useWindow(tester, const Size(500, 800));
    await tester.pumpWidget(
      host(_group(_Bar.wave, (_) {}), reduceMotion: true),
    );
    await tester.pumpWidget(
      host(_group(_Bar.flat, (_) {}), reduceMotion: true),
    );
    expect(bySelected('Thanh phẳng'), findsOneWidget);
    for (final scale in tester.widgetList<AnimatedScale>(
      find.byType(AnimatedScale),
    )) {
      expect(scale.duration, Duration.zero);
    }
  });

  testWidgets('a changed option count rebuilds without errors', (tester) async {
    useWindow(tester, const Size(500, 800));
    Widget group(int n) => host(
      KPreviewCardGroup<int>(
        options: [
          for (var i = 0; i < n; i++)
            KPreviewOption<int>(
              value: i,
              preview: const SizedBox(height: 20),
              title: 'Kiểu $i',
              caption: 'Chú thích $i',
            ),
        ],
        selected: 0,
        onChanged: (_) {},
      ),
    );
    await tester.pumpWidget(group(3));
    await tester.pumpWidget(group(4));
    await tester.pumpWidget(group(2));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Kiểu 3'), findsNothing);
    expect(bySelected('Kiểu 0'), findsOneWidget);
  });

  bool cardHasFocus(WidgetTester tester, String title) {
    final card = find.ancestor(
      of: find.text(title),
      matching: find.byType(KSeekStyleCard),
    );
    return tester.widget<KSeekStyleCard>(card.first).focusNode!.hasPrimaryFocus;
  }

  testWidgets('Tab visits every card in order, chosen or not', (tester) async {
    useWindow(tester, const Size(500, 800));
    await tester.pumpWidget(host(_group(_Bar.flat, (_) {})));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(cardHasFocus(tester, 'Dạng sóng'), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(cardHasFocus(tester, 'Thanh phẳng'), isTrue);
    expect(cardHasFocus(tester, 'Dạng sóng'), isFalse);
  });

  testWidgets('keyboard focus shows the ring, pointer focus does not', (
    tester,
  ) async {
    useWindow(tester, const Size(500, 800));
    addTearDown(
      () => FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.automatic,
    );
    await tester.pumpWidget(host(_group(_Bar.wave, (_) {})));
    int visibleRings() => tester
        .widgetList<KFocusRing>(find.byType(KFocusRing))
        .where((r) => r.visible)
        .length;
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(visibleRings(), 1);
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTouch;
    await tester.pump();
    expect(visibleRings(), 0);
  });

  testWidgets('arrows on a choosing group leave the scroll offset alone', (
    tester,
  ) async {
    useWindow(tester, const Size(500, 220));
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      host(
        SingleChildScrollView(
          controller: controller,
          child: Column(
            children: [
              const SizedBox(height: 600),
              KPreviewCardGroup<int>(
                options: [
                  for (var i = 0; i < 4; i++)
                    KPreviewOption<int>(
                      value: i,
                      preview: const SizedBox(height: 60),
                      title: 'Kiểu $i',
                      caption: 'Chú thích $i',
                    ),
                ],
                selected: 0,
                onChanged: (_) {},
              ),
              const SizedBox(height: 600),
            ],
          ),
        ),
      ),
    );
    // Focus the first card, then scroll to somewhere else.
    final first = Focus.of(tester.element(find.text('Kiểu 0')), scopeOk: true);
    first.requestFocus();
    await tester.pumpAndSettle();
    controller.jumpTo(250);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(controller.offset, 250);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(controller.offset, 250);
  });

  testWidgets('with chooseOnArrows off the arrow keys only move focus', (
    tester,
  ) async {
    useWindow(tester, const Size(500, 800));
    final chosen = <_Bar>[];
    await tester.pumpWidget(
      host(
        KPreviewCardGroup<_Bar>(
          options: _options,
          selected: _Bar.wave,
          onChanged: chosen.add,
          chooseOnArrows: false,
        ),
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(chosen, isEmpty);
    final handle = tester.ensureSemantics();
    expect(
      tester
              .getSemantics(find.byType(KSeekStyleCard).last)
              .getSemanticsData()
              .flagsCollection
              .isFocused ==
          Tristate.isTrue,
      isTrue,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(chosen, [_Bar.flat]);
    handle.dispose();
  });

  testWidgets(
    'rows with a status line keep equal card height, rows without stay shorter, and the add tile matches its sibling card',
    (tester) async {
      useWindow(tester, const Size(400, 900));
      await tester.pumpWidget(
        host(
          KPreviewCardGroup<int>(
            options: const [
              KPreviewOption<int>(
                value: 0,
                preview: SizedBox(height: 56),
                title: 'Card 0',
              ),
              KPreviewOption<int>(
                value: 1,
                preview: SizedBox(height: 56),
                title: 'Card 1',
                status: 'Có bản mới',
              ),
              KPreviewOption<int>(
                value: 2,
                preview: SizedBox(height: 56),
                title: 'Card 2',
              ),
              KPreviewOption<int>(
                value: 3,
                preview: SizedBox(height: 56),
                title: 'Card 3',
              ),
              KPreviewOption<int>(
                value: 4,
                preview: SizedBox(height: 56),
                title: 'Card 4',
              ),
            ],
            selected: 0,
            onChanged: (_) {},
            addAction: KPreviewAddAction(
              label: 'Thêm',
              semanticLabel: 'Thêm từ cửa hàng',
              onTap: () {},
            ),
          ),
        ),
      );

      double cardHeight(String title) => tester
          .getSize(
            find.ancestor(
              of: find.text(title),
              matching: find.byType(KSeekStyleCard),
            ),
          )
          .height;

      final h0 = cardHeight('Card 0');
      final h1 = cardHeight('Card 1');
      final h2 = cardHeight('Card 2');
      final h3 = cardHeight('Card 3');
      final h4 = cardHeight('Card 4');
      final addHeight = tester
          .getSize(find.bySemanticsLabel('Thêm từ cửa hàng'))
          .height;

      expect(h0, h1, reason: 'sibling card in a status row stretches to match');
      expect(h2, h3);
      expect(
        h2,
        lessThan(h0),
        reason: 'a row without a status line stays shorter',
      );
      expect(addHeight, h4, reason: 'add tile matches its sibling card height');
    },
  );

  testWidgets('add tile alone on its row matches the measured card height', (
    tester,
  ) async {
    Widget buildGroup({double textScale = 1}) => host(
      KPreviewCardGroup<int>(
        options: const [
          KPreviewOption<int>(
            value: 0,
            preview: SizedBox(height: 56),
            title: 'Card 0',
          ),
          KPreviewOption<int>(
            value: 1,
            preview: SizedBox(height: 56),
            title: 'Card 1',
          ),
        ],
        selected: 0,
        onChanged: (_) {},
        addAction: KPreviewAddAction(
          label: 'Thêm',
          semanticLabel: 'Thêm từ cửa hàng',
          onTap: () {},
        ),
      ),
      textScale: textScale,
    );

    useWindow(tester, const Size(400, 900));
    await tester.pumpWidget(buildGroup());
    final cardH1 = tester
        .getSize(
          find.ancestor(
            of: find.text('Card 1'),
            matching: find.byType(KSeekStyleCard),
          ),
        )
        .height;
    final addH1 = tester
        .getSize(find.bySemanticsLabel('Thêm từ cửa hàng'))
        .height;
    expect(addH1, cardH1);

    await tester.pumpWidget(buildGroup(textScale: 2));
    final cardH2 = tester
        .getSize(
          find.ancestor(
            of: find.text('Card 1'),
            matching: find.byType(KSeekStyleCard),
          ),
        )
        .height;
    final addH2 = tester
        .getSize(find.bySemanticsLabel('Thêm từ cửa hàng'))
        .height;
    expect(addH2, cardH2);
  });
}
