import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:hilody_ui/src/widgets/k_help_panel.dart';
import 'package:material_ui/material_ui.dart';

import 'support/finders.dart';
import 'support/host.dart';

const _short = 'Hilody scans these folders and every subfolder.';
final _long = List.filled(30, 'Một câu giải thích khá dài.').join(' ');

Widget _icon(String message, {String? title}) => Center(
  child: KHelpIcon(message: message, tooltip: 'Giải thích', title: title),
);

Widget _nestedOverlay(Widget child) => Navigator(
  onGenerateRoute: (_) =>
      PageRouteBuilder<void>(pageBuilder: (_, _, _) => Material(child: child)),
);

void main() {
  testWidgets(
    'desktop Esc closes only long help under mouse and focuses trigger',
    (tester) async {
      useWindow(tester, const Size(1400, 800));
      await tester.pumpWidget(
        host(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => showKDialog<void>(
                context,
                builder: (_) =>
                    AlertDialog(content: _icon(_long, title: 'Details')),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      final trigger = byIconButton('Giải thích');
      await mouse.addPointer(location: tester.getCenter(trigger));
      await tester.pumpAndSettle();
      await mouse.down(tester.getCenter(trigger));
      await mouse.up();
      await tester.pumpAndSettle();
      expect(find.text('Details'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
      expect(find.text('Details'), findsNothing);
      expect(trigger, findsOneWidget);
      expect(
        tester.widget<KIconButton>(trigger).focusNode?.hasPrimaryFocus,
        isTrue,
      );
      // A real exit and re-entry still opens it.
      await mouse.moveTo(Offset.zero);
      await mouse.moveTo(tester.getCenter(trigger));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
      expect(find.text('Details'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Details'), findsNothing);
      expect(trigger, findsOneWidget);
    },
  );

  testWidgets('a short message opens a popover on tap and closes on Esc', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(host(_icon(_short)));
    expect(find.text(_short), findsNothing);
    await tester.tap(byIconButton('Giải thích'));
    await tester.pumpAndSettle();
    expect(find.text(_short), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text(_short), findsNothing);
  });

  testWidgets('the popover claims the Esc it closes with', (tester) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(host(_icon(_short)));
    await tester.tap(byIconButton('Giải thích'));
    await tester.pumpAndSettle();
    // A handler added later (the shell's) sees the press already claimed.
    final claimed = <bool>[];
    bool record(KeyEvent e) {
      if (e is KeyDownEvent && e.logicalKey == LogicalKeyboardKey.escape) {
        claimed.add(KEscClaim.isTaken(e));
      }
      return false;
    }

    HardwareKeyboard.instance.addHandler(record);
    addTearDown(() => HardwareKeyboard.instance.removeHandler(record));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text(_short), findsNothing);
    expect(claimed, [true]);
  });

  testWidgets('a tap outside closes the popover', (tester) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(host(_icon(_short)));
    await tester.tap(byIconButton('Giải thích'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 700));
    await tester.pumpAndSettle();
    expect(find.text(_short), findsNothing);
  });

  testWidgets('a long message opens a sheet without close actions on mobile', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(host(_icon(_long, title: 'Thư mục nhạc')));
    await tester.tap(byIconButton('Giải thích'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.text('Thư mục nhạc'), findsOneWidget);
    expect(find.byType(TextButton), findsNothing);
    expect(find.byIcon(KIcons.close), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
  });

  testWidgets('desktop: a long message opens an anchored panel, no sheet', (
    tester,
  ) async {
    useWindow(tester, const Size(1400, 900));
    await tester.pumpWidget(host(_icon(_long, title: 'Thư mục nhạc')));
    await tester.tap(byIconButton('Giải thích'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.text('Thư mục nhạc'), findsOneWidget);
    expect(find.text(_long), findsOneWidget);
    expect(
      tester.getSize(find.byType(Material).last).width,
      lessThanOrEqualTo(KHelpIcon.panelWidth),
    );
    await tester.tap(find.byIcon(KIcons.close));
    await tester.pumpAndSettle();
    expect(find.text(_long), findsNothing);
  });

  testWidgets('desktop: hover opens, leaving closes, click pins', (
    tester,
  ) async {
    useWindow(tester, const Size(1400, 900));
    await tester.pumpWidget(host(_icon(_short)));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(5, 5));
    await mouse.moveTo(tester.getCenter(byIconButton('Giải thích')));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(find.text(_short), findsOneWidget);
    await mouse.moveTo(const Offset(5, 5));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.text(_short), findsNothing);
    // Click pins: it survives the pointer leaving.
    await mouse.moveTo(tester.getCenter(byIconButton('Giải thích')));
    await mouse.down(tester.getCenter(byIconButton('Giải thích')));
    await mouse.up();
    await mouse.moveTo(const Offset(5, 5));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.text(_short), findsOneWidget);
  });

  testWidgets('keyboard focus + Enter opens it', (tester) async {
    useWindow(tester, const Size(1400, 900));
    await tester.pumpWidget(host(_icon(_short)));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text(_short), findsOneWidget);
  });

  testWidgets('animations off: the popover is there at once', (tester) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(host(_icon(_short), reduceMotion: true));
    await tester.tap(byIconButton('Giải thích'));
    await tester.pump();
    expect(find.text(_short), findsOneWidget);
    expect(tester.widget<Opacity>(find.byType(Opacity).last).opacity, 1);
  });

  testWidgets('200 % text: a long Vietnamese popover does not overflow', (
    tester,
  ) async {
    useWindow(tester, const Size(360, 640));
    await tester.pumpWidget(host(_icon(_long.substring(0, 130)), textScale: 2));
    await tester.tap(byIconButton('Giải thích'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Esc reaches other handlers while closed; an open popover consumes it',
    (tester) async {
      useWindow(tester, const Size(1300, 800));
      var seen = 0;
      final node = FocusNode();
      addTearDown(node.dispose);
      await tester.pumpWidget(
        host(
          Focus(
            focusNode: node,
            autofocus: true,
            onKeyEvent: (_, e) {
              if (e is KeyDownEvent &&
                  e.logicalKey == LogicalKeyboardKey.escape) {
                seen++;
              }
              return KeyEventResult.ignored;
            },
            child: _icon(_short),
          ),
        ),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      expect(seen, 1);
      await tester.tap(byIconButton('Giải thích'));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text(_short), findsNothing);
      expect(seen, 1, reason: 'Esc that closes the popover is consumed');
    },
  );

  testWidgets('scrolling the page closes the popover', (tester) async {
    useWindow(tester, const Size(400, 800));
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      host(
        ListView(
          controller: scroll,
          children: [_icon(_short), const SizedBox(height: 2000)],
        ),
      ),
    );
    await tester.tap(byIconButton('Giải thích'));
    await tester.pumpAndSettle();
    expect(find.text(_short), findsOneWidget);
    scroll.jumpTo(100);
    await tester.pumpAndSettle();
    expect(find.text(_short), findsNothing);
  });

  testWidgets('resizing the window closes the popover', (tester) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(host(_icon(_short)));
    await tester.tap(byIconButton('Giải thích'));
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(500, 800);
    await tester.pumpAndSettle();
    expect(find.text(_short), findsNothing);
  });

  testWidgets('an open popover whose page goes away disposes cleanly', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      host(
        ListView(
          controller: scroll,
          children: [_icon(_short), const SizedBox(height: 2000)],
        ),
      ),
    );
    await tester.tap(byIconButton('Giải thích'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(host(const SizedBox()));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(scroll.hasClients, isFalse);
  });

  testWidgets('after closing, scrolling no longer touches the icon', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      host(
        ListView(
          controller: scroll,
          children: [_icon(_short), const SizedBox(height: 2000)],
        ),
      ),
    );
    await tester.tap(byIconButton('Giải thích'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    scroll.jumpTo(100);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text(_short), findsNothing);
  });

  testWidgets('mobile: a pinned popover leaves a focused field alone', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    final field = FocusNode();
    addTearDown(field.dispose);
    await tester.pumpWidget(
      host(
        Column(
          children: [
            TextField(focusNode: field, autofocus: true),
            _icon(_short),
          ],
        ),
      ),
    );
    await tester.pump();
    await tester.tap(byIconButton('Giải thích'));
    await tester.pumpAndSettle();
    expect(find.text(_short), findsOneWidget);
    expect(field.hasFocus, isTrue);
  });

  testWidgets('desktop: Tab out of a pinned panel closes it', (tester) async {
    useWindow(tester, const Size(1300, 800));
    await tester.pumpWidget(
      host(Column(children: [_icon(_short), const TextField()])),
    );
    await tester.tap(byIconButton('Giải thích'));
    await tester.pumpAndSettle();
    expect(find.text(_short), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(find.text(_short), findsNothing);
  });

  testWidgets('desktop: Esc after keyboard open returns focus to the icon', (
    tester,
  ) async {
    useWindow(tester, const Size(1300, 800));
    await tester.pumpWidget(host(_icon(_short)));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    final icon = FocusManager.instance.primaryFocus;
    expect(icon, isNotNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text(_short), findsOneWidget);
    expect(FocusManager.instance.primaryFocus, isNot(icon));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text(_short), findsNothing);
    expect(FocusManager.instance.primaryFocus, icon);
  });

  testWidgets('mobile nested Overlay under SafeArea anchors 4 dp below glyph', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(
      host(
        Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(padding: const EdgeInsets.only(top: 59)),
            child: SafeArea(
              bottom: false,
              child: _nestedOverlay(
                const Align(
                  alignment: Alignment.topLeft,
                  child: Padding(
                    padding: EdgeInsets.only(left: 80, top: 40),
                    child: KHelpIcon(message: _short, tooltip: 'Giải thích'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(byIconButton('Giải thích'));
    await tester.pumpAndSettle();
    final glyph = tester.getRect(find.byIcon(KIcons.help));
    final icon = tester.getRect(find.byType(KHelpIcon));
    final card = tester.getRect(find.byType(KHelpPopoverCard));
    expect(card.top - glyph.bottom, closeTo(KSpace.x1, 0.5));
    expect(card.left, closeTo(icon.left, 0.5));
    expect(card.right, lessThanOrEqualTo(400 - KSpace.x4 + 0.5));
    expect(card.bottom, lessThanOrEqualTo(800 - KSpace.x4 + 0.5));
  });

  testWidgets(
    'desktop nested Overlay offset by top bar and sidebar anchors accurately',
    (tester) async {
      useWindow(tester, const Size(1400, 900));
      await tester.pumpWidget(
        host(
          Padding(
            padding: const EdgeInsets.only(left: 240, top: 40),
            child: _nestedOverlay(
              const Align(
                alignment: Alignment.topLeft,
                child: Padding(
                  padding: EdgeInsets.only(left: 120, top: 60),
                  child: KHelpIcon(message: _short, tooltip: 'Giải thích'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(byIconButton('Giải thích'));
      await tester.pumpAndSettle();
      final glyph = tester.getRect(find.byIcon(KIcons.help));
      final icon = tester.getRect(find.byType(KHelpIcon));
      final card = tester.getRect(find.byType(KHelpPopoverCard));
      expect(card.top - glyph.bottom, closeTo(KSpace.x1, 0.5));
      expect(card.left, closeTo(icon.left, 0.5));
    },
  );

  testWidgets('near bottom with bottomInset flips popover above the glyph', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(
      host(
        Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(padding: const EdgeInsets.only(bottom: 48)),
            child: _nestedOverlay(
              const Align(
                alignment: Alignment.bottomLeft,
                child: Padding(
                  padding: EdgeInsets.only(left: 40, bottom: 72),
                  child: KHelpIcon(message: _short, tooltip: 'Giải thích'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(byIconButton('Giải thích'));
    await tester.pumpAndSettle();
    final glyph = tester.getRect(find.byIcon(KIcons.help));
    final card = tester.getRect(find.byType(KHelpPopoverCard));
    expect(card.bottom, lessThan(glyph.top));
    expect(glyph.top - card.bottom, closeTo(KSpace.x1, 0.5));
  });

  testWidgets('short popover caps width at popoverWidth with distinct surface', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    const message =
        'Chọn các mục xuất hiện trong Thư viện. Bạn có thể ẩn bớt các tab ít dùng để giao diện gọn gàng hơn.';
    expect(message.length, lessThanOrEqualTo(KHelpIcon.longMessageLength));
    await tester.pumpWidget(host(_icon(message)));
    await tester.tap(byIconButton('Giải thích'));
    await tester.pumpAndSettle();
    final cardFinder = find.byType(KHelpPopoverCard);
    expect(
      tester.getSize(cardFinder).width,
      lessThanOrEqualTo(KHelpIcon.popoverWidth),
    );
    final scheme = Theme.of(tester.element(cardFinder)).colorScheme;
    final material = tester.widget<Material>(
      find.descendant(of: cardFinder, matching: find.byType(Material)),
    );
    expect(material.color, scheme.surfaceContainerHighest);
    expect(material.elevation, 0);
    final shape = material.shape as OutlinedBorder;
    expect(shape.side, isNot(BorderSide.none));
    expect(shape.side.color, scheme.outlineVariant.withValues(alpha: 0.6));
    final box = tester.widget<DecoratedBox>(
      find.descendant(of: cardFinder, matching: find.byType(DecoratedBox)),
    );
    final decoration = box.decoration as BoxDecoration;
    expect(decoration.boxShadow, isNotEmpty);
  });

  testWidgets('turning TickerMode off closes the popover and keeps it closed', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(
      host(TickerMode(enabled: true, child: _icon(_short))),
    );
    await tester.tap(byIconButton('Giải thích'));
    await tester.pumpAndSettle();
    expect(find.text(_short), findsOneWidget);

    await tester.pumpWidget(
      host(TickerMode(enabled: false, child: _icon(_short))),
    );
    await tester.pumpAndSettle();
    expect(find.text(_short), findsNothing);

    await tester.pumpWidget(
      host(TickerMode(enabled: true, child: _icon(_short))),
    );
    await tester.pumpAndSettle();
    expect(find.text(_short), findsNothing);
  });

  testWidgets(
    'desktop: sustained hover does not show a Material Tooltip behind the popover',
    (tester) async {
      useWindow(tester, const Size(1400, 900));
      await tester.pumpWidget(host(_icon(_short)));
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(5, 5));
      await mouse.moveTo(tester.getCenter(byIconButton('Giải thích')));
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.text(_short), findsOneWidget);
      expect(find.text('Giải thích'), findsNothing);
      expect(find.byType(Tooltip), findsNothing);
      final semantics = tester.getSemantics(byIconButton('Giải thích'));
      expect(semantics.label, 'Giải thích');
    },
  );

  testWidgets(
    'mobile: long help (> 140 chars) inside an open sheet stacks with 1 dim barrier and parent Mochy recede',
    (tester) async {
      useWindow(tester, const Size(400, 800));
      expect(_long.length, greaterThan(KHelpIcon.longMessageLength));

      await tester.pumpWidget(
        host(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => showKSheet<void>(
                context,
                builder: (_) => Padding(
                  padding: const EdgeInsets.all(KSpace.x4),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('Parent Sheet'),
                      _icon(_long, title: 'Chi tiết'),
                    ],
                  ),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      final sheets = find.byType(BottomSheet);
      expect(sheets, findsOneWidget);
      final parentWidth = tester.getRect(sheets.first).width;

      await tester.tap(byIconButton('Giải thích'));
      await tester.pumpAndSettle();

      expect(sheets, findsNWidgets(2));
      expect(find.text('Chi tiết'), findsOneWidget);
      final dimBarriers = tester
          .widgetList<ModalBarrier>(find.byType(ModalBarrier))
          .where((b) => (b.color?.a ?? 0) > 0.01)
          .toList();
      expect(dimBarriers, hasLength(1));
      expect(
        tester.getRect(sheets.at(0)).width,
        closeTo(parentWidth * KModal.sheetRecedeScale, 0.5),
      );

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(sheets, findsOneWidget);
      expect(tester.getRect(sheets.at(0)).width, closeTo(parentWidth, 0.5));
    },
  );
}
