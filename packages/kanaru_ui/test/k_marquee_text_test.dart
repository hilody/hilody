import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:kanaru_ui/src/widgets/k_marquee_text_loop.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';

const _long = 'Bohemian Rhapsody - Remastered 2011';
const _other = 'Somebody That I Used to Know (Live)';
const _style = TextStyle(fontSize: 10);
const _ms = Duration(milliseconds: 1);

Widget _label(
  String text, {
  bool active = true,
  bool tickers = true,
  double width = 100,
}) => TickerMode(
  enabled: tickers,
  child: Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: width,
      child: KMarqueeText(text, style: _style, active: active),
    ),
  ),
);

/// Pumps the widget, then one frame so the ticker has its start time.
Future<void> _start(
  WidgetTester tester,
  Widget child, {
  double textScale = 1,
  bool reduceMotion = false,
}) async {
  await tester.pumpWidget(
    host(child, textScale: textScale, reduceMotion: reduceMotion),
  );
  await tester.pump();
}

KMarqueeLoopState _loop(WidgetTester tester) =>
    tester.state<KMarqueeLoopState>(find.byType(KMarqueeLoop));

Future<void> _pumpSeconds(WidgetTester tester, double s) =>
    tester.pump(_ms * (s * 1000).round());

/// Seconds from the start to the end of one loop.
double _loopSeconds(KMarqueeLoopState s) =>
    KMotion.marqueeWait.inMicroseconds / 1e6 + s.loop / KMotion.marqueeSpeed;

