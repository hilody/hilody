import 'dart:math' as math;

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';

Widget _button({
  bool playing = true,
  bool loading = false,
  bool filled = false,
  double? size,
  VoidCallback? onPressed,
  String? semanticLabel,
}) => Center(
  child: KPlayButton(
    playing: playing,
    loading: loading,
    filled: filled,
    size: size,
    iconSize: filled ? 32 : 24,
    tooltip: 'Tạm dừng',
    semanticLabel: semanticLabel,
    onPressed: onPressed ?? () {},
  ),
);

final _overlay = find.byKey(KPlayButton.loadingKey);

/// Nothing is faded or swapped over the icon.
void _expectIconWhole(WidgetTester tester) {
  expect(find.byIcon(KIcons.pause), findsOneWidget);
  expect(tester.getSize(find.byIcon(KIcons.pause)), isNot(Size.zero));
  expect(
    find.ancestor(
      of: find.byIcon(KIcons.pause),
      matching: find.descendant(
        of: find.byType(KPlayButton),
        matching: find.byWidgetPredicate(
          (w) => w is Opacity || w is AnimatedOpacity,
        ),
      ),
    ),
    findsNothing,
  );
}

bool _loadingDrawn(WidgetTester tester) =>
    tester.widget<CustomPaint>(_overlay).painter != null;

