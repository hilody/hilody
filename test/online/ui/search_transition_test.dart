import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/ui/search/online_input_page.dart';
import 'package:kanaru/src/online/ui/search/online_locations.dart';
import 'package:kanaru/src/online/ui/search/online_results_page.dart';
import 'package:kanaru/src/plugins/state/plugin_store_providers.dart';
import 'package:material_ui/material_ui.dart';

import 'online_ui_support.dart';

const _magenta = Color(0xFFFF00FF);
const _otherId = 'id-other';

/// Pixels of the whole window right now (device pixel ratio 1).
Future<(ByteData, int, int)> _capture(WidgetTester tester) async {
  final view = tester.binding.renderViews.first;
  final layer = view.debugLayer! as OffsetLayer;
  final size = view.size;
  return (await tester.runAsync(() async {
    final image = await layer.toImage(Offset.zero & size);
    final data = (await image.toByteData())!;
    final out = (data, image.width, image.height);
    image.dispose();
    return out;
  }))!;
}

/// Pixels right of [edge] (the entering page's left edge) that are not the
/// ground colour [expected]. The edge shadow of the Cupertino transition is
/// drawn to the left of the edge, so it is not counted.
Future<int> _strayPixels(
  WidgetTester tester, {
  required double edge,
  required Color expected,
}) async {
  final (data, w, h) = await _capture(tester);
  final from = edge.ceil() + 1;
  var stray = 0;
  // The debug banner sits in the top-right corner of the window.
  for (var y = 80; y < h; y++) {
    for (var x = from; x < w; x++) {
      final i = (y * w + x) * 4;
      final dr = (data.getUint8(i) - (expected.r * 255).round()).abs();
      final dg = (data.getUint8(i + 1) - (expected.g * 255).round()).abs();
      final db = (data.getUint8(i + 2) - (expected.b * 255).round()).abs();
      if (dr > 3 || dg > 3 || db > 3) stray++;
    }
  }
  return stray;
}

Color _surface(WidgetTester tester) =>
    Theme.of(tester.element(find.byType(Scaffold).first)).colorScheme.surface;

/// Entering (or leaving) page [page] is mid-way: its left edge is strictly
/// inside the window, so the check cannot pass with the page at rest.
double _midEdge(WidgetTester tester, Finder page) {
  final edge = tester.getTopLeft(page).dx;
  expect(edge, greaterThan(20), reason: 'transition not mid-way');
  expect(edge, lessThan(tester.view.physicalSize.width - 20));
  return edge;
}

