import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fit.dart';
import 'support/host.dart';

const _segments = [
  KSegment(value: 'min', label: 'Phút'),
  KSegment(value: 'tracks', label: 'Số bài'),
];

Widget _segmented({
  String value = 'min',
  ValueChanged<String>? onChanged,
  double width = 280,
}) => Center(
  child: SizedBox(
    width: width,
    child: KSegmented<String>(
      segments: _segments,
      value: value,
      onChanged: onChanged ?? (_) {},
      semanticLabel: 'Kiểu',
    ),
  ),
);

Finder _seg(String label) => find.ancestor(
  of: find.text(label),
  matching: find.byType(FocusableActionDetector),
);

Color? _fill(WidgetTester tester, String label) {
  final box = tester.widget<AnimatedContainer>(
    find.ancestor(
      of: find.text(label),
      matching: find.byType(AnimatedContainer),
    ),
  );
  return (box.decoration! as ShapeDecoration).color;
}

void main() {
  _iconSegmentTests();
  for (final (name, brightness, scale) in hostVariants) {
    testWidgets('chosen segment reports selected, one exclusive group '
        '($name)', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        host(_segmented(), brightness: brightness, textScale: scale),
      );
      expect(
        tester.getSemantics(find.text('Phút')),
        isSemantics(
          label: 'Phút',
          isButton: true,
          isSelected: true,
          isInMutuallyExclusiveGroup: true,
          hasTapAction: true,
          hasEnabledState: true,
          isEnabled: true,
          isFocusable: true,
        ),
      );
      expect(
        tester.getSemantics(find.text('Số bài')),
        isSemantics(
          label: 'Số bài',
          isButton: true,
          isSelected: false,
          isInMutuallyExclusiveGroup: true,
          hasTapAction: true,
          hasEnabledState: true,
          isEnabled: true,
          isFocusable: true,
        ),
      );
      expect(tester.takeException(), isNull);
      semantics.dispose();
    });
  }

  testWidgets('only the chosen segment is tinted, no check mark', (
    tester,
  ) async {
    await tester.pumpWidget(host(_segmented()));
    final scheme = Theme.of(tester.element(find.text('Phút'))).colorScheme;
    expect(_fill(tester, 'Phút'), scheme.secondaryContainer);
    expect(_fill(tester, 'Số bài')!.a, 0);
    expect(find.byType(KCheckMark), findsNothing);
    expect(find.byIcon(KIcons.check), findsNothing);
  });

  testWidgets('tap chooses; the tint follows the new value', (tester) async {
    String? chosen;
    await tester.pumpWidget(host(_segmented(onChanged: (v) => chosen = v)));
    await tester.tap(find.text('Số bài'));
    expect(chosen, 'tracks');
    await tester.pumpWidget(host(_segmented(value: 'tracks')));
    await tester.pumpAndSettle();
    final scheme = Theme.of(tester.element(find.text('Phút'))).colorScheme;
    expect(_fill(tester, 'Số bài'), scheme.secondaryContainer);
  });

  testWidgets('height is 48 on touch shells and 36 on desktop', (tester) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(host(_segmented()));
    expect(tester.getSize(find.byType(KSegmented<String>)).height, 48);
    useWindow(tester, const Size(1300, 800));
    await tester.pumpWidget(host(_segmented()));
    await tester.pump();
    expect(tester.getSize(find.byType(KSegmented<String>)).height, 36);
  });

  testWidgets('hover 8 % and press 10 % layers', (tester) async {
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
    addTearDown(
      () => FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.automatic,
    );
    await tester.pumpWidget(host(_segmented(value: 'min')));
    final scheme = Theme.of(tester.element(find.text('Phút'))).colorScheme;
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(find.text('Số bài')));
    await tester.pumpAndSettle();
    expect(_fill(tester, 'Số bài'), scheme.onSurface.withValues(alpha: 0.08));
    await mouse.down(tester.getCenter(find.text('Số bài')));
    await tester.pump(kPressTimeout);
    await tester.pumpAndSettle();
    expect(_fill(tester, 'Số bài'), scheme.onSurface.withValues(alpha: 0.10));
    await mouse.up();
    await tester.pumpAndSettle();
  });

  testWidgets('keyboard: Tab focuses, arrows move focus, Enter and Space '
      'choose', (tester) async {
    final chosen = <String>[];
    await tester.pumpWidget(host(_segmented(onChanged: chosen.add)));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    FocusNode node(String l) =>
        tester.widget<FocusableActionDetector>(_seg(l)).focusNode!;
    expect(node('Phút').hasFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(node('Số bài').hasFocus, isTrue);
    expect(chosen, isEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(node('Số bài').hasFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(chosen, ['tracks', 'tracks']);
    expect(node('Phút').hasFocus, isTrue);
  });

  testWidgets('keyboard focus draws a 2 dp primary ring', (tester) async {
    await tester.pumpWidget(host(_segmented()));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(
      tester
          .widgetList<KFocusRing>(find.byType(KFocusRing))
          .where((r) => r.visible),
      hasLength(1),
    );
  });

  testWidgets('320 wide with 200 % text: no overflow', (tester) async {
    useWindow(tester, const Size(320, 640));
    await tester.pumpWidget(
      host(
        const Padding(
          padding: EdgeInsets.all(16),
          child: KSegmented<String>(
            segments: _segments,
            value: 'min',
            onChanged: _noop,
          ),
        ),
        textScale: 2,
      ),
    );
    expect(tester.takeException(), isNull);
    // 'Số bài' at 28 dp is wider than the half track in Ahem: ellipsis is
    // allowed here, the painted text must still stay inside the track.
    expectTextsFit(
      tester,
      find.byType(KSegmented<String>),
      allowEllipsis: true,
    );
  });

  {
    testWidgets(
      '200 % text on desktop: the track grows, labels stay inside it',
      (tester) async {
        useWindow(tester, const Size(1300, 800));
        await tester.pumpWidget(host(_segmented(width: 500), textScale: 2));
        await tester.pump();
        expect(tester.takeException(), isNull);
        final track = tester.getRect(find.byType(KSegmented<String>));
        for (final label in ['Phút', 'Số bài']) {
          final text = tester.getRect(find.text(label));
          expect(track.top, lessThanOrEqualTo(text.top), reason: label);
          expect(
            track.bottom,
            greaterThanOrEqualTo(text.bottom),
            reason: label,
          );
        }
        expect(track.height, greaterThan(36.0));
        expectTextsFit(tester, find.byType(KSegmented<String>));
      },
    );
  }

  testWidgets('semantics: focusable, focused only on the focused segment', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(host(_segmented()));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(
      tester.getSemantics(find.text('Phút')),
      isSemantics(isButton: true, isFocusable: true, isFocused: true),
    );
    expect(
      tester.getSemantics(find.text('Số bài')),
      isSemantics(isButton: true, isFocusable: true, isFocused: false),
    );
    semantics.dispose();
  });

  testWidgets('a disabled segment is dimmed, inert and skipped by arrows', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final chosen = <String>[];
    await tester.pumpWidget(
      host(
        Center(
          child: SizedBox(
            width: 360,
            child: KSegmented<String>(
              segments: const [
                KSegment(value: 'a', label: 'Một'),
                KSegment(value: 'b', label: 'Hai', enabled: false),
                KSegment(value: 'c', label: 'Ba'),
              ],
              value: 'a',
              onChanged: chosen.add,
            ),
          ),
        ),
      ),
    );
    expect(
      tester.getSemantics(find.text('Hai')),
      isSemantics(
        label: 'Hai',
        isButton: true,
        hasEnabledState: true,
        isEnabled: false,
        isFocusable: false,
      ),
    );
    expect(
      tester.getSemantics(find.text('Ba')),
      isSemantics(
        label: 'Ba',
        isButton: true,
        hasEnabledState: true,
        isEnabled: true,
        isFocusable: true,
      ),
    );
    final dim = tester.widget<Opacity>(
      find.ancestor(of: find.text('Hai'), matching: find.byType(Opacity)).first,
    );
    expect(dim.opacity, 0.38);

    await tester.tap(find.text('Hai'));
    await tester.pump();
    expect(chosen, isEmpty);

    FocusNode node(String l) =>
        tester.widget<FocusableActionDetector>(_seg(l)).focusNode!;
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(node('Một').hasFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(node('Ba').hasFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(node('Một').hasFocus, isTrue);
    semantics.dispose();
  });

  testWidgets('reduced motion: the tint moves at once', (tester) async {
    await tester.pumpWidget(host(_segmented(), reduceMotion: true));
    await tester.pumpWidget(
      host(_segmented(value: 'tracks'), reduceMotion: true),
    );
    await tester.pump();
    final scheme = Theme.of(tester.element(find.text('Phút'))).colorScheme;
    expect(_fill(tester, 'Số bài'), scheme.secondaryContainer);
  });

  group('stacked layout', () {
    Widget scaled(
      double scale, {
      double width = 360,
      List<KSegment<String>>? segs,
      ValueChanged<String>? onChanged,
      String value = 'min',
    }) => host(
      Center(
        child: SizedBox(
          width: width,
          child: KSegmented<String>(
            segments: segs ?? _segments,
            value: value,
            onChanged: onChanged ?? (_) {},
            semanticLabel: 'Kiểu',
          ),
        ),
      ),
      textScale: scale,
    );

    void expectRow(WidgetTester tester) {
      final a = tester.getRect(find.text('Phút'));
      final b = tester.getRect(find.text('Số bài'));
      expect(a.center.dy, closeTo(b.center.dy, 0.5));
      expect(b.left, greaterThan(a.right));
    }

    void expectStacked(WidgetTester tester) {
      final track = tester.getRect(find.byType(KSegmented<String>));
      final a = tester.getRect(_seg('Phút'));
      final b = tester.getRect(_seg('Số bài'));
      expect(b.top, greaterThanOrEqualTo(a.bottom - 0.5));
      expect(a.height, greaterThanOrEqualTo(48));
      expect(b.height, greaterThanOrEqualTo(48));
      // Full width: both segments span the track inside its padding.
      expect(a.width, closeTo(track.width - 4, 0.5));
      expect(b.width, closeTo(track.width - 4, 0.5));
    }

    testWidgets('mobile 100 %: one row', (tester) async {
      useWindow(tester, const Size(400, 800));
      await tester.pumpWidget(scaled(1));
      expectRow(tester);
    });

    testWidgets('mobile 200 %: stacked, no overflow', (tester) async {
      useWindow(tester, const Size(400, 800));
      await tester.pumpWidget(scaled(2));
      expect(tester.takeException(), isNull);
      expectStacked(tester);
    });

    testWidgets('mobile narrow with long labels at 100 %: stacked', (
      tester,
    ) async {
      useWindow(tester, const Size(400, 800));
      const long = [
        KSegment(value: 'min', label: 'Theo độ cao của sóng'),
        KSegment(value: 'tracks', label: 'Chuyển màu theo bài'),
      ];
      await tester.pumpWidget(scaled(1, width: 200, segs: long));
      final a = tester.getRect(_seg('Theo độ cao của sóng'));
      final b = tester.getRect(_seg('Chuyển màu theo bài'));
      expect(b.top, greaterThanOrEqualTo(a.bottom - 0.5));
    });

    testWidgets('mobile 200 %: a label wider than the track wraps inside it', (
      tester,
    ) async {
      useWindow(tester, const Size(400, 800));
      const long = [
        KSegment(value: 'min', label: 'Sóng cao'),
        KSegment(value: 'tracks', label: 'Màu đổi'),
      ];
      await tester.pumpWidget(scaled(2, width: 160, segs: long));
      expect(tester.takeException(), isNull);
      final track = tester.getRect(find.byType(KSegmented<String>));
      final a = tester.getRect(_seg('Sóng cao'));
      final b = tester.getRect(_seg('Màu đổi'));
      expect(b.top, greaterThanOrEqualTo(a.bottom - 0.5));
      for (final label in ['Sóng cao', 'Màu đổi']) {
        final text = tester.getRect(find.text(label));
        expect(text.left, greaterThanOrEqualTo(track.left), reason: label);
        expect(text.right, lessThanOrEqualTo(track.right), reason: label);
        expect(text.height, greaterThan(28 * 1.2), reason: '$label wraps');
      }
      expectTextsFit(tester, find.byType(KSegmented<String>));
    });

    testWidgets('desktop 200 %: still one row', (tester) async {
      useWindow(tester, const Size(1300, 800));
      await tester.pumpWidget(scaled(2, width: 500));
      expectRow(tester);
    });

    testWidgets('stacked: tap selects, only the chosen one is tinted', (
      tester,
    ) async {
      useWindow(tester, const Size(400, 800));
      String? chosen;
      await tester.pumpWidget(scaled(2, onChanged: (v) => chosen = v));
      await tester.tap(find.text('Số bài'));
      expect(chosen, 'tracks');
      await tester.pumpWidget(scaled(2, value: 'tracks'));
      await tester.pumpAndSettle();
      final scheme = Theme.of(tester.element(find.text('Phút'))).colorScheme;
      expect(_fill(tester, 'Số bài'), scheme.secondaryContainer);
      expect(_fill(tester, 'Phút'), isNot(scheme.secondaryContainer));
    });

    testWidgets('stacked: up / down move focus, left / right do not', (
      tester,
    ) async {
      useWindow(tester, const Size(400, 800));
      await tester.pumpWidget(scaled(2));
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      bool focused(String l) => Focus.of(tester.element(find.text(l))).hasFocus;
      expect(focused('Phút'), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(focused('Phút'), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(focused('Số bài'), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(focused('Phút'), isTrue);
    });

    testWidgets('stacked: semantics flags unchanged', (tester) async {
      useWindow(tester, const Size(400, 800));
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(scaled(2));
      expect(
        tester.getSemantics(find.text('Phút')),
        isSemantics(
          label: 'Phút',
          isButton: true,
          isSelected: true,
          isInMutuallyExclusiveGroup: true,
          hasTapAction: true,
          hasEnabledState: true,
          isEnabled: true,
          isFocusable: true,
        ),
      );
      semantics.dispose();
    });
  });
}

const _iconSegments = [
  KSegment(
    value: 'system',
    label: 'Theo hệ thống',
    icon: Icons.desktop_windows_outlined,
    selectedIcon: Icons.desktop_windows,
  ),
  KSegment(
    value: 'light',
    label: 'Sáng',
    icon: Icons.light_mode_outlined,
    selectedIcon: Icons.light_mode,
  ),
  KSegment(
    value: 'dark',
    label: 'Tối',
    icon: Icons.dark_mode_outlined,
    selectedIcon: Icons.dark_mode,
  ),
];

Widget _icons({
  String value = 'light',
  ValueChanged<String>? onChanged,
  List<KSegment<String>> segments = _iconSegments,
}) => Center(
  child: SizedBox(
    width: 216,
    child: KSegmented<String>(
      segments: segments,
      value: value,
      onChanged: onChanged ?? (_) {},
      semanticLabel: 'Chủ đề',
    ),
  ),
);

void _iconSegmentTests() {
  group('icon-only segments', () {
    for (final scale in [1.0, 2.0]) {
      testWidgets('mobile, text $scale: one row, fixed 48 dp, no overflow', (
        tester,
      ) async {
        useWindow(tester, const Size(400, 800));
        await tester.pumpWidget(host(_icons(), textScale: scale));
        expect(tester.takeException(), isNull);
        expect(tester.getSize(find.byType(KSegmented<String>)).height, 48);
        final ys = [
          for (final i in [
            Icons.desktop_windows_outlined,
            Icons.light_mode,
            Icons.dark_mode_outlined,
          ])
            tester.getCenter(find.byIcon(i)).dy,
        ];
        expect(ys[0], moreOrLessEquals(ys[1]));
        expect(ys[1], moreOrLessEquals(ys[2]));
      });
    }

    testWidgets('the chosen segment shows its selected icon and the tint', (
      tester,
    ) async {
      await tester.pumpWidget(host(_icons()));
      expect(find.byIcon(Icons.light_mode), findsOneWidget);
      expect(find.byIcon(Icons.light_mode_outlined), findsNothing);
      expect(find.byIcon(Icons.dark_mode_outlined), findsOneWidget);
      final scheme = Theme.of(tester.element(find.byType(KSegmented<String>)))
          .colorScheme;
      Color? fill(IconData i) {
        final box = tester.widget<AnimatedContainer>(
          find.ancestor(
            of: find.byIcon(i),
            matching: find.byType(AnimatedContainer),
          ),
        );
        return (box.decoration! as ShapeDecoration).color;
      }

      expect(fill(Icons.light_mode), scheme.secondaryContainer);
      expect(fill(Icons.dark_mode_outlined)!.a, 0);
      expect(find.byIcon(Icons.check), findsNothing);
    });

    testWidgets('semantics: one node per segment named by its label, once', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(host(_icons()));
      expect(
        tester.getSemantics(find.byIcon(Icons.light_mode)),
        isSemantics(
          label: 'Sáng',
          isButton: true,
          isSelected: true,
          isInMutuallyExclusiveGroup: true,
          hasTapAction: true,
          hasEnabledState: true,
          isEnabled: true,
          isFocusable: true,
        ),
      );
      // The tooltip adds no second reading of the same name.
      expect(find.bySemanticsLabel('Sáng'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('label is the tooltip on long press', (tester) async {
      await tester.pumpWidget(host(_icons()));
      await tester.longPress(find.byIcon(Icons.dark_mode_outlined));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Tối'), findsOneWidget);
    });

    testWidgets('the whole segment is the tooltip target: hover, long press '
        'beside the icon; tap there still selects', (tester) async {
      String? chosen;
      await tester.pumpWidget(
        host(_icons(value: 'light', onChanged: (v) => chosen = v)),
      );
      final seg = tester.getRect(
        find.ancestor(
          of: find.byIcon(Icons.dark_mode_outlined),
          matching: find.byType(FocusableActionDetector),
        ),
      );
      final beside = seg.topLeft + const Offset(3, 3);
      expect(
        tester.getRect(find.byIcon(Icons.dark_mode_outlined)).contains(beside),
        isFalse,
      );
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(beside);
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('Tối'), findsOneWidget);
      await mouse.moveTo(const Offset(1, 1));
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('Tối'), findsNothing);

      await tester.longPressAt(beside);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Tối'), findsOneWidget);
      expect(chosen, isNull);
      await tester.pump(const Duration(seconds: 5));

      await tester.tapAt(beside);
      expect(chosen, 'dark');
    });

    testWidgets('tap chooses; arrows and Tab move focus', (tester) async {
      String? chosen;
      await tester.pumpWidget(host(_icons(onChanged: (v) => chosen = v)));
      await tester.tap(find.byIcon(Icons.dark_mode_outlined));
      expect(chosen, 'dark');
      chosen = null;
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      // Tab lands on the first segment ('system'); the arrow moves to the next.
      expect(chosen, 'light');
    });

    testWidgets('reduced motion: the tint moves at once', (tester) async {
      await tester.pumpWidget(host(_icons(), reduceMotion: true));
      await tester.pumpWidget(host(_icons(value: 'dark'), reduceMotion: true));
      final box = tester.widget<AnimatedContainer>(
        find.ancestor(
          of: find.byIcon(Icons.dark_mode),
          matching: find.byType(AnimatedContainer),
        ),
      );
      expect(box.duration, Duration.zero);
    });

    testWidgets('inside scroll > minHeight > spaceBetween Column: no '
        'exception', (tester) async {
      useWindow(tester, const Size(300, 600));
      await tester.pumpWidget(
        host(
          LayoutBuilder(
            builder: (context, c) => SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: c.maxHeight),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [const Text('top'), _icons()],
                ),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.byIcon(Icons.light_mode), findsOneWidget);
    });

    testWidgets('a set of icons is drawn whole, left to right also in RTL', (
      tester,
    ) async {
      const all = [Icons.skip_previous, Icons.pause, Icons.close];
      await tester.pumpWidget(
        host(
          Directionality(
            textDirection: TextDirection.rtl,
            child: _icons(
              segments: const [
                KSegment(value: 'light', label: 'Một', icons: all),
                KSegment(value: 'dark', label: 'Hai', icons: [Icons.add]),
              ],
            ),
          ),
        ),
      );
      final xs = [for (final i in all) tester.getCenter(find.byIcon(i)).dx];
      expect(xs, orderedEquals([...xs]..sort()));
    });

    testWidgets('mixing icon and text segments asserts', (tester) async {
      await tester.pumpWidget(
        host(
          _icons(
            segments: [
              _iconSegments[0],
              const KSegment(value: 'x', label: 'Chữ'),
            ],
          ),
        ),
      );
      expect(tester.takeException(), isAssertionError);
    });

    test('icon without selectedIcon, or with leading, asserts', () {
      expect(
        () => KSegment(value: 1, label: 'a', icon: Icons.add),
        throwsAssertionError,
      );
      expect(
        () => KSegment(
          value: 1,
          label: 'a',
          icon: Icons.add,
          selectedIcon: Icons.add,
          leading: const SizedBox(),
        ),
        throwsAssertionError,
      );
    });
  });
}

void _noop(String _) {}