void main() {
  for (final filled in [false, true]) {
    final look = filled ? 'filled' : 'plain';

    testWidgets('$look: same size with and without loading', (tester) async {
      await tester.pumpWidget(host(_button(filled: filled, size: 72)));
      final idle = tester.getSize(find.byType(KPlayButton));
      await tester.pumpWidget(
        host(_button(filled: filled, size: 72, loading: true)),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.getSize(find.byType(KPlayButton)), idle);
      if (filled) expect(idle, const Size(72, 72));
    });

    testWidgets('$look: the icon stays whole and as big while loading', (
      tester,
    ) async {
      await tester.pumpWidget(host(_button(filled: filled)));
      final idle = tester.getRect(find.byIcon(KIcons.pause));
      expect(_loadingDrawn(tester), isFalse);
      await tester.pumpWidget(host(_button(filled: filled, loading: true)));
      await tester.pump(const Duration(seconds: 1));
      expect(_loadingDrawn(tester), isTrue);
      _expectIconWhole(tester);
      expect(tester.getRect(find.byIcon(KIcons.pause)), idle);
    });

    testWidgets('$look: loading to loading does not restart', (tester) async {
      await tester.pumpWidget(host(_button(filled: filled, loading: true)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpWidget(
        host(_button(filled: filled, loading: true, semanticLabel: 'Đang tải')),
      );
      await tester.pump(const Duration(milliseconds: 100));
      // 500 ms of one turn in 1.1 s, from the top.
      final angle = -math.pi / 2 + 2 * math.pi * 500 / 1100;
      expect(
        _overlay,
        paints..something(
          (method, arguments) =>
              method == #drawArc &&
              ((arguments[1] as double) - angle).abs() < 0.001,
        ),
      );
    });

    testWidgets('$look: playing with no load runs no frames', (tester) async {
      await tester.pumpWidget(host(_button(filled: filled)));
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('$look: loading ends with the ring landing, then rest', (
      tester,
    ) async {
      await tester.pumpWidget(host(_button(filled: filled, loading: true)));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpWidget(host(_button(filled: filled)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      expect(_loadingDrawn(tester), isTrue);
      await tester.pump(KMotion.ringLoadingOut);
      await tester.pump();
      expect(_loadingDrawn(tester), isFalse);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('$look: a pause while loading is normal at once', (
      tester,
    ) async {
      await tester.pumpWidget(host(_button(filled: filled, loading: true)));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpWidget(
        host(_button(filled: filled, loading: true, playing: false)),
      );
      expect(_loadingDrawn(tester), isFalse);
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('$look: semantics is one button with the given label', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        host(
          _button(
            filled: filled,
            loading: true,
            semanticLabel: 'Tạm dừng, đang tải',
          ),
        ),
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('Tạm dừng, đang tải')),
        isSemantics(label: 'Tạm dừng, đang tải', isButton: true),
      );
      handle.dispose();
    });

    testWidgets('$look: tap calls onPressed while loading', (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        host(_button(filled: filled, loading: true, onPressed: () => taps++)),
      );
      await tester.tap(find.byType(KPlayButton));
      expect(taps, 1);
    });

    testWidgets('$look: reduced motion keeps the icon and runs no frames', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(_button(filled: filled, loading: true), reduceMotion: true),
      );
      await tester.pump();
      _expectIconWhole(tester);
      expect(tester.binding.hasScheduledFrame, isFalse);
      // A dashed ring: many arcs, not one.
      expect(
        _overlay,
        paints
          ..arc()
          ..arc()
          ..arc(),
      );
    });

    testWidgets('$look: disposed while loading leaves no ticker', (
      tester,
    ) async {
      await tester.pumpWidget(host(_button(filled: filled, loading: true)));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpWidget(host(const SizedBox()));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('$look: a muted subtree (TickerMode off) schedules no frame', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          TickerMode(
            enabled: false,
            child: _button(filled: filled, loading: true),
          ),
        ),
      );
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('$look: text 200 % does not change the size', (tester) async {
      await tester.pumpWidget(
        host(_button(filled: filled, size: 72, loading: true)),
      );
      final normal = tester.getSize(find.byType(KPlayButton));
      await tester.pumpWidget(
        host(_button(filled: filled, size: 72, loading: true), textScale: 2.0),
      );
      expect(tester.getSize(find.byType(KPlayButton)), normal);
    });
  }

  testWidgets('filled: fill takes the disc away and gives it back', (
    tester,
  ) async {
    Future<ButtonStyle?> style(double? fill, {bool loading = false}) async {
      await tester.pumpWidget(
        host(
          Center(
            child: KPlayButton(
              playing: true,
              loading: loading,
              filled: true,
              size: 72,
              fill: fill ?? 1,
              tooltip: 'Tạm dừng',
              onPressed: () {},
            ),
          ),
        ),
      );
      return tester.widget<IconButton>(find.byType(IconButton)).style;
    }

    final scheme = buildHilodyTheme(brightness: Brightness.light).colorScheme;
    final whole = await style(null);
    final full = await style(1);
    expect(full?.backgroundColor?.resolve({}), isNull);
    expect(full?.foregroundColor?.resolve({}), isNull);
    expect(full, whole);

    final none = await style(0);
    expect(none!.backgroundColor!.resolve({})!.a, 0);
    expect(none.foregroundColor!.resolve({}), scheme.onSurfaceVariant);

    await style(0, loading: true);
    await tester.pump(const Duration(seconds: 1));
    expect(
      _overlay,
      paints..something(
        (method, arguments) =>
            method == #drawCircle && (arguments[2] as Paint).color.a == 0,
      ),
    );
  });

  group('layout under any parent', () {
    final parents = <String, Widget Function(Widget)>{
      'row': (b) =>
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [b]),
      'column row row': (b) => Column(
        children: [
          Row(
            children: [
              Row(mainAxisSize: MainAxisSize.min, children: [b]),
            ],
          ),
        ],
      ),
      'center': (b) => Center(child: b),
    };
    for (final filled in [false, true]) {
      for (final e in parents.entries) {
        testWidgets('${filled ? 'filled' : 'plain'} in ${e.key}', (
          tester,
        ) async {
          Widget build(bool loading) => host(
            e.value(
              KPlayButton(
                playing: true,
                loading: loading,
                filled: filled,
                size: filled ? 48 : null,
                iconSize: 24,
                tooltip: 'Tạm dừng',
                onPressed: () {},
              ),
            ),
          );
          await tester.pumpWidget(build(false));
          final idle = tester.getSize(find.byType(KPlayButton));
          await tester.pumpWidget(build(true));
          await tester.pump(const Duration(milliseconds: 300));
          expect(tester.takeException(), isNull);
          expect(tester.getSize(find.byType(KPlayButton)), idle);
          // Plain: the 32 ring round the 24 icon; filled: the button's box.
          expect(
            tester.getSize(_overlay),
            filled ? const Size(48, 48) : const Size(32, 32),
          );
        });
      }
    }
  });

  for (final filled in [false, true]) {
    final look = filled ? 'filled' : 'plain';

    testWidgets('$look: reduced motion flip during a load', (tester) async {
      await tester.pumpWidget(host(_button(filled: filled, loading: true)));
      await tester.pump(const Duration(milliseconds: 900));
      await tester.pumpWidget(
        host(_button(filled: filled, loading: true), reduceMotion: true),
      );
      await tester.pump();
      expect(_loadingDrawn(tester), isTrue);
      expect(tester.binding.hasScheduledFrame, isFalse);
      await tester.pumpWidget(host(_button(filled: filled, loading: true)));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.binding.hasScheduledFrame, isTrue);
    });

    testWidgets('$look: stays a focusable, enabled button with its label', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        host(_button(filled: filled, semanticLabel: 'Tạm dừng, đang tải')),
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('Tạm dừng, đang tải')),
        isSemantics(
          label: 'Tạm dừng, đang tải',
          isButton: true,
          isFocusable: true,
          isEnabled: true,
          hasTapAction: true,
          hasFocusAction: true,
          hasEnabledState: true,
        ),
      );
      handle.dispose();
    });
  }

  for (final loading in [false, true]) {
    testWidgets('plain: keyboard focus ring, loading $loading', (tester) async {
      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTraditional;
      addTearDown(
        () => FocusManager.instance.highlightStrategy =
            FocusHighlightStrategy.automatic,
      );
      await tester.pumpWidget(host(_button(loading: loading)));
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final scheme = buildHilodyTheme(brightness: Brightness.light).colorScheme;
      final rings = find
          .descendant(
            of: find.byType(KPlayButton),
            matching: find.byWidgetPredicate(
              (w) =>
                  w is DecoratedBox &&
                  w.decoration is BoxDecoration &&
                  (w.decoration as BoxDecoration).border != null &&
                  (w.decoration as BoxDecoration).border!.top.color.a > 0,
            ),
          )
          .evaluate()
          .map((e) => (e.widget as DecoratedBox).decoration as BoxDecoration)
          .toList();
      expect(rings, hasLength(1));
      if (loading) {
        expect(rings.single.shape, BoxShape.circle);
        expect(rings.single.border!.top.color, scheme.onSurface);
      } else {
        expect(rings.single.shape, BoxShape.rectangle);
        expect(rings.single.border!.top.color, scheme.primary);
      }
    });
  }

  testWidgets('plain: the ring is 32 for a 24 and for a 32 icon', (
    tester,
  ) async {
    for (final icon in [24.0, 32.0]) {
      await tester.pumpWidget(
        host(
          Center(
            child: KPlayButton(
              playing: true,
              loading: true,
              iconSize: icon,
              tooltip: 'Tạm dừng',
              onPressed: () {},
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.getSize(_overlay), const Size(32, 32), reason: '$icon');
    }
  });

  for (final size in [null, 44.0, 72.0]) {
    testWidgets('filled $size: the disc steps back inside its own edge', (
      tester,
    ) async {
      await tester.pumpWidget(host(_button(filled: true, size: size)));
      final edge = tester
          .getSize(
            find.descendant(
              of: find.byType(IconButton),
              matching: find.byType(Material),
            ),
          )
          .width;
      await tester.pumpWidget(
        host(_button(filled: true, size: size, loading: true)),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      final button = tester.widget<IconButton>(find.byType(IconButton));
      expect(
        button.style?.backgroundColor?.resolve({}),
        const Color(0x00000000),
      );
      expect(
        _overlay,
        paints
          ..circle(radius: edge / 2 * 0.79)
          // The ring: its thickness goes with the size, 2 at least.
          ..something((method, arguments) {
            if (method != #drawOval) return false;
            final width = math.max(2.0, edge * 1.8 / 40);
            return ((arguments[0] as Rect).width - (edge - width)).abs() <
                    0.001 &&
                ((arguments[1] as Paint).strokeWidth - width).abs() < 0.001;
          }),
      );
    });
  }

  for (final moving in [true, false]) {
    testWidgets('built during a load it starts in the loading look '
        '(tickers ${moving ? 'on' : 'muted'})', (tester) async {
      await tester.pumpWidget(
        host(
          TickerMode(
            enabled: moving,
            child: _button(filled: true, size: 72, loading: true),
          ),
        ),
      );
      expect(_overlay, paints..circle(radius: 36 * 0.79));
    });
  }

  testWidgets('a load that starts later shrinks the disc from its full size', (
    tester,
  ) async {
    await tester.pumpWidget(host(_button(filled: true, size: 72)));
    await tester.pumpWidget(
      host(_button(filled: true, size: 72, loading: true)),
    );
    expect(_overlay, paints..circle(radius: 36));
  });

  testWidgets('reduced motion: the disc stands at its loading size', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: _button(filled: true, size: 72, loading: true),
          ),
        ),
      ),
    );
    expect(_overlay, paints..circle(radius: 36 * 0.79));
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}
