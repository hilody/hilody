import 'dart:ui' show Tristate;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:hilody_ui/src/widgets/collections/k_menu_row.dart';
import 'package:material_ui/material_ui.dart';

import '../support/fit.dart';
import '../support/host.dart';
import '../support/scaled_host.dart';

KMenuPage _page({List<String>? log, int filler = 0, bool footer = true}) {
  void note(String s) => log?.add(s);
  return KMenuPage(
    header: const Text('Header'),
    groups: [
      [
        KMenuRow(title: 'Play', icon: KIcons.play, onTap: () => note('play')),
        KMenuRow(
          title: 'Shuffle',
          icon: KIcons.shuffle,
          onTap: () => note('shuffle'),
        ),
      ],
      const [],
      [
        KMenuRow(
          title: 'Soon',
          icon: KIcons.playlistAdd,
          soonLabel: 'Coming soon',
          onTap: () => note('soon'),
        ),
        KMenuRow(
          title: 'Gone',
          subtitle: 'No album',
          enabled: false,
          onTap: () => note('gone'),
        ),
        KMenuRow(
          title: 'Ask',
          proLabel: 'PRO',
          icon: KIcons.ai,
          onTap: () => note('ask'),
        ),
        KMenuRow(
          title: 'Remove',
          danger: true,
          shortcutLabel: 'Delete',
          icon: KIcons.delete,
          onTap: () => note('remove'),
        ),
        KMenuRow(
          title: 'Artists',
          subtitle: '2 artists',
          chipsExpanded: true,
          chips: [
            KMenuChip(label: 'Ann', onTap: () => note('ann')),
            KMenuChip(label: 'Bob', onTap: () => note('bob')),
          ],
        ),
        KMenuRow(
          title: 'Folder',
          trailing: KMenuTrailing(
            icon: KIcons.openInNew,
            tooltip: 'Open in file manager',
            onPressed: () => note('reveal'),
          ),
        ),
        KMenuRow(
          title: 'Advanced',
          icon: KIcons.advanced,
          opens: KMenuPage(
            title: 'Advanced page',
            groups: [
              [KMenuRow(title: 'Deep', onTap: () => note('deep'))],
            ],
          ),
        ),
        for (var i = 0; i < filler; i++) KMenuRow(title: 'Filler $i'),
      ],
    ],
    footer: footer
        ? [
            KMenuButton(
              label: 'Play next',
              icon: KIcons.playlistPlay,
              onPressed: () => note('next'),
            ),
            KMenuButton(
              label: 'Add to queue',
              icon: KIcons.queueMusic,
              onPressed: () => note('queue'),
            ),
          ]
        : const [],
  );
}

Widget _opener(KMenuPage page, {bool viaKeyboard = false}) => Builder(
  builder: (context) => Align(
    alignment: Alignment.topLeft,
    child: TextButton(
      onPressed: () => showKLayeredMenu(
        context,
        root: page,
        backTooltip: 'Back',
        viaKeyboard: viaKeyboard,
      ),
      child: const Text('open'),
    ),
  ),
);

