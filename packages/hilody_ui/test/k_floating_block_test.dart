import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

const _palette = [Color(0xFFFF0000), Color(0xFF0000FF)];
const _thumb = ValueKey('thumb');

Future<ColorScheme> _pump(WidgetTester tester, KFloatingTint tint) async {
  final theme = ThemeData();
  await tester.pumpWidget(
    MaterialApp(
      theme: theme,
      home: Center(
        child: KFloatingBlock(
          borderRadius: KRadius.floating,
          tint: tint,
          child: const SizedBox(
            width: 200,
            height: 72,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  key: _thumb,
                  bottom: -5,
                  width: 12,
                  height: 12,
                  child: ColoredBox(color: Color(0xFF00FF00)),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  return theme.colorScheme;
}

List<Color> _stops(WidgetTester tester) {
  final box = tester.widget<DecoratedBox>(
    find.descendant(
      of: find.byType(CoverTintBackground),
      matching: find.byType(DecoratedBox),
    ),
  );
  return ((box.decoration as BoxDecoration).gradient! as LinearGradient).colors;
}

void main() {
  testWidgets('a tint paints a light cover gradient over the block colour '
      'and leaves the child uncut', (tester) async {
    final scheme = await _pump(tester, (palette: _palette, loading: false));
    final expected = readableGradientStops(
      _palette,
      base: scheme.surfaceContainerHigh,
      onSurface: scheme.onSurface,
      onSurfaceVariant: scheme.onSurfaceVariant,
      brightness: scheme.brightness,
    );
    expect(_stops(tester).take(2), [
      for (final c in expected) c.withValues(alpha: c.a * 0.35),
    ]);
    final ground = tester.widget<CoverTintBackground>(
      find.byType(CoverTintBackground),
    );
    expect(ground.base, scheme.surfaceContainerHigh);
    expect(
      find.ancestor(of: find.byKey(_thumb), matching: find.byType(ClipRRect)),
      findsNothing,
    );
    // The ground is as large as the block, under it.
    expect(
      tester.getRect(find.byType(CoverTintBackground)),
      tester.getRect(find.byType(KFloatingBlock)),
    );
  });

  testWidgets('a touch in a cut corner goes below a tinted block', (
    tester,
  ) async {
    await _pump(tester, (palette: _palette, loading: false));
    final block = tester.renderObject(find.byType(KFloatingBlock));
    bool hit(Offset at) =>
        tester.hitTestOnBinding(at).path.any((e) => e.target == block);
    final box = tester.getRect(find.byType(KFloatingBlock));
    expect(hit(box.topLeft + const Offset(1, 1)), isFalse);
    expect(hit(box.topCenter + const Offset(0, 2)), isTrue);
  });

  testWidgets('no colours leave the block flat', (tester) async {
    await _pump(tester, (palette: null, loading: false));
    expect(_stops(tester).map((c) => c.a), everyElement(0));
  });
}
