import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('the last child scrolls clear of the bottom media padding', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(400, 800),
            padding: EdgeInsets.only(bottom: 120),
          ),
          child: KPage(
            children: [
              for (var i = 0; i < 20; i++)
                SizedBox(height: 100, child: Text('row $i')),
            ],
          ),
        ),
      ),
    );
    await tester.drag(find.byType(ListView), const Offset(0, -5000));
    await tester.pumpAndSettle();
    expect(
      tester.getBottomLeft(find.text('row 19')).dy,
      lessThanOrEqualTo(680 - KSpace.x7),
    );
  });

  for (final (width, tail) in [(400.0, 32.0), (1400.0, 48.0)]) {
    testWidgets('keeps $tail dp under the last child at width $width', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(Size(width, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(size: Size(width, 800)),
            child: KPage(
              children: [
                for (var i = 0; i < 20; i++)
                  SizedBox(height: 100, child: Text('row $i')),
              ],
            ),
          ),
        ),
      );
      await tester.drag(find.byType(ListView), const Offset(0, -5000));
      await tester.pumpAndSettle();
      final list = tester.getRect(find.byType(ListView));
      expect(
        list.bottom - tester.getRect(find.text('row 19')).bottom,
        greaterThanOrEqualTo(tail),
      );
    });
  }

  testWidgets('a covered page keeps its bottom padding, then reads it again', (
    tester,
  ) async {
    final inset = ValueNotifier(120.0);
    final navigator = GlobalKey<NavigatorState>();
    addTearDown(inset.dispose);
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        builder: (context, child) => ValueListenableBuilder(
          valueListenable: inset,
          builder: (context, bottom, _) => MediaQuery(
            data: MediaQueryData(padding: EdgeInsets.only(bottom: bottom)),
            child: child!,
          ),
        ),
        home: const KPage(children: [Text('row')]),
      ),
    );
    double bottomPadding() =>
        (tester
                    .widget<ListView>(
                      find.byType(ListView, skipOffstage: false),
                    )
                    .padding!
                as EdgeInsets)
            .bottom;
    final shown = bottomPadding();

    unawaited(
      navigator.currentState!.push<void>(
        MaterialPageRoute(builder: (_) => const SizedBox()),
      ),
    );
    await tester.pumpAndSettle();
    inset.value = 40;
    await tester.pumpAndSettle();
    expect(bottomPadding(), shown);

    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(bottomPadding(), shown - 80);
  });

  testWidgets('buildAll keeps far children built, default builds lazily', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    Future<void> pump({required bool buildAll}) => tester.pumpWidget(
      MaterialApp(
        home: KPage(
          buildAll: buildAll,
          children: [
            for (var i = 0; i < 30; i++)
              SizedBox(height: 100, child: Text('row $i')),
          ],
        ),
      ),
    );
    await pump(buildAll: false);
    expect(find.text('row 29', skipOffstage: false), findsNothing);
    await pump(buildAll: true);
    expect(find.text('row 29', skipOffstage: false), findsOneWidget);
    expect(find.byType(ListView), findsOneWidget);
  });

  testWidgets('KPage.slivers wraps mobile pull-to-refresh only on mobile', (
    tester,
  ) async {
    Future<void> pump(Size size) async {
      await tester.binding.setSurfaceSize(size);
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(size: size),
            child: KPage.slivers(
              onRefresh: () async {},
              slivers: const [SliverToBoxAdapter(child: Text('Item'))],
            ),
          ),
        ),
      );
    }

    addTearDown(() => tester.binding.setSurfaceSize(null));
    await pump(const Size(400, 800));
    expect(find.byType(RefreshIndicator), findsOneWidget);
    await pump(const Size(1400, 800));
    expect(find.byType(RefreshIndicator), findsNothing);
  });
}
