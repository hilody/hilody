import 'package:flutter/rendering.dart' show RenderAnimatedOpacity;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:kanaru_ui/src/widgets/media/k_play_button.dart'
    show playLoadingOutline;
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

double _iconOpacity(WidgetTester tester) => tester
    .widget<AnimatedOpacity>(
      find.descendant(
        of: find.byType(KPlayButton),
        matching: find.byType(AnimatedOpacity),
      ),
    )
    .opacity;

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

    testWidgets('$look: icon fades out while loading, back at once', (
      tester,
    ) async {
      await tester.pumpWidget(host(_button(filled: filled)));
      expect(_iconOpacity(tester), 1);
      await tester.pumpWidget(host(_button(filled: filled, loading: true)));
      await tester.pump(KMotion.normal);
      expect(_iconOpacity(tester), 0);
      await tester.pumpWidget(host(_button(filled: filled)));
      expect(_iconOpacity(tester), 1);
      // No fade: the icon is whole in the very frame loading ended.
      await tester.pump();
      expect(_iconOpacity(tester), 1);
    });

    testWidgets('$look: loading to loading does not restart', (tester) async {
      await tester.pumpWidget(host(_button(filled: filled, loading: true)));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(_iconOpacity(tester), 0);
      // A new tooltip and play state while loading: the icon stays hidden
      // (no fade in again) and the shape keeps running.
      await tester.pumpWidget(
        host(_button(filled: filled, loading: true, playing: false)),
      );
      expect(_iconOpacity(tester), 0);
      expect(tester.binding.hasScheduledFrame, isTrue);
      await tester.pump(const Duration(milliseconds: 100));
      expect(_iconOpacity(tester), 0);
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
      expect(_iconOpacity(tester), 1);
      expect(tester.binding.hasScheduledFrame, isFalse);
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
          final shape = tester.getSize(
            find
                .descendant(
                  of: find.byType(KPlayButton),
                  matching: find.byType(CustomPaint),
                )
                .first,
          );
          // Plain: 4/3 of the 24 icon; filled: the disc.
          expect(shape, filled ? const Size(48, 48) : const Size(32, 32));
        });
      }
    }
  });

  for (final filled in [false, true]) {
    final look = filled ? 'filled' : 'plain';
    bool shapeUnderIcon(WidgetTester tester) {
      final all = tester.allWidgets.toList();
      final paint = all.indexWhere(
        (w) => w is CustomPaint && w.painter != null,
      );
      final icon = all.lastIndexWhere((w) => w is Icon);
      return paint >= 0 && paint < icon;
    }

    double rendered(WidgetTester tester) => tester
        .renderObject<RenderAnimatedOpacity>(
          find.descendant(
            of: find.byType(KPlayButton),
            matching: find.byType(AnimatedOpacity),
          ),
        )
        .opacity
        .value;

    testWidgets('$look: reduced motion, the icon shows over the shape', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(_button(filled: filled, loading: true), reduceMotion: true),
      );
      await tester.pump();
      expect(shapeUnderIcon(tester), isTrue);
      expect(rendered(tester), 1);
    });

    testWidgets('$look: icon whole in the frame loading ends', (tester) async {
      await tester.pumpWidget(host(_button(filled: filled, loading: true)));
      await tester.pump(const Duration(seconds: 1));
      expect(rendered(tester), 0);
      await tester.pumpWidget(host(_button(filled: filled)));
      expect(rendered(tester), 1);
      // The filled disc settles under the whole icon; the plain look has no
      // disc and drops the shape.
      if (filled) expect(shapeUnderIcon(tester), isTrue);
    });

    testWidgets('$look: reduced motion flip during a load', (tester) async {
      await tester.pumpWidget(host(_button(filled: filled, loading: true)));
      await tester.pump(const Duration(milliseconds: 900));
      expect(rendered(tester), 0);
      await tester.pumpWidget(
        host(_button(filled: filled, loading: true), reduceMotion: true),
      );
      await tester.pump();
      expect(rendered(tester), 1, reason: 'no fade under reduced motion');
      await tester.pump();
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
      final scheme = buildKanaruTheme(brightness: Brightness.light).colorScheme;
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

  testWidgets('plain: the icon still fades when the ring layout swaps', (
    tester,
  ) async {
    await tester.pumpWidget(host(_button()));
    await tester.pumpWidget(host(_button(loading: true)));
    await tester.pump(const Duration(milliseconds: 100));
    double rendered() => tester
        .renderObject<RenderAnimatedOpacity>(
          find.descendant(
            of: find.byType(KPlayButton),
            matching: find.byType(AnimatedOpacity),
          ),
        )
        .opacity
        .value;
    expect(rendered(), allOf(greaterThan(0), lessThan(1)));
    await tester.pump(KMotion.normal);
    expect(rendered(), 0);
  });

  testWidgets('plain: the shape is 32 for a 24 and for a 32 icon', (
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
      final shape = tester.getSize(
        find
            .descendant(
              of: find.byType(KPlayButton),
              matching: find.byType(CustomPaint),
            )
            .first,
      );
      expect(shape, const Size(32, 32), reason: 'icon $icon');
    }
  });

  testWidgets('loading runs frames, and stops after the settle', (
    tester,
  ) async {
    await tester.pumpWidget(host(_button(filled: true, loading: true)));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.binding.hasScheduledFrame, isTrue);
    // Past the first shape step: the settle is a real morph.
    await tester.pump(const Duration(milliseconds: 900));
    await tester.pumpWidget(host(_button(filled: true)));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(KMotion.loadingSettle);
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('the filled disc is transparent while the shape shows', (
    tester,
  ) async {
    Color? background() {
      final button = tester.widget<IconButton>(find.byType(IconButton));
      return button.style?.backgroundColor?.resolve({});
    }

    await tester.pumpWidget(host(_button(filled: true)));
    expect(background(), isNull);
    await tester.pumpWidget(host(_button(filled: true, loading: true)));
    expect(background(), const Color(0x00000000));
  });

  test('the shape never leaves the disc, at any turn of any step', () {
    const centre = Offset(0.5, 0.5);
    for (var ms = 0; ms <= 4800; ms += 37) {
      final path = playLoadingOutline(Duration(milliseconds: ms));
      for (final metric in path.computeMetrics()) {
        for (var d = 0.0; d <= metric.length; d += metric.length / 200) {
          final p = metric.getTangentForOffset(d)!.position;
          expect(
            (p - centre).distance,
            lessThanOrEqualTo(0.5 + 0.01),
            reason: 'at $ms ms',
          );
        }
      }
    }
    final still = playLoadingOutline(Duration.zero, still: true).getBounds();
    expect(still.width, lessThanOrEqualTo(1.0));
    expect(still.height, lessThanOrEqualTo(1.0));
  });
}
