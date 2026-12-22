import 'package:flutter/semantics.dart' show SemanticsAction;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';

Widget _button({
  required bool visible,
  VoidCallback? onPressed,
  String? tooltip,
}) => Center(
  child: SetupNextButton(
    visible: visible,
    onPressed: onPressed,
    semanticLabel: 'Continue',
    disabledTooltip: tooltip,
  ),
);

void main() {
  for (final (name, brightness, scale) in hostVariants) {
    testWidgets('is 64 x 64 and primary ($name)', (tester) async {
      useWindow(tester, const Size(360, 800));
      await tester.pumpWidget(
        host(
          _button(visible: true, onPressed: () {}),
          brightness: brightness,
          textScale: scale,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byType(SetupNextButton)), const Size(64, 64));
      final scheme = Theme.of(tester.element(find.byIcon(KIcons.arrowForward)))
          .colorScheme;
      final material = tester.widget<Material>(
        find
            .descendant(
              of: find.byType(SetupNextButton),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(material.color, scheme.primary);
    });
  }

  testWidgets('busy: a progress ring, no arrow, no tap, spoken as working', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    var taps = 0;
    await tester.pumpWidget(
      host(
        Center(
          child: SetupNextButton(
            visible: true,
            onPressed: () => taps++,
            semanticLabel: 'Continue',
            busy: true,
            busyLabel: 'Finishing',
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    // A clear arc already in the first frame, not a dot that grows.
    expect(
      tester
          .widget<CircularProgressIndicator>(
            find.byType(CircularProgressIndicator),
          )
          .value,
      isNotNull,
    );
    expect(find.byIcon(KIcons.arrowForward), findsNothing);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Finishing')),
      isSemantics(isButton: true, isEnabled: false),
    );
    expect(find.bySemanticsLabel('Continue'), findsNothing);
    // Not dimmed like a disabled arrow: it is working.
    expect(find.byType(Opacity), findsNothing);
    await tester.tap(find.byType(SetupNextButton));
    expect(taps, 0);
  });

  testWidgets('taps call back when enabled', (tester) async {
    useWindow(tester, const Size(400, 800));
    var taps = 0;
    await tester.pumpWidget(
      host(_button(visible: true, onPressed: () => taps++)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(SetupNextButton));
    expect(taps, 1);
  });

  testWidgets('a screen reader can press it, but not when disabled', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    final handle = tester.ensureSemantics();
    var taps = 0;
    await tester.pumpWidget(
      host(_button(visible: true, onPressed: () => taps++)),
    );
    await tester.pumpAndSettle();
    tester.semantics.performAction(
      find.semantics.byLabel('Continue'),
      SemanticsAction.tap,
    );
    expect(taps, 1);
    await tester.pumpWidget(host(_button(visible: true)));
    await tester.pumpAndSettle();
    expect(
      tester
          .getSemantics(find.bySemanticsLabel('Continue'))
          .getSemanticsData()
          .hasAction(SemanticsAction.tap),
      isFalse,
    );
    handle.dispose();
  });

  testWidgets('hidden: not tappable and not in the semantics tree', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    final handle = tester.ensureSemantics();
    var taps = 0;
    await tester.pumpWidget(
      host(_button(visible: false, onPressed: () => taps++)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(SetupNextButton), warnIfMissed: false);
    expect(taps, 0);
    expect(find.bySemanticsLabel('Continue'), findsNothing);
    handle.dispose();
  });

  testWidgets('hidden: the keyboard cannot reach or press it', (tester) async {
    useWindow(tester, const Size(400, 800));
    var taps = 0;
    await tester.pumpWidget(
      host(_button(visible: true, onPressed: () => taps++)),
    );
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(taps, 1);
    // It goes while it holds the focus, then Tab cannot find it again.
    await tester.pumpWidget(
      host(_button(visible: false, onPressed: () => taps++)),
    );
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(taps, 1);
  });

  testWidgets('scales in when it appears', (tester) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(host(_button(visible: false, onPressed: () {})));
    await tester.pumpAndSettle();
    await tester.pumpWidget(host(_button(visible: true, onPressed: () {})));
    await tester.pump(const Duration(milliseconds: 60));
    final transition = tester.widget<ScaleTransition>(
      find.descendant(
        of: find.byType(SetupNextButton),
        matching: find.byType(ScaleTransition),
      ),
    );
    expect(transition.scale.value, inExclusiveRange(0, 1));
    await tester.pumpAndSettle();
    expect(transition.scale.value, 1);
    expect(tester.getSize(find.byType(SetupNextButton)), const Size(64, 64));
  });

  testWidgets('reduced motion: no scale animation', (tester) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(
      host(_button(visible: false, onPressed: () {}), reduceMotion: true),
    );
    await tester.pumpWidget(
      host(_button(visible: true, onPressed: () {}), reduceMotion: true),
    );
    await tester.pump();
    final scale = tester.widget<AnimatedScale>(find.byType(AnimatedScale));
    expect(scale.duration, Duration.zero);
  });

  testWidgets('disabled: dimmed, inert, tooltip on long press', (tester) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(
      host(_button(visible: true, tooltip: 'Add at least one folder')),
    );
    await tester.pumpAndSettle();
    final opacity = tester.widget<Opacity>(
      find.descendant(
        of: find.byType(SetupNextButton),
        matching: find.byType(Opacity),
      ),
    );
    expect(opacity.opacity, lessThan(0.5));
    await tester.longPress(find.byType(SetupNextButton));
    await tester.pumpAndSettle();
    expect(find.text('Add at least one folder'), findsOneWidget);
  });

  testWidgets('enabled button has no tooltip', (tester) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(
      host(_button(visible: true, onPressed: () {}, tooltip: 'unused')),
    );
    await tester.pumpAndSettle();
    await tester.longPress(find.byType(SetupNextButton));
    await tester.pumpAndSettle();
    expect(find.text('unused'), findsNothing);
  });
}
