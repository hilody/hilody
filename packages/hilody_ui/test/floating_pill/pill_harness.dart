import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:hilody_ui/src/widgets/floating_pill/k_floating_pill_face.dart';
import 'package:material_ui/material_ui.dart';

const pillArea = Size(400, 800);

/// The height, 0 to 1, that puts the top of the pill at [top] in [pillArea]
/// without insets: it stands between 8 and 736.
double heightAt(double top) => (top - 8) / 728;

class PillLog {
  final events = <String>[];
  (KPillSide, double)? placed;
  int coverBuilds = 0;
  int actionBuilds = 0;
}

class PillSetup {
  KPillSide side = KPillSide.right;
  double? height = heightAt(400);
  ValueListenable<double?>? floor;
  KFloatingPillController? controller;
  Duration? hideAfter;
  int actions = 2;
  bool hidden = false;
  MediaQueryData Function(MediaQueryData)? media;
  Brightness brightness = Brightness.light;
}

Future<PillLog> pumpPill(
  WidgetTester tester, [
  PillSetup? setup,
  PillLog? into,
  Widget? below,
]) async {
  final s = setup ?? PillSetup();
  final log = into ?? PillLog();
  tester.view
    ..physicalSize = pillArea
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final cover = Builder(
    builder: (_) {
      log.coverBuilds++;
      return const ColoredBox(color: Color(0xFF00FF00));
    },
  );
  final actions = [
    for (var i = 0; i < s.actions; i++)
      Builder(
        builder: (_) {
          log.actionBuilds++;
          return KIconButton(
            icon: KIcons.close,
            tooltip: 'b$i',
            onPressed: () => log.events.add('b$i'),
          );
        },
      ),
  ];
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(brightness: s.brightness),
      builder: (context, child) => MediaQuery(
        data: s.media?.call(MediaQuery.of(context)) ?? MediaQuery.of(context),
        child: child!,
      ),
      home: Stack(
        children: [
          ?below,
          Positioned.fill(
            child: KFloatingPill(
              cover: cover,
              actions: actions,
              side: s.side,
              height: s.height,
              floor: s.floor,
              controller: s.controller,
              hideAfter: s.hideAfter,
              hiddenOpacity: 0.6,
              hidden: s.hidden,
              onPlaced: (side, y) => log.placed = (side, y),
              onCoverTap: () => log.events.add('tap'),
              onCoverHold: () => log.events.add('hold'),
              semanticLabel: 'Player',
              coverLabel: 'Open',
              coverHoldLabel: 'Change style',
              tuckedLabel: 'Show',
            ),
          ),
        ],
      ),
    ),
  );
  return log;
}

final pillFace = find.byType(KPillFace);
Rect pillRect(WidgetTester tester) => tester.getRect(pillFace);

/// The cover's centre, or the centre of button [button].
Offset pillSpot(WidgetTester tester, [int? button]) =>
    pillRect(tester).topLeft +
    Offset(button == null ? 28 : 56 + 24 + 48.0 * button, 28);

/// Drags by [total] in [steps] moves [every] apart and lifts [rest] later.
Future<void> dragPill(
  WidgetTester tester,
  Offset from,
  Offset total, {
  int steps = 4,
  Duration every = const Duration(milliseconds: 16),
  Duration rest = Duration.zero,
}) async {
  final gesture = await tester.startGesture(from);
  var at = Duration.zero;
  for (var i = 0; i < steps; i++) {
    at += every;
    await gesture.moveBy(total / steps.toDouble(), timeStamp: at);
  }
  await gesture.up(timeStamp: at + rest);
  await tester.pumpAndSettle();
}

/// A drag whose finger stood still before lifting.
Future<void> placePill(WidgetTester tester, Offset from, Offset total) =>
    dragPill(tester, from, total, rest: const Duration(milliseconds: 200));

/// The last place the pill reported, its height given as a top in px.
void expectPlaced(PillLog log, KPillSide side, double top) {
  expect(log.placed?.$1, side);
  expect(log.placed?.$2, closeTo(heightAt(top), 1e-6));
}

/// Nearly there, as the spring stops within its tolerance.
Matcher near(double value) => closeTo(value, 0.5);

Future<void> waitSeconds(WidgetTester tester, int seconds) async {
  await tester.pump(Duration(seconds: seconds));
  await tester.pumpAndSettle();
}

double pillOpacity(WidgetTester tester) => tester
    .widget<AnimatedOpacity>(
      find.ancestor(of: pillFace, matching: find.byType(AnimatedOpacity)),
    )
    .opacity;
