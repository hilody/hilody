import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';

void _noop() {}

Widget button({
  VoidCallback? onPressed,
  VoidCallback? onLongPress,
  bool autofocus = false,
  bool? selected,
  Color? color,
}) => Center(
  child: KIconButton(
    icon: Icons.add,
    tooltip: 'Add',
    onPressed: onPressed,
    onLongPress: onLongPress,
    autofocus: autofocus,
    selected: selected,
    color: color,
  ),
);

Finder get glyph =>
    find.descendant(of: find.byType(KIconButton), matching: find.byType(Icon));

Color glyphColor(WidgetTester tester) => tester.widget<Icon>(glyph).color!;

ColorScheme scheme(WidgetTester tester) =>
    Theme.of(tester.element(find.byType(KIconButton))).colorScheme;

/// Lets the press hold and fade finish so no timer outlives the test.
Future<void> settle(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 150));
  await tester.pump(KMotion.press);
}

void main() {
  tearDown(
    () => FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.automatic,
  );

  group('tap and press', () {
    testWidgets('tap fires onPressed once', (tester) async {
      var taps = 0;
      await tester.pumpWidget(host(button(onPressed: () => taps++)));
      await tester.tap(find.byType(KIconButton));
      await settle(tester);
      expect(taps, 1);
    });

    testWidgets('a quick tap in a list row still shows a dimmed frame', (
      tester,
    ) async {
      var pressed = 0, rowTaps = 0, rowLongs = 0;
      await tester.pumpWidget(
        host(
          ListView(
            children: [
              GestureDetector(
                onTap: () => rowTaps++,
                onLongPress: () => rowLongs++,
                child: SizedBox(
                  height: 56,
                  child: Row(
                    children: [
                      const Spacer(),
                      KIconButton(
                        icon: Icons.add,
                        tooltip: 'Add',
                        onPressed: () => pressed++,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
      final rest = glyphColor(tester);
      expect(rest.a, 1);
      await tester.tap(find.byType(KIconButton));
      await tester.pump();
      // Held fully dimmed, not already fading, for the whole minimum hold.
      expect(glyphColor(tester).a, closeTo(0.5, 0.01));
      await tester.pump(const Duration(milliseconds: 90));
      expect(glyphColor(tester).a, closeTo(0.5, 0.01));
      await tester.pump(const Duration(milliseconds: 20));
      await tester.pump(KMotion.press);
      expect(glyphColor(tester), rest);
      expect([pressed, rowTaps, rowLongs], [1, 0, 0]);
    });

    testWidgets('reduced motion holds the pulse then ends it without a fade', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(button(onPressed: () {}), reduceMotion: true),
      );
      await tester.tap(find.byType(KIconButton));
      await tester.pump();
      expect(glyphColor(tester).a, lessThan(1));
      await tester.pump(const Duration(milliseconds: 50));
      expect(glyphColor(tester).a, lessThan(1));
      await tester.pump(const Duration(milliseconds: 60));
      expect(glyphColor(tester).a, 1);
    });

    testWidgets('a cancelled press restores the colour and does not fire', (
      tester,
    ) async {
      var taps = 0;
      await tester.pumpWidget(host(button(onPressed: () => taps++)));
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(KIconButton)),
      );
      await tester.pump(const Duration(milliseconds: 120));
      expect(glyphColor(tester).a, closeTo(0.5, 0.01));
      await gesture.moveBy(const Offset(0, 120));
      await gesture.up();
      await settle(tester);
      expect(glyphColor(tester).a, 1);
      expect(taps, 0);
    });

    testWidgets('a press that outlasts the hold fades back after release', (
      tester,
    ) async {
      await tester.pumpWidget(host(button(onPressed: () {})));
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(KIconButton)),
      );
      // The press registers after 100 ms and is held 100 ms more.
      await tester.pump(const Duration(milliseconds: 250));
      await gesture.up();
      await tester.pump();
      expect(glyphColor(tester).a, closeTo(0.5, 0.01));
      await tester.pump(KMotion.press);
      expect(glyphColor(tester).a, 1);
    });

    testWidgets('keyboard activation does not dim the icon', (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        host(button(onPressed: () => taps++, autofocus: true)),
      );
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(taps, 1);
      expect(glyphColor(tester).a, 1);
    });
  });

  group('long press', () {
    testWidgets('gives long press feedback', (tester) async {
      var haptics = 0;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'HapticFeedback.vibrate') haptics++;
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await tester.pumpWidget(
        host(button(onPressed: () {}, onLongPress: () {})),
      );
      await tester.longPress(find.byType(KIconButton));
      await settle(tester);
      expect(haptics, 1);
    });

    testWidgets('fires onLongPress and not onPressed', (tester) async {
      var longs = 0, taps = 0;
      await tester.pumpWidget(
        host(button(onPressed: () => taps++, onLongPress: () => longs++)),
      );
      await tester.longPress(find.byType(KIconButton));
      await settle(tester);
      expect([longs, taps], [1, 0]);
    });

    testWidgets(
      'without a callback shows the tooltip, not the row long press',
      (tester) async {
        var rowLongs = 0;
        await tester.pumpWidget(
          host(
            GestureDetector(
              onLongPress: () => rowLongs++,
              child: button(onPressed: () {}),
            ),
          ),
        );
        expect(find.text('Add'), findsNothing);
        await tester.longPress(find.byType(KIconButton));
        await tester.pump();
        expect(find.text('Add'), findsOneWidget);
        expect(rowLongs, 0);
        await tester.pumpAndSettle(const Duration(seconds: 3));
      },
    );
  });

  group('keyboard', () {
    for (final (name, key) in [
      ('Enter', LogicalKeyboardKey.enter),
      ('NumpadEnter', LogicalKeyboardKey.numpadEnter),
      ('Space', LogicalKeyboardKey.space),
      ('Select', LogicalKeyboardKey.select),
    ]) {
      testWidgets('$name activates the focused button', (tester) async {
        var taps = 0;
        await tester.pumpWidget(
          host(button(onPressed: () => taps++, autofocus: true)),
        );
        await tester.pump();
        await tester.sendKeyEvent(key);
        expect(taps, 1);
      });
    }

    testWidgets('the ring shows for keyboard focus only', (tester) async {
      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTouch;
      await tester.pumpWidget(host(button(onPressed: () {}, autofocus: true)));
      await tester.pump();
      Color ring() =>
          ((tester
                      .widget<DecoratedBox>(
                        find.descendant(
                          of: find.byKey(KIconButton.ringKey),
                          matching: find.byType(DecoratedBox),
                        ),
                      )
                      .decoration)
                  as BoxDecoration)
              .border!
              .top
              .color;
      expect(ring().a, 0);
      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTraditional;
      await tester.pump();
      expect(ring(), scheme(tester).primary);
    });

    testWidgets('ringOnTarget draws the ring round the padded target and '
        'moves nothing', (tester) async {
      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTouch;
      await tester.pumpWidget(
        host(
          const Center(
            child: KIconButton(
              icon: Icons.add,
              tooltip: 'Add',
              onPressed: _noop,
              autofocus: true,
              ringOnTarget: true,
              padding: EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            ),
          ),
        ),
      );
      await tester.pump();
      final glyphBefore = tester.getRect(glyph);
      final targetBefore = tester.getRect(find.byType(KIconButton));
      expect(targetBefore.size, const Size(60, 48));
      Finder ringBox() => find.descendant(
        of: find.byType(KIconButton),
        matching: find.byWidgetPredicate(
          (w) =>
              w is DecoratedBox && w.position == DecorationPosition.foreground,
        ),
      );
      Color ring() =>
          ((tester.widget<DecoratedBox>(ringBox()).decoration) as BoxDecoration)
              .border!
              .top
              .color;
      expect(ring().a, 0);
      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTraditional;
      await tester.pump();
      expect(ring(), scheme(tester).primary);
      expect(tester.getRect(ringBox()), targetBefore, reason: 'whole target');
      expect(tester.getRect(glyph), glyphBefore, reason: 'glyph stays');
      expect(tester.getRect(find.byType(KIconButton)), targetBefore);
      // The ring of the face stays off: one ring only.
      final face = tester.widget<DecoratedBox>(
        find
            .descendant(
              of: find.byKey(KIconButton.ringKey),
              matching: find.byType(DecoratedBox),
            )
            .first,
      );
      expect(((face.decoration) as BoxDecoration).border!.top.color.a, 0);
    });

    testWidgets('ownsPrimaryFocus is true only while the button has focus', (
      tester,
    ) async {
      final other = FocusNode();
      addTearDown(other.dispose);
      await tester.pumpWidget(
        host(
          Column(
            children: [
              button(onPressed: () {}, autofocus: true),
              Focus(focusNode: other, child: const SizedBox(height: 10)),
            ],
          ),
        ),
      );
      await tester.pump();
      expect(KIconButton.ownsPrimaryFocus(), isTrue);
      other.requestFocus();
      await tester.pump();
      expect(KIconButton.ownsPrimaryFocus(), isFalse);
    });
  });

  group('disabled', () {
    testWidgets('no callbacks, 38 % colour, tooltip kept, not focusable', (
      tester,
    ) async {
      await tester.pumpWidget(host(button(autofocus: true)));
      await tester.pump();
      await tester.tap(find.byType(KIconButton));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(
        glyphColor(tester),
        scheme(tester).onSurface.withValues(alpha: 0.38),
      );
      // Tooltip is kept (the "coming soon" buttons rely on it) but excluded
      // from semantics, so `find.byTooltip` does not see it: read the widget.
      final tip = tester.widget<Tooltip>(
        find.descendant(
          of: find.byType(KIconButton),
          matching: find.byType(Tooltip),
        ),
      );
      expect(tip.message, 'Add');
      expect(
        tester
            .widget<FocusableActionDetector>(
              find.byType(FocusableActionDetector),
            )
            .enabled,
        isFalse,
      );
      expect(KIconButton.ownsPrimaryFocus(), isFalse);
    });

    testWidgets('hover does not change a disabled button', (tester) async {
      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTraditional;
      await tester.pumpWidget(host(button()));
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getCenter(find.byType(KIconButton)));
      await tester.pump();
      expect(
        glyphColor(tester),
        scheme(tester).onSurface.withValues(alpha: 0.38),
      );
    });
  });

  testWidgets('a disabled button in a row lets the row take the tap', (
    tester,
  ) async {
    var rowTaps = 0;
    await tester.pumpWidget(
      host(
        GestureDetector(
          onTap: () => rowTaps++,
          child: SizedBox(
            height: 56,
            child: Row(
              children: [
                const Spacer(),
                const KIconButton(
                  icon: Icons.add,
                  tooltip: 'Add',
                  onPressed: null,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(KIconButton));
    await tester.pump(const Duration(milliseconds: 400));
    expect(rowTaps, 1);
  });

  group('colour and cursor', () {
    Future<void> hover(WidgetTester tester) async {
      // Hover and focus highlights only show in traditional (mouse and
      // keyboard) highlight mode, which is what a desktop shell runs in.
      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTraditional;
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getCenter(find.byType(KIconButton)));
      await tester.pump();
    }

    testWidgets('rest onSurfaceVariant, hover onSurface', (tester) async {
      await tester.pumpWidget(host(button(onPressed: () {})));
      expect(glyphColor(tester), scheme(tester).onSurfaceVariant);
      await hover(tester);
      expect(glyphColor(tester), scheme(tester).onSurface);
    });

    // A dialog opened with the mouse runs in touch highlight mode, so its
    // first button shows no focus ring; the mouse must still get its hover.
    testWidgets('hover shows while focus highlights are off', (tester) async {
      await tester.pumpWidget(host(button(onPressed: () {})));
      await hover(tester);
      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTouch;
      await tester.pump();
      expect(glyphColor(tester), scheme(tester).onSurface);
    });

    testWidgets('KIconButtonColors sets rest and hover', (tester) async {
      const rest = Color(0xFFAA0000), over = Color(0xFF0000AA);
      await tester.pumpWidget(
        host(
          KIconButtonColors(
            rest: rest,
            hover: over,
            child: button(onPressed: () {}),
          ),
        ),
      );
      expect(glyphColor(tester), rest);
      await hover(tester);
      expect(glyphColor(tester), over);
    });

    testWidgets('an own colour beats the inherited rest colour', (
      tester,
    ) async {
      const rest = Color(0xFFAA0000), own = Color(0xFF00AA00);
      await tester.pumpWidget(
        host(
          KIconButtonColors(
            rest: rest,
            child: button(onPressed: () {}, color: own),
          ),
        ),
      );
      expect(glyphColor(tester), own);
      await hover(tester);
      expect(glyphColor(tester), scheme(tester).onSurface);
    });

    testWidgets('selected is primary and a selectedIcon replaces the glyph', (
      tester,
    ) async {
      Widget build(bool on) => host(
        Center(
          child: KIconButton(
            icon: Icons.add,
            selectedIcon: Icons.remove,
            selected: on,
            tooltip: 'Add',
            onPressed: () {},
          ),
        ),
      );
      await tester.pumpWidget(build(false));
      expect(tester.widget<Icon>(glyph).icon, Icons.add);
      await tester.pumpWidget(build(true));
      expect(tester.widget<Icon>(glyph).icon, Icons.remove);
      expect(glyphColor(tester), scheme(tester).primary);
    });

    testWidgets('hand cursor when enabled, basic when disabled', (
      tester,
    ) async {
      MouseCursor cursor() => tester
          .widget<FocusableActionDetector>(find.byType(FocusableActionDetector))
          .mouseCursor;
      await tester.pumpWidget(host(button(onPressed: () {})));
      expect(cursor(), SystemMouseCursors.click);
      await tester.pumpWidget(host(button()));
      expect(cursor(), SystemMouseCursors.basic);
    });
  });

  testWidgets('disabling mid-press drops the press look without an error', (
    tester,
  ) async {
    await tester.pumpWidget(host(button(onPressed: () {})));
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(KIconButton)),
    );
    await tester.pump(const Duration(milliseconds: 150));
    expect(glyphColor(tester).a, lessThan(1));
    await tester.pumpWidget(host(button()));
    expect(
      glyphColor(tester),
      scheme(tester).onSurface.withValues(alpha: 0.38),
    );
    await gesture.up();
    await settle(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('disposing mid-pulse leaves no timer or ticker', (tester) async {
    await tester.pumpWidget(host(button(onPressed: () {})));
    await tester.tap(find.byType(KIconButton));
    await tester.pump();
    await tester.pumpWidget(host(const SizedBox()));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
  });

  group('yieldSpace', () {
    testWidgets('a focused Material icon button counts as an icon button', (
      tester,
    ) async {
      final focus = FocusNode();
      addTearDown(focus.dispose);
      await tester.pumpWidget(
        host(
          Center(
            child: Column(
              children: [
                KIconButton.yieldSpace(
                  child: IconButton.filledTonal(
                    focusNode: focus,
                    onPressed: () {},
                    icon: const Icon(Icons.add),
                  ),
                ),
                const Focus(autofocus: false, child: Text('plain')),
              ],
            ),
          ),
        ),
      );
      focus.requestFocus();
      await tester.pump();
      expect(KIconButton.ownsPrimaryFocus(), isTrue);
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      expect(KIconButton.ownsPrimaryFocus(), isFalse);
    });
  });

  group('emphasis', () {
    Widget emphasised({
      KIconEmphasis emphasis = KIconEmphasis.primary,
      VoidCallback? onPressed,
      Color? color,
    }) => Center(
      child: KIconButton(
        icon: Icons.add,
        tooltip: 'Add',
        emphasis: emphasis,
        color: color,
        onPressed: onPressed,
      ),
    );

    testWidgets('normal is the quiet default, primary is the accent', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(emphasised(emphasis: KIconEmphasis.normal, onPressed: () {})),
      );
      expect(glyphColor(tester), scheme(tester).onSurfaceVariant);
      await tester.pumpWidget(host(emphasised(onPressed: () {})));
      expect(glyphColor(tester), scheme(tester).primary);
    });

    testWidgets('a disabled primary button is dimmed like any other', (
      tester,
    ) async {
      await tester.pumpWidget(host(emphasised()));
      expect(
        glyphColor(tester),
        scheme(tester).onSurface.withValues(alpha: 0.38),
      );
    });

    testWidgets('an own colour and a KIconButtonColors scope win', (
      tester,
    ) async {
      const own = Color(0xFF00AA00), scoped = Color(0xFFAA0000);
      await tester.pumpWidget(host(emphasised(onPressed: () {}, color: own)));
      expect(glyphColor(tester), own);
      await tester.pumpWidget(
        host(
          KIconButtonColors(
            rest: scoped,
            child: emphasised(onPressed: () {}),
          ),
        ),
      );
      expect(glyphColor(tester), scoped);
    });
  });

  group('critical emphasis', () {
    Widget critical({bool enabled = true}) => host(
      Center(
        child: KIconButton(
          icon: Icons.add,
          tooltip: 'Delete',
          emphasis: KIconEmphasis.critical,
          onPressed: enabled ? () {} : null,
        ),
      ),
    );

    testWidgets('error at rest', (tester) async {
      await tester.pumpWidget(critical());
      expect(glyphColor(tester), scheme(tester).error);
    });

    testWidgets('disabled is dimmed, not error', (tester) async {
      await tester.pumpWidget(critical(enabled: false));
      expect(glyphColor(tester), isNot(scheme(tester).error));
    });
  });

  group('destructive emphasis', () {
    Widget destructive({Widget Function(Widget)? wrap}) {
      final b = Center(
        child: KIconButton(
          icon: Icons.add,
          tooltip: 'Add',
          emphasis: KIconEmphasis.destructive,
          onPressed: () {},
        ),
      );
      return wrap == null ? b : wrap(b);
    }

    Future<void> hoverIt(WidgetTester tester) async {
      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTraditional;
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getCenter(find.byType(KIconButton)));
      await tester.pump();
    }

    testWidgets('quiet at rest, error on hover', (tester) async {
      await tester.pumpWidget(host(destructive()));
      expect(glyphColor(tester), scheme(tester).onSurfaceVariant);
      await hoverIt(tester);
      expect(glyphColor(tester), scheme(tester).error);
    });

    testWidgets('error with keyboard focus', (tester) async {
      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTraditional;
      await tester.pumpWidget(host(destructive()));
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(glyphColor(tester), scheme(tester).error);
    });

    testWidgets('disabled stays dimmed, never error', (tester) async {
      await tester.pumpWidget(
        host(
          const Center(
            child: KIconButton(
              icon: Icons.add,
              tooltip: 'Add',
              emphasis: KIconEmphasis.destructive,
              onPressed: null,
            ),
          ),
        ),
      );
      expect(
        glyphColor(tester),
        scheme(tester).onSurface.withValues(alpha: 0.38),
      );
    });

    testWidgets('pressed turns error', (tester) async {
      await tester.pumpWidget(host(destructive()));
      final g = await tester.startGesture(
        tester.getCenter(find.byType(KIconButton)),
      );
      await tester.pump(const Duration(milliseconds: 150));
      expect(glyphColor(tester).withValues(alpha: 1), scheme(tester).error);
      await g.up();
      await settle(tester);
    });

    testWidgets('hover under a tinted row colour still turns error', (
      tester,
    ) async {
      const rest = Color(0xFFAA0000), over = Color(0xFF0000AA);
      await tester.pumpWidget(
        host(
          destructive(
            wrap: (b) => KIconButtonColors(rest: rest, hover: over, child: b),
          ),
        ),
      );
      expect(glyphColor(tester), rest);
      await hoverIt(tester);
      expect(glyphColor(tester), scheme(tester).error);
    });

    testWidgets('inside a media card frame hover is error', (tester) async {
      useWindow(tester, const Size(1300, 800));
      await tester.pumpWidget(
        host(
          Align(
            alignment: Alignment.topCenter,
            child: KMediaCard(
              title: 'T',
              selected: true,
              trailing: KIconButton(
                icon: Icons.add,
                tooltip: 'Add',
                emphasis: KIconEmphasis.destructive,
                onPressed: () {},
              ),
            ),
          ),
        ),
      );
      final rest = glyphColor(tester);
      expect(rest, isNot(scheme(tester).error));
      await hoverIt(tester);
      expect(glyphColor(tester), scheme(tester).error);
    });
  });

  group('circle shape', () {
    Widget circle({VoidCallback? onPressed}) => Center(
      child: KIconButton(
        icon: Icons.add,
        tooltip: 'Add',
        onPressed: onPressed,
        shape: KIconButtonShape.circle,
      ),
    );

    Color? fill(WidgetTester tester) {
      final box = tester.widget<DecoratedBox>(
        find
            .descendant(
              of: find.byType(KIconButton),
              matching: find.byType(DecoratedBox),
            )
            .first,
      );
      return (box.decoration as BoxDecoration).color;
    }

    testWidgets('is a round 40 dp target, still one labelled button', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(host(circle(onPressed: () {})));
      expect(tester.getSize(find.byType(KIconButton)), const Size(40, 40));
      expect(
        tester.getSemantics(find.byType(KIconButton)),
        isSemantics(
          label: 'Add',
          isButton: true,
          isEnabled: true,
          hasEnabledState: true,
          hasTapAction: true,
          hasFocusAction: true,
          isFocusable: true,
        ),
      );
      semantics.dispose();
    });

    testWidgets('press shows a 10 % layer that fades back', (tester) async {
      await tester.pumpWidget(host(circle(onPressed: () {})));
      expect(fill(tester)!.a, 0);
      final g = await tester.startGesture(
        tester.getCenter(find.byType(KIconButton)),
      );
      await tester.pump(kPressTimeout);
      final on = scheme(tester).onSurface;
      expect(fill(tester), on.withValues(alpha: 0.10));
      await g.up();
      await settle(tester);
      expect(fill(tester)!.a, 0);
    });

    testWidgets('keyboard focus draws the 2 dp ring, disabled has none', (
      tester,
    ) async {
      await tester.pumpWidget(host(circle(onPressed: () {})));
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final face = tester.widget<DecoratedBox>(
        find
            .descendant(
              of: find.byKey(KIconButton.ringKey),
              matching: find.byType(DecoratedBox),
            )
            .first,
      );
      final border = (face.decoration as BoxDecoration).border! as Border;
      expect(border.top.width, 2);
      expect(border.top.color, scheme(tester).primary);
      await tester.pumpWidget(host(circle()));
      await tester.pump();
      final off = tester.widget<DecoratedBox>(
        find
            .descendant(
              of: find.byKey(KIconButton.ringKey),
              matching: find.byType(DecoratedBox),
            )
            .first,
      );
      final offBorder = (off.decoration as BoxDecoration).border! as Border;
      expect(offBorder.top.color.a, 0);
    });
  });

  group('badge', () {
    Widget button({int? count, bool? selected}) => host(
      Center(
        child: KIconButton(
          icon: KIcons.filter,
          tooltip: 'Lọc',
          selected: selected,
          badgeCount: count,
          badgeSemanticLabel: '$count đang bật',
          onPressed: () {},
        ),
      ),
    );

    for (final (count, text) in [(1, '1'), (9, '9'), (10, '9+'), (12, '9+')]) {
      testWidgets('count $count reads "$text"', (tester) async {
        await tester.pumpWidget(button(count: count));
        expect(find.text(text), findsOneWidget);
      });
    }

    testWidgets('0 and null show no badge', (tester) async {
      await tester.pumpWidget(button(count: 0));
      expect(find.text('0'), findsNothing);
      await tester.pumpWidget(button());
      expect(find.byType(Text), findsNothing);
    });

    testWidgets('badgeDot shows a badge without a number', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        host(
          Center(
            child: KIconButton(
              icon: KIcons.filter,
              tooltip: 'Lọc',
              badgeDot: true,
              badgeSemanticLabel: 'đang lọc',
              onPressed: () {},
            ),
          ),
        ),
      );
      expect(find.byKey(KIconButton.badgeDotKey), findsOneWidget);
      expect(find.byType(Text), findsNothing);
      expect(find.bySemanticsLabel('Lọc, đang lọc'), findsOneWidget);
      await tester.pumpWidget(button());
      expect(find.byKey(KIconButton.badgeDotKey), findsNothing);
      await tester.pumpWidget(button(count: 3));
      expect(find.byKey(KIconButton.badgeDotKey), findsNothing);
      expect(find.text('3'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('badgeDot is drawn in the theme primary colour', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          Center(
            child: KIconButton(
              icon: KIcons.filter,
              tooltip: 'Lọc',
              badgeDot: true,
              onPressed: () {},
            ),
          ),
        ),
      );
      final box = tester.widget<DecoratedBox>(
        find.byKey(KIconButton.badgeDotKey),
      );
      final primary = Theme.of(tester.element(find.byType(KIconButton)))
          .colorScheme
          .primary;
      expect((box.decoration as BoxDecoration).color, primary);
      expect(
        tester.getSize(find.byKey(KIconButton.badgeDotKey)),
        const Size(6, 6),
      );
    });

    testWidgets('badgeDot without a badge phrase keeps the base label', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        host(
          Center(
            child: KIconButton(
              icon: KIcons.filter,
              tooltip: 'Lọc',
              badgeDot: true,
              onPressed: () {},
            ),
          ),
        ),
      );
      expect(find.bySemanticsLabel('Lọc'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('semantics add the badge phrase and toggled', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(button(count: 3, selected: true));
      expect(
        tester.getSemantics(find.byType(KIconButton)),
        isSemantics(
          label: 'Lọc, 3 đang bật',
          isButton: true,
          hasToggledState: true,
          isToggled: true,
          isEnabled: true,
          hasEnabledState: true,
          hasTapAction: true,
          hasFocusAction: true,
          isFocusable: true,
        ),
      );
      await tester.pumpWidget(button(count: 0));
      expect(find.bySemanticsLabel('Lọc'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('badge grows with text scale', (tester) async {
      await tester.pumpWidget(button(count: 12));
      final small = tester.getSize(find.text('9+'));
      await tester.pumpWidget(
        host(
          Center(
            child: KIconButton(
              icon: KIcons.filter,
              tooltip: 'Lọc',
              badgeCount: 12,
              onPressed: () {},
            ),
          ),
          textScale: 2,
        ),
      );
      expect(tester.getSize(find.text('9+')).width, greaterThan(small.width));
    });
  });

  group('busy', () {
    Widget busyButton({required bool busy}) => Center(
      child: KIconButton(
        icon: Icons.add,
        tooltip: 'Add',
        busy: busy,
        autofocus: true,
        onPressed: () {},
      ),
    );

    testWidgets('the layout size does not change', (tester) async {
      await tester.pumpWidget(host(busyButton(busy: false)));
      final idle = tester.getSize(find.byType(KIconButton));
      await tester.pumpWidget(host(busyButton(busy: true)));
      expect(tester.getSize(find.byType(KIconButton)), idle);
    });

    testWidgets('one round onSurface ring when focused', (tester) async {
      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTraditional;
      addTearDown(
        () => FocusManager.instance.highlightStrategy =
            FocusHighlightStrategy.automatic,
      );
      await tester.pumpWidget(host(busyButton(busy: true)));
      await tester.pump();
      final onSurface = scheme(tester).onSurface;
      final rings = find
          .descendant(
            of: find.byType(KIconButton),
            matching: find.byWidgetPredicate(
              (w) =>
                  w is DecoratedBox &&
                  w.decoration is BoxDecoration &&
                  (w.decoration as BoxDecoration).shape == BoxShape.circle &&
                  (w.decoration as BoxDecoration).border?.top.color ==
                      onSurface,
            ),
          )
          .evaluate();
      expect(rings, hasLength(1));
      final box = tester.getRect(find.byType(KIconButton));
      final ring = tester.getRect(find.byWidget(rings.single.widget));
      // 32 dp busy ring plus a 3 dp gap each side.
      expect(ring.width, 32 + 2 * 3);
      expect(ring.center, box.center);
    });

    testWidgets('the glyph keeps its own colours', (tester) async {
      await tester.pumpWidget(host(busyButton(busy: true)));
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getCenter(find.byType(KIconButton)));
      await tester.pump();
      expect(glyphColor(tester), scheme(tester).onSurface);
    });
  });
}