void main() {
  final ios = TargetPlatformVariant.only(TargetPlatform.iOS);

  testWidgets(
    'root to input: nothing of the root shows right of the entering page',
    (tester) async {
      final h = await pumpOnline(
        tester,
        location: '/online',
        plugin: const AsyncLoading(),
        rootBody: (_) =>
            const ColoredBox(color: _magenta, child: SizedBox.expand()),
      );
      unawaited(h.router.push(OnlineLocations.input(sourceId)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      final edge = _midEdge(tester, find.byType(OnlineInputPage));
      expect(
        await _strayPixels(tester, edge: edge, expected: _surface(tester)),
        0,
      );
      // Back.
      await tester.pumpAndSettle();
      h.router.pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final back = _midEdge(tester, find.byType(OnlineInputPage));
      expect(
        await _strayPixels(tester, edge: back, expected: _surface(tester)),
        0,
      );
      await tester.pumpAndSettle();
    },
    variant: ios,
  );

  testWidgets(
    'input to results: nothing of the input shows right of the results',
    (tester) async {
      final h = await pumpOnline(
        tester,
        history: const ['Shape of You', 'Blinding Lights'],
        overrides: [
          installedPluginProvider(_otherId)
              .overrideWithValue(const AsyncLoading()),
        ],
      );
      expect(find.text('Shape of You'), findsWidgets);
      unawaited(h.router.push(OnlineLocations.results(_otherId, 'x')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      final edge = _midEdge(tester, find.byType(OnlineResultsPage));
      expect(
        await _strayPixels(tester, edge: edge, expected: _surface(tester)),
        0,
      );
      await tester.pumpAndSettle();
      h.router.pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final back = _midEdge(tester, find.byType(OnlineResultsPage));
      expect(
        await _strayPixels(tester, edge: back, expected: _surface(tester)),
        0,
      );
      await tester.pumpAndSettle();
    },
    variant: ios,
  );

  group('swipe back (iOS)', () {
    testWidgets('results to input keeps the typed text, input to root', (
      tester,
    ) async {
      final h = await pumpOnline(tester);
      await tester.enterText(find.byType(EditableText), 'Levitating');
      await tester.pump();
      unawaited(h.router.push(OnlineLocations.results(sourceId, 'Levitating')));
      await tester.pumpAndSettle();
      expect(find.byType(OnlineResultsPage), findsOneWidget);

      await tester.dragFrom(const Offset(2, 400), const Offset(300, 0));
      await tester.pumpAndSettle();
      expect(h.location, '/online/search/$sourceId');
      expect(find.byType(OnlineResultsPage), findsNothing);
      expect(
        tester.widget<EditableText>(find.byType(EditableText)).controller.text,
        'Levitating',
      );

      await tester.dragFrom(const Offset(2, 400), const Offset(300, 0));
      await tester.pumpAndSettle();
      expect(h.location, '/online');
      expect(find.text(stubText), findsOneWidget);
      expect(find.byType(OnlineInputPage), findsNothing);
    }, variant: ios);
    testWidgets('input to root: the root follows the finger mid-drag', (
      tester,
    ) async {
      const rootKey = ValueKey('root');
      final h = await pumpOnline(
        tester,
        location: '/online',
        plugin: const AsyncLoading(),
        rootBody: (_) => const SizedBox.expand(
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(key: rootKey, width: 10, height: 10),
          ),
        ),
      );
      // Read before the root goes offstage under the settled input page.
      final rest = tester.getTopLeft(find.byKey(rootKey)).dx;
      unawaited(h.router.push(OnlineLocations.input(sourceId)));
      await tester.pumpAndSettle();
      final g = await tester.startGesture(const Offset(2, 400));
      var last = 0.0;
      for (var i = 0; i < 6; i++) {
        await g.moveBy(const Offset(40, 0));
        await tester.pump(const Duration(milliseconds: 16));
        final topX = tester.getTopLeft(find.byType(OnlineInputPage)).dx;
        final rootX = tester.getTopLeft(find.byKey(rootKey)).dx - rest;
        final width = tester.view.physicalSize.width;
        expect(rootX, closeTo(-(1 - topX / width) * width / 3, 1.0));
        last = rootX;
      }
      await g.up();
      await tester.pump();
      final after = tester.getTopLeft(find.byKey(rootKey)).dx - rest;
      expect((after - last).abs(), lessThan(24), reason: 'jump on release');
      await tester.pumpAndSettle();
    }, variant: ios);
  });

  group('other platforms use the sub-page transition', () {
    Future<OnlineHarness> openInput(WidgetTester tester, double width) async {
      final h = await pumpOnline(tester, location: '/online', width: width);
      unawaited(h.router.push(OnlineLocations.input(sourceId)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      return h;
    }

    testWidgets('Android slides in', (tester) async {
      await openInput(tester, 412);
      final slide = tester.widget<SlideTransition>(
        find
            .ancestor(
              of: find.byType(OnlineInputPage),
              matching: find.byType(SlideTransition),
            )
            .first,
      );
      expect(slide.position.value.dx, greaterThan(0));
      await tester.pumpAndSettle();
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('Linux desktop width fades in', (tester) async {
      await openInput(tester, 1300);
      final fades = tester.widgetList<FadeTransition>(
        find.ancestor(
          of: find.byType(OnlineInputPage),
          matching: find.byType(FadeTransition),
        ),
      );
      expect(fades.any((f) => f.opacity.value < 1), isTrue);
      expect(
        find.ancestor(
          of: find.byType(OnlineInputPage),
          matching: find.byType(SlideTransition),
        ),
        findsNothing,
      );
      await tester.pumpAndSettle();
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
  });
}
