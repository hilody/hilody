import 'dart:ui' show Locale, Size, Tristate;

import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/ui/sound/sound_speed_section.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'sound_test_host.dart';

/// Holds the speed like the sheet does: a reported change comes back as the
/// value in the next frame. [locked] passes a reason.
class _Host extends StatefulWidget {
  const _Host({required this.reports, this.start = 1, this.locked});

  final List<double> reports;
  final double start;
  final String? locked;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  late double value = widget.start;

  @override
  Widget build(BuildContext context) => SoundSpeedSection(
    value: value,
    lockedReason: widget.locked,
    onChanged: (v) {
      widget.reports.add(v);
      setState(() => value = v);
    },
  );
}

Finder _step(String tooltip) =>
    find.byWidgetPredicate((w) => w is KIconButton && w.tooltip == tooltip);

bool _chipOn(WidgetTester tester, String label) =>
    tester
        .getSemantics(find.widgetWithText(KChip, label))
        .flagsCollection
        .isSelected ==
    Tristate.isTrue;

void main() {
  late List<double> reports;
  setUp(() => reports = []);

  Future<void> pumpSpeed(
    WidgetTester tester, {
    double start = 1,
    String? locked,
    Size size = const Size(412, 900),
    double textScale = 1,
    Locale? locale,
  }) => pumpPlain(
    tester,
    _Host(reports: reports, start: start, locked: locked),
    size: size,
    textScale: textScale,
    locale: locale,
  );

  group('shown value and chips', () {
    for (final (speed, text) in [
      (1.0, '1.00×'),
      (1.25, '1.25×'),
      (1.1, '1.10×'),
      (0.5, '0.50×'),
      (2.0, '2.00×'),
    ]) {
      testWidgets('speed $text', (tester) async {
        await pumpSpeed(tester, start: speed);
        final field = find.bySemanticsLabel(
          'Speed $text, tap to type a number',
        );
        expect(field, findsOneWidget);
        final value = sliderOf(tester).value;
        expect(value, speed);
        // Only an exact quick pick is tinted; 1.1 tints none.
        final on = [
          for (final c in const ['0.75', '1.00', '1.25', '1.50', '2.00'])
            if (_chipOn(tester, c)) c,
        ];
        expect(
          on,
          const [
                '0.75',
                '1.00',
                '1.25',
                '1.50',
                '2.00',
              ].contains(text.replaceAll('×', ''))
              ? [text.replaceAll('×', '')]
              : isEmpty,
        );
        expect(
          tester.widget<KIconButton>(_step('Slower by 0.05')).onPressed,
          speed == 0.5 ? isNull : isNotNull,
        );
        expect(
          tester.widget<KIconButton>(_step('Faster by 0.05')).onPressed,
          speed == 2 ? isNull : isNotNull,
        );
      });
    }

    testWidgets('the ends sit under the slider and the slider has 30 steps', (
      tester,
    ) async {
      await pumpSpeed(tester);
      final slider = sliderOf(tester);
      expect([slider.min, slider.max, slider.divisions], [0.5, 2, 30]);
      expect(slider.drag, KSliderDrag.exclusive);
      final box = tester.getRect(find.byType(KSlider));
      expect(
        tester.getTopLeft(find.text('0.50×').first).dx,
        closeTo(box.left, 1),
      );
      expect(
        tester.getTopRight(find.text('2.00×').first).dx,
        closeTo(box.right, 1),
      );
    });

    testWidgets('Vietnamese: comma decimals and words', (tester) async {
      await pumpSpeed(tester, start: 1.25, locale: const Locale('vi'));
      expect(find.text('Tốc độ'), findsOneWidget);
      expect(find.text('1,25×'), findsWidgets);
      expect(find.text('0,50×'), findsOneWidget);
      expect(find.text('0,75'), findsOneWidget);
      expect(find.text('Chậm hơn 0,05'), findsNothing, reason: 'a tooltip');
      expect(
        find.bySemanticsLabel('Tốc độ 1,25×, chạm để nhập số'),
        findsOneWidget,
      );
    });

    testWidgets('360 wide at 200 % text: no overflow', (tester) async {
      await pumpSpeed(
        tester,
        start: 1.25,
        size: const Size(360, 640),
        textScale: 2,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('animations off still draws everything', (tester) async {
      await pumpPlain(tester, _Host(reports: reports), disableAnimations: true);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('1.50'));
      await tester.pump();
      expect(reports, [1.5]);
    });
  });

  group('chips and the slider', () {
    testWidgets('a chip applies at once and tints', (tester) async {
      await pumpSpeed(tester);
      await tester.tap(find.widgetWithText(KChip, '1.50'));
      await tester.pump();
      expect(reports, [1.5]);
      expect(_chipOn(tester, '1.50'), isTrue);
      await tester.tap(find.widgetWithText(KChip, '1.00'));
      await tester.pump();
      expect(reports, [1.5, 1]);
      expect(
        _chipOn(tester, '1.00'),
        isTrue,
        reason: 'the reset is the 1× chip',
      );
    });

    testWidgets('a drag moves the number with the finger, reports on release', (
      tester,
    ) async {
      await pumpSpeed(tester);
      final box = tester.getRect(find.byType(KSlider));
      final g = await tester.startGesture(
        Offset(box.left + box.width / 3, box.center.dy),
      );
      await g.moveTo(Offset(box.right - 1, box.center.dy));
      await tester.pump();
      expect(find.bySemanticsLabel(RegExp('Speed 2.00×')), findsOneWidget);
      expect(
        reports,
        isEmpty,
        reason: 'nothing is sent while the finger moves',
      );
      await g.up();
      await tester.pump();
      expect(reports, [2.0]);
    });

    testWidgets('a vertical and a diagonal drag still count by position', (
      tester,
    ) async {
      await pumpSpeed(tester);
      final box = tester.getRect(find.byType(KSlider));
      final start = Offset(box.left + box.width / 3, box.center.dy);
      final g = await tester.startGesture(start);
      await g.moveTo(start + const Offset(0, -120));
      await g.moveTo(start + Offset(box.width / 3, -200));
      await g.up();
      await tester.pump();
      expect(reports, hasLength(1));
      expect(reports.single, closeTo(1.5, 0.06));
    });

    testWidgets('arrow keys step 0.05; two in one frame lose none', (
      tester,
    ) async {
      await pumpSpeed(tester);
      final box = tester.getRect(find.byType(KSlider));
      // A tap on the thumb focuses the slider and keeps the speed.
      await tester.tapAt(Offset(box.left + box.width / 3, box.center.dy));
      await tester.pump();
      reports.clear();
      await simulateKeyDownEvent(LogicalKeyboardKey.arrowRight);
      await simulateKeyDownEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(reports.last, closeTo(1.1, 1e-9));
      expect(reports, hasLength(2));
      await simulateKeyUpEvent(LogicalKeyboardKey.arrowRight);
    });

    testWidgets('a wheel notch steps 0.05', (tester) async {
      await pumpSpeed(tester);
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(
        pointer.hover(tester.getCenter(find.byType(KSlider))),
      );
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, -60)));
      await tester.pump();
      expect(reports, [1.05]);
    });

    testWidgets('a screen reader increase steps once', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpSpeed(tester);
      tester.semantics.performAction(
        find.semantics.byLabel('Playback speed'),
        SemanticsAction.increase,
      );
      await tester.pump();
      expect(reports, [1.05]);
      handle.dispose();
    });
  });
}