Future<void> _open(WidgetTester tester) async {
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  _tileTests();
  for (final (name, brightness, scale) in hostVariants) {
    for (final (shell, size) in [
      ('mobile', const Size(400, 800)),
      ('desktop', const Size(1300, 900)),
    ]) {
      testWidgets('renders on $shell ($name)', (tester) async {
        useWindow(tester, size);
        await tester.pumpWidget(
          host(_opener(_page()), brightness: brightness, textScale: scale),
        );
        await _open(tester);
        for (final t in [
          'Header',
          'Play',
          'Soon',
          'Coming soon',
          'PRO',
          'Delete',
          'Ann',
        ]) {
          expect(find.text(t), findsOneWidget, reason: t);
        }
        expect(find.text('Play next'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('mobile is a bottom sheet at 75 % of the window', (tester) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(host(_opener(_page(filler: 40))));
    await _open(tester);
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.byType(Dialog), findsNothing);
    expect(tester.getSize(find.byType(BottomSheet)).height, 600);
    expect(
      find.text('Play next'),
      findsOneWidget,
      reason: 'footer stays pinned',
    );
  });

  testWidgets('mobile sheet fills 75 % and rests on the window bottom', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(host(_opener(_page(filler: 40))));
    await _open(tester);
    final rect = tester.getRect(find.byType(BottomSheet));
    expect(rect.height, 600);
    expect(rect.bottom, 800);
  });

  testWidgets('mobile sheet ignores the keyboard inset', (tester) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(host(_opener(_page(filler: 40))));
    await _open(tester);
    final listBefore = tester.getSize(find.byType(Scrollable).last).height;
    await tester.tap(find.text('Play'));
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.resetViewInsets);
    await _open(tester);
    final rect = tester.getRect(find.byType(BottomSheet));
    expect(rect.height, 600);
    expect(rect.bottom, 800);
    expect(tester.getSize(find.byType(Scrollable).last).height, listBefore);
  });

  // Bottom inset the last row must stay out of, per way a phone reports it:
  // (padding, view padding, gesture insets) in dp (the test window is 1:1).
  const bottomCases =
      <String, (FakeViewPadding, FakeViewPadding, FakeViewPadding, double)>{
        'button navigation': (
          FakeViewPadding(bottom: 48),
          FakeViewPadding(bottom: 48),
          FakeViewPadding(),
          48,
        ),
        'view padding only': (
          FakeViewPadding(),
          FakeViewPadding(bottom: 40),
          FakeViewPadding(),
          40,
        ),
        'gesture insets only': (
          FakeViewPadding(),
          FakeViewPadding(),
          FakeViewPadding(bottom: 30),
          30,
        ),
        // MIUI full-screen gestures report nothing: the floor gap remains.
        'nothing reported': (
          FakeViewPadding(),
          FakeViewPadding(),
          FakeViewPadding(),
          0,
        ),
      };
  for (final entry in bottomCases.entries) {
    testWidgets(
      'mobile sheet keeps its last row off the bottom: ${entry.key}',
      (tester) async {
        useWindow(tester, const Size(400, 800));
        final (padding, viewPadding, gestures, inset) = entry.value;
        tester.view.padding = padding;
        tester.view.viewPadding = viewPadding;
        tester.view.systemGestureInsets = gestures;
        addTearDown(tester.view.resetPadding);
        addTearDown(tester.view.resetViewPadding);
        addTearDown(tester.view.resetSystemGestureInsets);
        await tester.pumpWidget(host(_opener(_page(footer: false))));
        await _open(tester);
        // Scroll to the very end: the last row rests on the bottom padding.
        await tester.scrollUntilVisible(
          find.text('Advanced'),
          200,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.drag(find.byType(ListView), const Offset(0, -2000));
        await tester.pumpAndSettle();
        final last = tester.getRect(find.text('Advanced'));
        expect(last.bottom, lessThanOrEqualTo(800 - inset - KSpace.x6));
        // The last row is tappable, not covered by the bar.
        await tester.tap(find.text('Advanced'));
        await tester.pumpAndSettle();
        expect(find.text('Advanced page'), findsOneWidget);
      },
    );
  }

  testWidgets('desktop is a 440 wide dialog of at most 640 on a 45 % barrier', (
    tester,
  ) async {
    useWindow(tester, const Size(1300, 900));
    await tester.pumpWidget(host(_opener(_page(filler: 40))));
    await _open(tester);
    final surface = find
        .descendant(of: find.byType(Dialog), matching: find.byType(Material))
        .first;
    final size = tester.getSize(surface);
    expect(size.width, 440);
    expect(size.height, lessThanOrEqualTo(640));
    expect(find.byType(BottomSheet), findsNothing);
    final barrier = tester
        .widgetList<ModalBarrier>(find.byType(ModalBarrier))
        .map((b) => b.color)
        .whereType<Color>()
        .last;
    expect(barrier.a, closeTo(0.45, 0.01));
    expect(
      tester.getCenter(surface),
      const Offset(650, 450),
      reason: 'centred in the window',
    );
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('footer labels wrap in full on a 360 dp phone at x$scale', (
      tester,
    ) async {
      useWindow(tester, const Size(360, 800));
      final log = <String>[];
      final page = KMenuPage(
        groups: [
          [KMenuRow(title: 'Play')],
        ],
        footer: [
          KMenuButton(
            label: 'Phát tiếp theo',
            icon: KIcons.playlistPlay,
            onPressed: () => log.add('next'),
          ),
          KMenuButton(
            label: 'Thêm vào hàng đợi',
            icon: KIcons.queueMusic,
            onPressed: () => log.add('queue'),
          ),
        ],
      );
      await tester.pumpWidget(scaledHost(_opener(page), textScale: scale));
      await _open(tester);
      for (final label in ['Phát tiếp theo', 'Thêm vào hàng đợi']) {
        expectTextsFit(
          tester,
          find.ancestor(
            of: find.text(label),
            matching: find.byType(FilledButton),
          ),
        );
      }
      expect(tester.takeException(), isNull);
      final heights = [
        for (final label in ['Phát tiếp theo', 'Thêm vào hàng đợi'])
          tester
              .getSize(
                find.ancestor(
                  of: find.text(label),
                  matching: find.byType(FilledButton),
                ),
              )
              .height,
      ];
      expect(heights[0], heights[1], reason: 'buttons keep equal height');
      await tester.tap(find.text('Thêm vào hàng đợi'));
      await tester.pumpAndSettle();
      expect(log, ['queue']);
      expect(find.byType(BottomSheet), findsNothing);
    });
  }

  testWidgets('a chosen row closes the menu, then runs', (tester) async {
    useWindow(tester, const Size(1300, 900));
    final log = <String>[];
    bool? menuStillRoutedWhenRan;
    final page = KMenuPage(
      groups: [
        [
          KMenuRow(
            title: 'Play',
            onTap: () {
              log.add('play');
              menuStillRoutedWhenRan = Navigator.of(
                tester.element(find.text('open')),
                rootNavigator: true,
              ).canPop();
            },
          ),
        ],
      ],
    );
    await tester.pumpWidget(host(_opener(page)));
    await _open(tester);
    await tester.tap(find.text('Play'));
    await tester.pumpAndSettle();
    expect(log, ['play']);
    expect(menuStillRoutedWhenRan, isFalse);
    expect(find.byType(Dialog), findsNothing);
  });

  testWidgets('footer buttons, chips and trailing buttons close and run', (
    tester,
  ) async {
    useWindow(tester, const Size(1300, 900));
    final log = <String>[];
    await tester.pumpWidget(host(_opener(_page(log: log))));
    for (final (tap, expected) in [
      (find.text('Play next'), 'next'),
      (find.text('Add to queue'), 'queue'),
      (find.text('Bob'), 'bob'),
      (find.byIcon(KIcons.openInNew), 'reveal'),
    ]) {
      await _open(tester);
      await tester.tap(tap);
      await tester.pumpAndSettle();
      expect(log.last, expected);
      expect(find.byType(Dialog), findsNothing);
    }
  });

  testWidgets('dimmed and disabled rows are inert', (tester) async {
    useWindow(tester, const Size(1300, 900));
    final log = <String>[];
    await tester.pumpWidget(host(_opener(_page(log: log))));
    await _open(tester);
    await tester.tap(find.text('Soon'));
    await tester.tap(find.text('Gone'));
    await tester.pumpAndSettle();
    expect(log, isEmpty);
    expect(find.byType(Dialog), findsOneWidget);
    expect(find.text('No album'), findsOneWidget);
  });

  testWidgets('a row with chips folds and unfolds them', (tester) async {
    useWindow(tester, const Size(1300, 900));
    await tester.pumpWidget(host(_opener(_page())));
    await _open(tester);
    expect(find.text('Ann'), findsOneWidget);
    await tester.tap(find.text('Artists'));
    await tester.pumpAndSettle();
    expect(find.text('Ann'), findsNothing);
    await tester.tap(find.text('Artists'));
    await tester.pumpAndSettle();
    expect(find.text('Ann'), findsOneWidget);
  });

  testWidgets('the danger row uses the error colour', (tester) async {
    useWindow(tester, const Size(1300, 900));
    await tester.pumpWidget(host(_opener(_page())));
    await _open(tester);
    final scheme = buildHilodyTheme(brightness: Brightness.light).colorScheme;
    expect(tester.widget<Text>(find.text('Remove')).style!.color, scheme.error);
  });

  testWidgets('a sub-page keeps the parent visible; the arrow goes back', (
    tester,
  ) async {
    useWindow(tester, const Size(1300, 900));
    final log = <String>[];
    await tester.pumpWidget(host(_opener(_page(log: log))));
    await _open(tester);
    await tester.tap(find.text('Advanced'));
    await tester.pumpAndSettle();
    expect(find.text('Advanced page'), findsOneWidget);
    expect(find.text('Header'), findsOneWidget);
    await tester.tap(find.byIcon(KIcons.back));
    await tester.pumpAndSettle();
    expect(find.text('Header'), findsOneWidget);
    await tester.tap(find.text('Advanced'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Deep'));
    await tester.pumpAndSettle();
    expect(log, ['deep']);
    expect(find.byType(Dialog), findsNothing);
  });

  testWidgets('Esc on a sub-page goes back, on the root closes', (
    tester,
  ) async {
    useWindow(tester, const Size(1300, 900));
    await tester.pumpWidget(host(_opener(_page())));
    await _open(tester);
    await tester.tap(find.text('Advanced'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    expect(find.text('Header'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
  });

  testWidgets('system Back on a sub-page goes back first (sheet)', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(host(_opener(_page())));
    await _open(tester);
    await tester.scrollUntilVisible(
      find.text('Advanced'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Advanced'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.text('Header'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
  });

  testWidgets('opened from the keyboard: first row focused; arrows move', (
    tester,
  ) async {
    useWindow(tester, const Size(1300, 900));
    final log = <String>[];
    await tester.pumpWidget(host(_opener(_page(log: log), viaKeyboard: true)));
    await _open(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(log, ['play']);

    await _open(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(log, ['play', 'shuffle']);
  });

  testWidgets('opens on the root navigator, not the nested one', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    final rootKey = GlobalKey<NavigatorState>();
    final nestedKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: rootKey,
        theme: buildHilodyTheme(brightness: Brightness.light),
        home: Scaffold(
          body: Navigator(
            key: nestedKey,
            onGenerateRoute: (_) =>
                MaterialPageRoute<void>(builder: (_) => _opener(_page())),
          ),
        ),
      ),
    );
    await _open(tester);
    expect(find.text('Header'), findsOneWidget);
    expect(rootKey.currentState!.canPop(), isTrue, reason: 'menu is on root');
    expect(nestedKey.currentState!.canPop(), isFalse);
  });

  testWidgets('a group has its heading; an empty group loses it', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(
      host(
        _opener(
          KMenuPage(
            groups: [
              [KMenuRow(title: 'Mine')],
              const [],
              [KMenuRow(title: 'Guest')],
            ],
            groupTitles: const ['Albums', 'Hidden', 'Appears on'],
          ),
        ),
      ),
    );
    await _open(tester);
    expect(find.text('Albums'), findsOneWidget);
    expect(find.text('Appears on'), findsOneWidget);
    expect(find.text('Hidden'), findsNothing);
  });

  testWidgets('a row can show a picture in place of its icon', (tester) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(
      host(
        _opener(
          KMenuPage(
            groups: [
              [
                KMenuRow(
                  title: 'Blue',
                  icon: KIcons.album,
                  leading: const SizedBox.square(
                    key: ValueKey('cover'),
                    dimension: 40,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
    await _open(tester);
    expect(find.byKey(const ValueKey('cover')), findsOneWidget);
    expect(find.byIcon(KIcons.album), findsNothing);
  });

  testWidgets('opened with a pointer: no row focused until an arrow key', (
    tester,
  ) async {
    useWindow(tester, const Size(1300, 900));
    final log = <String>[];
    await tester.pumpWidget(host(_opener(_page(log: log))));
    await _open(tester);
    bool rowFocused() =>
        FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<InkWell>() !=
        null;

    expect(rowFocused(), isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(rowFocused(), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(log, ['play']);
  });

  for (final (shell, size) in [
    ('mobile', const Size(400, 800)),
    ('desktop', const Size(1300, 900)),
  ]) {
    testWidgets('a sub-page of 500 rows builds only the visible ones '
        '($shell)', (tester) async {
      useWindow(tester, size);
      final page = KMenuPage(
        title: 'Big',
        groups: [
          [for (var i = 0; i < 500; i++) KMenuRow(title: 'Row $i')],
        ],
      );
      final root = KMenuPage(
        groups: [
          [KMenuRow(title: 'Many', opens: page)],
        ],
      );
      await tester.pumpWidget(host(_opener(root)));
      await _open(tester);
      await tester.tap(find.text('Many'));
      await tester.pumpAndSettle();
      expect(find.text('Row 0'), findsOneWidget);
      expect(find.byType(InkWell).evaluate().length, lessThan(40));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Back restores the scroll position of the parent page', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    final root = KMenuPage(
      groups: [
        [
          for (var i = 0; i < 60; i++)
            KMenuRow(
              title: 'Row $i',
              opens: i == 30
                  ? KMenuPage(
                      title: 'Sub',
                      groups: [
                        [KMenuRow(title: 'Deep')],
                      ],
                    )
                  : null,
            ),
        ],
      ],
    );
    await tester.pumpWidget(host(_opener(root)));
    await _open(tester);
    await tester.scrollUntilVisible(find.text('Row 30'), 200);
    await tester.ensureVisible(find.text('Row 30'));
    await tester.pumpAndSettle();
    final before = tester
        .state<ScrollableState>(find.byType(Scrollable))
        .position
        .pixels;
    expect(before, greaterThan(500));
    await tester.tap(find.text('Row 30'));
    await tester.pumpAndSettle();
    expect(find.text('Deep'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    final after = tester
        .state<ScrollableState>(find.byType(Scrollable))
        .position
        .pixels;
    expect(after, before);
  });

  testWidgets('keyboard: Enter on a row with a sub-page focuses the sub-page', (
    tester,
  ) async {
    useWindow(tester, const Size(1300, 900));
    final root = KMenuPage(
      groups: [
        [
          KMenuRow(
            title: 'Open',
            opens: KMenuPage(
              title: 'Sub',
              groups: [
                [KMenuRow(title: 'Deep'), KMenuRow(title: 'Deeper')],
              ],
            ),
          ),
        ],
      ],
    );
    await tester.pumpWidget(host(_opener(root, viaKeyboard: true)));
    await _open(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('Deep'), findsOneWidget);
    final focused = FocusManager.instance.primaryFocus?.context
        ?.findAncestorWidgetOfExactType<InkWell>();
    expect(
      focused,
      tester.widget<InkWell>(find.widgetWithText(InkWell, 'Deep')),
    );
    // And Back (Esc) lands on the row that opened the page.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(
      FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<InkWell>(),
      tester.widget<InkWell>(find.widgetWithText(InkWell, 'Open')),
    );
  });

  testWidgets('keyboard Back onto a scrolled long page focuses the row that '
      'opened the sub-page', (tester) async {
    useWindow(tester, const Size(400, 800));
    final root = KMenuPage(
      groups: [
        [
          for (var i = 0; i < 60; i++)
            KMenuRow(
              title: 'Row $i',
              opens: i == 30
                  ? KMenuPage(
                      title: 'Sub',
                      groups: [
                        [KMenuRow(title: 'Deep')],
                      ],
                    )
                  : null,
            ),
        ],
      ],
    );
    await tester.pumpWidget(host(_opener(root, viaKeyboard: true)));
    await _open(tester);
    await tester.scrollUntilVisible(find.text('Row 30'), 200);
    await tester.ensureVisible(find.text('Row 30'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Row 30'));
    await tester.pumpAndSettle();
    expect(find.text('Deep'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(
      FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<InkWell>(),
      tester.widget<InkWell>(find.widgetWithText(InkWell, 'Row 30')),
    );
  });

  testWidgets('pointer open: Tab then ArrowDown moves from the focused row', (
    tester,
  ) async {
    useWindow(tester, const Size(1300, 900));
    await tester.pumpWidget(host(_opener(_page())));
    await _open(tester);
    FocusNode focusedRow() {
      final node = FocusManager.instance.primaryFocus!;
      expect(
        node.context?.findAncestorWidgetOfExactType<KMenuRowTile>(),
        isNotNull,
      );
      return node;
    }

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    final first = focusedRow();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    final second = focusedRow();
    expect(identical(first, second), isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(focusedRow(), first);
  });

  testWidgets('pointer open: ArrowUp with nothing focused lands on a row', (
    tester,
  ) async {
    useWindow(tester, const Size(1300, 900));
    await tester.pumpWidget(host(_opener(_page())));
    await _open(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(
      FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<InkWell>(),
      isNotNull,
    );
  });

  testWidgets('KMenuRow.hint is the row description, not visible text', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      host(
        Material(
          child: KMenuRowTile(
            row: const KMenuRow(
              title: 'Clean up',
              hint: 'Removes songs whose file is gone.',
            ),
            onActivate: (_) {},
          ),
        ),
      ),
    );
    expect(find.text('Removes songs whose file is gone.'), findsNothing);
    expect(
      tester.getSemantics(find.text('Clean up')),
      isSemantics(
        label: 'Clean up',
        hint: 'Removes songs whose file is gone.',
        isButton: true,
        hasEnabledState: true,
        isEnabled: true,
        hasTapAction: true,
        isFocusable: true,
      ),
    );
    handle.dispose();
  });

  group('header action', () {
    KMenuPage withHeader(void Function(bool) onTap) => KMenuPage(
      header: const Text('Header'),
      onHeaderTap: onTap,
      groups: [
        [KMenuRow(title: 'Play', onTap: () {})],
      ],
    );

    testWidgets('a tap runs onHeaderTap and keeps the menu open', (
      tester,
    ) async {
      useWindow(tester, const Size(1300, 900));
      final calls = <bool>[];
      await tester.pumpWidget(host(_opener(withHeader(calls.add))));
      await _open(tester);
      await tester.tap(find.text('Header'));
      await tester.pumpAndSettle();
      expect(calls, [false]);
      expect(find.text('Play'), findsOneWidget, reason: 'menu still open');
      expect(find.byIcon(KIcons.chevronRight), findsOneWidget);
    });

    testWidgets('opened from the keyboard, the tap passes viaKeyboard', (
      tester,
    ) async {
      useWindow(tester, const Size(1300, 900));
      final calls = <bool>[];
      await tester.pumpWidget(
        host(_opener(withHeader(calls.add), viaKeyboard: true)),
      );
      await _open(tester);
      await tester.tap(find.text('Header'));
      expect(calls, [true]);
    });

    testWidgets('Alt+Enter calls it once, however long the keys are held', (
      tester,
    ) async {
      useWindow(tester, const Size(1300, 900));
      final calls = <bool>[];
      await tester.pumpWidget(host(_opener(withHeader(calls.add))));
      await _open(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pumpAndSettle();
      expect(calls, [true]);
      expect(find.text('Play'), findsOneWidget);
    });

    testWidgets('a menu without onHeaderTap ignores Alt+Enter', (tester) async {
      useWindow(tester, const Size(1300, 900));
      final log = <String>[];
      await tester.pumpWidget(host(_opener(_page(log: log))));
      await _open(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pumpAndSettle();
      expect(log, isEmpty);
      expect(find.text('Play'), findsOneWidget);
    });

    testWidgets('the header is a button with its hint in semantics', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      useWindow(tester, const Size(1300, 900));
      await tester.pumpWidget(
        host(
          _opener(
            KMenuPage(
              header: const Text('Header'),
              onHeaderTap: (_) {},
              headerHint: 'Open song info',
              groups: [
                [KMenuRow(title: 'Play')],
              ],
            ),
          ),
        ),
      );
      await _open(tester);
      expect(
        tester.getSemantics(find.text('Header')),
        isSemantics(
          label: 'Header',
          hint: 'Open song info',
          isButton: true,
          hasTapAction: true,
        ),
      );
      handle.dispose();
    });
  });

  group('live toggle row', () {
    testWidgets('follows the notifier, stays open, reports selected', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      useWindow(tester, const Size(1300, 900));
      final liked = ValueNotifier(false);
      addTearDown(liked.dispose);
      final page = KMenuPage(
        groups: [
          [
            KMenuRow(
              title: 'Like',
              icon: KIcons.favorites,
              onTitle: 'Liked',
              onIcon: KIcons.favoritesSelected,
              on: liked,
              onTap: () => liked.value = !liked.value,
            ),
          ],
        ],
      );
      await tester.pumpWidget(host(_opener(page)));
      await _open(tester);
      expect(find.text('Like'), findsOneWidget);
      expect(
        tester.getSemantics(find.text('Like')),
        isSemantics(
          label: 'Like',
          isButton: true,
          hasSelectedState: true,
          isSelected: false,
          hasEnabledState: true,
          isEnabled: true,
          hasTapAction: true,
          isFocusable: true,
        ),
      );
      await tester.tap(find.text('Like'));
      await tester.pumpAndSettle();
      expect(liked.value, isTrue);
      expect(find.text('Liked'), findsOneWidget, reason: 'menu stayed open');
      expect(
        tester.getSemantics(find.text('Liked')),
        isSemantics(label: 'Liked', hasSelectedState: true, isSelected: true),
      );

      liked.value = false; // changed from outside while the menu is open
      await tester.pump();
      expect(find.text('Like'), findsOneWidget);
      handle.dispose();
    });
  });

  group('live labels', () {
    testWidgets('title and subtitle follow their notifiers', (tester) async {
      useWindow(tester, const Size(1300, 900));
      final title = ValueNotifier('Timer - off');
      final subtitle = ValueNotifier('none');
      addTearDown(title.dispose);
      addTearDown(subtitle.dispose);
      final page = KMenuPage(
        groups: [
          [
            KMenuRow(
              title: 'Timer',
              subtitle: 'static',
              icon: KIcons.favorites,
              liveTitle: title,
              liveSubtitle: subtitle,
              onTap: () {},
            ),
          ],
        ],
      );
      await tester.pumpWidget(host(_opener(page)));
      await _open(tester);
      expect(find.text('Timer - off'), findsOneWidget);
      expect(find.text('none'), findsOneWidget);
      expect(find.text('Timer'), findsNothing);
      expect(find.text('static'), findsNothing);

      title.value = 'Timer - 23:41';
      subtitle.value = 'running';
      await tester.pump();
      expect(find.text('Timer - 23:41'), findsOneWidget);
      expect(find.text('running'), findsOneWidget);
    });

    testWidgets('an empty live subtitle takes no line', (tester) async {
      useWindow(tester, const Size(1300, 900));
      final sub = ValueNotifier('');
      addTearDown(sub.dispose);
      final page = KMenuPage(
        groups: [
          [KMenuRow(title: 'Timer', liveSubtitle: sub, onTap: () {})],
        ],
      );
      await tester.pumpWidget(host(_opener(page)));
      await _open(tester);
      final empty = tester.getSize(find.byType(KMenuRowTile)).height;
      expect(
        find.byType(Text).evaluate().where((e) {
          final t = e.widget as Text;
          return t.data == '';
        }),
        isEmpty,
      );
      sub.value = 'ends at 21:00';
      await tester.pump();
      expect(find.text('ends at 21:00'), findsOneWidget);
      expect(
        tester.getSize(find.byType(KMenuRowTile)).height,
        greaterThanOrEqualTo(empty),
      );
    });

    testWidgets('semantics read the current title', (tester) async {
      final handle = tester.ensureSemantics();
      useWindow(tester, const Size(1300, 900));
      final title = ValueNotifier('Timer - off');
      addTearDown(title.dispose);
      final page = KMenuPage(
        groups: [
          [KMenuRow(title: 'Timer', liveTitle: title, onTap: () {})],
        ],
      );
      await tester.pumpWidget(host(_opener(page)));
      await _open(tester);
      title.value = 'Timer - 10:00';
      await tester.pump();
      expect(
        tester.getSemantics(find.text('Timer - 10:00')),
        isSemantics(label: 'Timer - 10:00', isButton: true),
      );
      handle.dispose();
    });

    testWidgets('a row without live labels shows title and subtitle', (
      tester,
    ) async {
      useWindow(tester, const Size(1300, 900));
      final page = KMenuPage(
        groups: [
          [KMenuRow(title: 'Plain', subtitle: 'sub', onTap: () {})],
        ],
      );
      await tester.pumpWidget(host(_opener(page)));
      await _open(tester);
      expect(find.text('Plain'), findsOneWidget);
      expect(find.text('sub'), findsOneWidget);
    });
  });

  group('close-once activation guard', () {
    testWidgets(
      'two controls activated in the same frame run one effect and keep the route below',
      (tester) async {
        useWindow(tester, const Size(400, 800));
        final log = <String>[];
        late BuildContext rootContext;
        await tester.pumpWidget(
          scaledHost(
            Builder(
              builder: (c) {
                rootContext = c;
                return const Text('Base route');
              },
            ),
          ),
        );
        Navigator.of(rootContext).push<void>(
          MaterialPageRoute<void>(
            builder: (_) => Scaffold(
              body: Column(
                children: [
                  const Text('Caller route'),
                  _opener(_page(log: log), viaKeyboard: true),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await _open(tester);
        // Activate a row and a footer button in the same frame before the exit
        // transition rebuilds and suppresses input.
        final rowInk = tester.widget<InkWell>(
          find.descendant(
            of: find.widgetWithText(KMenuRowTile, 'Play'),
            matching: find.byType(InkWell),
          ),
        );
        final footerButton = tester.widget<FilledButton>(
          find.widgetWithText(FilledButton, 'Play next'),
        );
        rowInk.onTap!();
        footerButton.onPressed!();
        await tester.pumpAndSettle();
        expect(log, ['play']);
        expect(find.text('Caller route'), findsOneWidget);
      },
    );

    testWidgets(
      'activating the same row twice in one frame runs its effect once and '
      'keeps the route below',
      (tester) async {
        useWindow(tester, const Size(400, 800));
        final log = <String>[];
        late BuildContext rootContext;
        await tester.pumpWidget(
          scaledHost(
            Builder(
              builder: (c) {
                rootContext = c;
                return const Text('Base route');
              },
            ),
          ),
        );
        Navigator.of(rootContext).push<void>(
          MaterialPageRoute<void>(
            builder: (_) => Scaffold(
              body: Column(
                children: [
                  const Text('Caller route'),
                  _opener(_page(log: log), viaKeyboard: true),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await _open(tester);
        final rowInk = tester.widget<InkWell>(
          find.descendant(
            of: find.widgetWithText(KMenuRowTile, 'Play'),
            matching: find.byType(InkWell),
          ),
        );
        rowInk.onTap!();
        rowInk.onTap!();
        await tester.pumpAndSettle();
        expect(log, ['play']);
        expect(find.text('Caller route'), findsOneWidget);
      },
    );

    testWidgets('opening a sub-page does not prevent activating a leaf row', (
      tester,
    ) async {
      useWindow(tester, const Size(400, 800));
      final log = <String>[];
      await tester.pumpWidget(scaledHost(_opener(_page(log: log))));
      await _open(tester);
      await tester.ensureVisible(find.text('Advanced'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Advanced'));
      await tester.pumpAndSettle();
      expect(find.text('Deep'), findsOneWidget);
      await tester.tap(find.text('Deep'));
      await tester.pumpAndSettle();
      expect(log, ['deep']);
      expect(find.text('Deep'), findsNothing);
    });
  });
}

void _tileTests() {
  testWidgets('the footer exposes the current expansion state', (tester) async {
    const row = KMenuRow(
      title: 'Advanced',
      opens: KMenuPage(groups: []),
    );
    for (final open in [false, true, false]) {
      await tester.pumpWidget(
        host(
          KMenuActionBar(
            actions: const [
              KMenuAction(
                icon: KIcons.advanced,
                label: 'Advanced',
                tooltip: 'Advanced',
                opens: row,
              ),
            ],
            onActivate: (_) {},
            onOpen: (_) {},
            openRowId: open ? menuRowId(row) : null,
          ),
        ),
      );
      final expanded = tester
          .getSemantics(find.bySemanticsLabel('Advanced'))
          .getSemanticsData()
          .flagsCollection
          .isExpanded;
      expect(expanded, open ? Tristate.isTrue : Tristate.isFalse);
    }
  });
  for (final desktop in [true, false]) {
    testWidgets('advanced tile anchors a persistent child, desktop=$desktop', (
      tester,
    ) async {
      useWindow(tester, Size(desktop ? 1300 : 393, 800));
      var runs = 0;
      final row = KMenuRow(
        title: 'Advanced',
        opens: KMenuPage(
          title: 'More',
          groups: [
            [KMenuRow(title: 'Deep', onTap: () => runs++)],
          ],
        ),
      );
      final action = KMenuAction(
        icon: KIcons.advanced,
        label: 'Advanced',
        tooltip: 'Advanced',
        opens: row,
      );
      expect(
        menuRowIdsUnique(
          KMenuPage(
            groups: [
              [row],
            ],
            actions: [action],
          ),
        ),
        isFalse,
      );
      await tester.pumpWidget(
        host(
          _opener(
            KMenuPage(
              header: const Text('Header'),
              groups: const [
                [KMenuRow(title: 'Play')],
              ],
              actions: [action],
            ),
          ),
        ),
      );
      await _open(tester);
      Future<void> openChild() async {
        await tester.tap(find.text('Advanced'));
        await tester.pumpAndSettle();
        expect(find.text('Deep').hitTestable(), findsOneWidget);
      }

      Future<void> key(LogicalKeyboardKey key) async {
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
      }

      if (desktop) {
        Tristate expanded() => tester
            .getSemantics(find.bySemanticsLabel('Advanced'))
            .getSemanticsData()
            .flagsCollection
            .isExpanded;
        expect(expanded(), Tristate.isFalse);
        await key(LogicalKeyboardKey.arrowUp);
        final node = FocusManager.instance.primaryFocus!;
        expect(node, isA<MenuRowFocusNode>());
        await key(LogicalKeyboardKey.arrowRight);
        // Covered panels are excluded from the semantics tree. Check the
        // live tile configuration instead of its last exposed node.
        final tile = tester.widget<Semantics>(
          find.byWidgetPredicate(
            (w) => w is Semantics && w.properties.label == 'Advanced',
          ),
        );
        expect(tile.properties.expanded, isTrue);
        final rect = tester.getRect(find.text('Deep'));
        expect(
          rect.left,
          greaterThan(tester.getRect(find.text('Advanced')).right),
        );
        expect(rect.right, lessThan(1300));
        expect(rect.bottom, lessThan(800));
        await key(LogicalKeyboardKey.arrowLeft);
        expect(expanded(), Tristate.isFalse);
        expect(FocusManager.instance.primaryFocus, same(node));
        await key(LogicalKeyboardKey.arrowRight);
        expect(find.text('Deep'), findsOneWidget);
        await key(LogicalKeyboardKey.escape);
        expect(FocusManager.instance.primaryFocus, same(node));
      } else {
        await openChild();
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('Deep'), findsNothing);
        await openChild();
        await tester.fling(find.text('Deep'), const Offset(0, 350), 1200);
        await tester.pumpAndSettle();
        expect(find.text('Deep'), findsNothing);
      }
      await openChild();
      tester.view.physicalSize = Size(desktop ? 393 : 1300, 800);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Deep'));
      await tester.pumpAndSettle();
      expect(runs, 1);
      expect(find.text('Header'), findsNothing);
      expect(find.text('Deep'), findsNothing);
    });
  }
  for (final info in [true, false]) {
    testWidgets('independent live header button with info=$info', (
      tester,
    ) async {
      final on = ValueNotifier(false);
      var calls = 0;
      var closed = false;
      await tester.pumpWidget(
        host(
          _opener(
            KMenuPage(
              header: const Text('Header'),
              onHeaderTap: info ? (_) => calls++ : null,
              headerAction: KMenuAction(
                icon: KIcons.heart,
                onIcon: KIcons.heartFilled,
                label: 'Like',
                tooltip: 'Like',
                onTooltip: 'Unlike',
                on: on,
                closesOnTap: () => on.value,
                onStay: (menu) {
                  KSheetToastHost.show(menu, 'Added');
                  on.value = true;
                },
                onPressed: () {
                  closed = !ModalRoute.of(tester.element(find.text('Header')))!
                      .isCurrent;
                },
              ),
              groups: const [
                [KMenuRow(title: 'Play'), KMenuRow(title: 'Shuffle')],
              ],
            ),
          ),
        ),
      );
      await _open(tester);
      if (info) {
        expect(
          tester.getSemantics(find.text('Header')).id,
          isNot(tester.getSemantics(find.bySemanticsLabel('Like')).id),
        );
      }
      await tester.tap(find.bySemanticsLabel('Like'));
      await tester.pumpAndSettle();
      expect(calls, 0);
      expect(find.text('Added').hitTestable(), findsOneWidget);
      expect(find.text('Header'), findsOneWidget);
      if (info) {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
        expect(calls, 1);
      }
      await tester.tap(find.bySemanticsLabel('Unlike'));
      await tester.pumpAndSettle();
      expect(closed, isTrue);
      expect(find.text('Header'), findsNothing);
    });
  }
  for (final (count, scale) in [(4, 1.0), (5, 1.0), (5, 2.0)]) {
    testWidgets('sheet with $count rows at $scale keeps tiles visible', (
      tester,
    ) async {
      useWindow(tester, Size(scale > 1 ? 360 : 393, 660));
      tester.view.viewPadding = const FakeViewPadding(bottom: 24);
      tester.view.padding = const FakeViewPadding(bottom: 24);
      final label = ValueNotifier('');
      final active = ValueNotifier(false);
      final long = ValueNotifier('A long album name and a very long path ' * 3);
      await tester.pumpWidget(
        host(
          _opener(
            KMenuPage(
              header: const SizedBox(height: 64),
              headerAction: const KMenuAction(
                icon: KIcons.heart,
                label: 'Like',
                tooltip: 'Like',
                disabledReason: 'Empty',
              ),
              groups: [
                [
                  for (var i = 0; i < count; i++)
                    KMenuRow(
                      key: i,
                      title: 'Title',
                      liveTitle: i == 0 && count == 5 ? long : null,
                      subtitle: count == 4 ? 'One\nTwo' : long.value,
                      liveSubtitle: i == 0 && count == 5 ? long : null,
                      icon: KIcons.play,
                    ),
                ],
              ],
              actions: [
                for (var i = 0; i < 4; i++)
                  KMenuAction(
                    icon: KIcons.play,
                    label: 'Sleep timer',
                    tooltip: 'Sleep',
                    onPressed: () {},
                    liveLabel: i == 0 ? label : null,
                    active: active,
                  ),
              ],
            ),
          ),
          textScale: scale,
        ),
      );
      await _open(tester);
      expect(find.bySemanticsLabel('Like, Empty'), findsOneWidget);
      expect(find.text('Sleep timer'), findsNWidgets(scale == 1 ? 4 : 0));
      label.value = '23:41';
      active.value = true;
      await tester.pumpAndSettle();
      expect(find.text('23:41').hitTestable(), findsOneWidget);
      final timerIcon = find
          .descendant(
            of: find.byType(KMenuActionBar),
            matching: find.byType(Icon),
          )
          .first;
      expect(
        tester.widget<Icon>(timerIcon).color,
        Theme.of(tester.element(timerIcon)).colorScheme.primary,
      );
      final scroll = tester
          .state<ScrollableState>(find.byType(Scrollable))
          .position;
      expect(scroll.maxScrollExtent, scale == 1 ? equals(0) : greaterThan(0));
      for (final t in tester.widgetList<Text>(
        find.text(count == 4 ? 'One\nTwo' : long.value),
      )) {
        expect(t.maxLines, count == 5 && scale == 1 ? 1 : null);
        if (t.maxLines == 1) expect(t.overflow, TextOverflow.ellipsis);
      }
      expect(tester.takeException(), isNull);
    });
  }
}