void main() {
  testWidgets('text that fits is a plain Text with no ticker', (tester) async {
    await _start(tester, _label('Blinding Lights', width: 400));
    expect(find.byType(KMarqueeLoop), findsNothing);
    expect(find.byType(ShaderMask), findsNothing);
    expect(find.text('Blinding Lights'), findsOneWidget);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('waits, then slides at the token speed', (tester) async {
    await _start(tester, _label(_long));
    expect(find.byType(ShaderMask), findsOneWidget);
    await _pumpSeconds(tester, 1.9);
    expect(_loop(tester).offset, 0);
    await _pumpSeconds(tester, 1.1);
    expect(_loop(tester).offset, closeTo(KMotion.marqueeSpeed, 1));
  });

  testWidgets('wraps to the start and waits again', (tester) async {
    await _start(tester, _label(_long));
    final state = _loop(tester);
    final loop = _loopSeconds(state);
    await _pumpSeconds(tester, loop - 0.1);
    expect(state.offset, closeTo(state.loop - 3.5, 1));
    await _pumpSeconds(tester, 0.2);
    expect(state.offset, 0);
    await _pumpSeconds(tester, 1.5);
    expect(state.offset, 0);
    await _pumpSeconds(tester, 1.5);
    expect(state.offset, greaterThan(0));
  });

  testWidgets('left fade grows after the start and shrinks before the wrap', (
    tester,
  ) async {
    await _start(tester, _label(_long));
    final state = _loop(tester);
    expect(state.leftFade, 0);
    await _pumpSeconds(tester, 2.2);
    expect(state.leftFade, closeTo(state.offset, 0.01));
    expect(state.leftFade, lessThan(KMotion.marqueeFade));
    await _pumpSeconds(tester, 1);
    expect(state.leftFade, KMotion.marqueeFade);
    await _pumpSeconds(tester, _loopSeconds(state) - 3.2 - 0.1);
    expect(state.leftFade, closeTo(state.loop - state.offset, 0.01));
    expect(state.leftFade, lessThan(KMotion.marqueeFade));
  });

  testWidgets('a new text goes back to the start and waits', (tester) async {
    await _start(tester, _label(_long));
    await _pumpSeconds(tester, 4);
    expect(_loop(tester).offset, greaterThan(0));
    await tester.pumpWidget(host(_label(_other)));
    expect(_loop(tester).offset, 0);
    await tester.pump();
    await _pumpSeconds(tester, 1.9);
    expect(_loop(tester).offset, 0);
  });

  testWidgets('a new width goes back to the start', (tester) async {
    await _start(tester, _label(_long));
    await _pumpSeconds(tester, 4);
    await tester.pumpWidget(host(_label(_long, width: 120)));
    expect(_loop(tester).offset, 0);
  });

  testWidgets('inactive: stays at the start with no frames, re-waits on', (
    tester,
  ) async {
    await _start(tester, _label(_long));
    await _pumpSeconds(tester, 4);
    await tester.pumpWidget(host(_label(_long, active: false)));
    await tester.pump();
    expect(_loop(tester).offset, 0);
    expect(find.byType(ShaderMask), findsOneWidget);
    expect(tester.binding.hasScheduledFrame, isFalse);

    await tester.pumpWidget(host(_label(_long)));
    await tester.pump();
    await _pumpSeconds(tester, 1.9);
    expect(_loop(tester).offset, 0);
    await _pumpSeconds(tester, 1.1);
    expect(_loop(tester).offset, greaterThan(0));
  });

  testWidgets('hover holds the position and the remaining wait', (
    tester,
  ) async {
    await _start(tester, _label(_long));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(700, 500));
    addTearDown(mouse.removePointer);

    await _pumpSeconds(tester, 1);
    await mouse.moveTo(const Offset(20, 5));
    await tester.pump();
    await _pumpSeconds(tester, 5);
    expect(_loop(tester).offset, 0);
    expect(tester.binding.hasScheduledFrame, isFalse);
    await mouse.moveTo(const Offset(700, 500));
    await tester.pump();
    await _pumpSeconds(tester, 0.9);
    expect(_loop(tester).offset, 0);
    await _pumpSeconds(tester, 0.2);
    expect(_loop(tester).offset, closeTo(KMotion.marqueeSpeed * 0.1, 1));

    await _pumpSeconds(tester, 1);
    final held = _loop(tester).offset;
    await mouse.moveTo(const Offset(20, 5));
    await tester.pump();
    await _pumpSeconds(tester, 3);
    expect(_loop(tester).offset, held);
    await mouse.moveTo(const Offset(700, 500));
    await tester.pump();
    await _pumpSeconds(tester, 1);
    expect(_loop(tester).offset, closeTo(held + KMotion.marqueeSpeed, 1));
  });

  testWidgets('tickers off stop it, back on restarts from the start', (
    tester,
  ) async {
    await _start(tester, _label(_long));
    await _pumpSeconds(tester, 4);
    expect(_loop(tester).offset, greaterThan(0));
    await tester.pumpWidget(host(_label(_long, tickers: false)));
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(_loop(tester).offset, 0);

    await tester.pumpWidget(host(_label(_long)));
    await tester.pump();
    await _pumpSeconds(tester, 1.9);
    expect(_loop(tester).offset, 0);
    await _pumpSeconds(tester, 1.1);
    expect(_loop(tester).offset, greaterThan(0));
  });

  testWidgets('reduced motion is a static ellipsis without a ticker', (
    tester,
  ) async {
    await _start(tester, _label(_long), reduceMotion: true);
    expect(find.byType(KMarqueeLoop), findsNothing);
    expect(find.byType(ShaderMask), findsNothing);
    expect(
      tester.widget<Text>(find.text(_long)).overflow,
      TextOverflow.ellipsis,
    );
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('text scale 2 makes the loop longer, same speed', (tester) async {
    await _start(tester, _label(_long));
    final normal = _loop(tester).loop;
    await tester.pumpWidget(const SizedBox());
    await _start(tester, _label(_long), textScale: 2);
    final state = _loop(tester);
    expect(state.loop, greaterThan(normal));
    await _pumpSeconds(tester, 3);
    expect(state.offset, closeTo(KMotion.marqueeSpeed, 1));
  });

  testWidgets('one semantics label, the copy is excluded', (tester) async {
    final handle = tester.ensureSemantics();
    await _start(tester, _label(_long));
    expect(find.bySemanticsLabel(_long), findsOneWidget);
    handle.dispose();
  });

  testWidgets('dispose while waiting and while sliding is clean', (
    tester,
  ) async {
    await _start(tester, _label(_long));
    await _pumpSeconds(tester, 1);
    await tester.pumpWidget(const SizedBox());
    expect(tester.takeException(), isNull);

    await _start(tester, _label(_long));
    await _pumpSeconds(tester, 4);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('a box narrower than two fades keeps the fades ordered', (
    tester,
  ) async {
    await _start(tester, _label(_long, width: 30));
    final state = _loop(tester);
    expect(state.fadeWidth, 15);
    for (var i = 0; i < 12; i++) {
      await _pumpSeconds(tester, 1);
      expect(tester.takeException(), isNull);
      expect(state.leftFade, lessThanOrEqualTo(15));
    }
  });

  testWidgets('a touch pointer does not pause the loop', (tester) async {
    await _start(tester, _label(_long));
    final touch = await tester.startGesture(const Offset(20, 5));
    await _pumpSeconds(tester, 3);
    expect(_loop(tester).offset, closeTo(KMotion.marqueeSpeed, 1));
    await touch.up();
    await tester.pump();
    final held = _loop(tester).offset;
    await _pumpSeconds(tester, 1);
    expect(_loop(tester).offset, closeTo(held + KMotion.marqueeSpeed, 1));
  });
}
