import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kanaru/kanaru.dart';
import 'package:kanaru/src/online/state/actions/online_favorite_locators_provider.dart';
import 'package:kanaru/src/online/state/online_data_providers.dart';
import 'package:kanaru/src/online/state/search/online_search_controller.dart';
import 'package:kanaru/src/online/state/search/online_search_state.dart';
import 'package:kanaru/src/online/state/search/suggest_controller.dart';
import 'package:kanaru/src/online/ui/search/online_input_page.dart';
import 'package:kanaru/src/online/ui/search/online_locations.dart';
import 'package:kanaru/src/online/ui/search/online_results_page.dart';
import 'package:kanaru/src/online/ui/search/online_search_routes.dart';
import 'package:kanaru/src/plugins/state/plugin_store_providers.dart';
import 'package:kanaru/src/router/state/router_provider.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../online/ui/fake_search.dart';
import '../online/ui/online_ui_support.dart';
import '../support/app_harness.dart';
import '../support/memory_settings_store.dart';
import '../support/window_shot.dart';

const _magenta = Color(0xFFFF00FF);
const _otherId = 'id-other';
const _pad = 59.0;

/// `/online` with a solid strong root, the two real search routes, and a pair
/// of coloured swipe pages with the same geometry (`pair`, then `pair/b`).
class _SearchRoutes implements KanaruExtension {
  const _SearchRoutes();

  @override
  String get id => 'search-routes';

  @override
  void register(ExtensionRegistry r) {
    r
      ..addNavItem(
        NavItem(
          id: 'online',
          path: '/online',
          icon: KIcons.placeholder,
          selectedIcon: KIcons.placeholder,
          label: (_) => 'Online',
          order: 50,
        ),
      )
      ..addRoute(
        GoRoute(
          path: '/online',
          builder: (_, _) => const ColoredBox(
            key: ValueKey('root'),
            color: _magenta,
            child: SizedBox.expand(),
          ),
          routes: [
            ...onlineSearchRoutes(),
            GoRoute(
              path: 'pair',
              pageBuilder: (_, s) => KDetailPage(
                key: s.pageKey,
                child: const ColoredBox(
                  key: ValueKey('pair-a'),
                  color: _magenta,
                  child: SizedBox.expand(),
                ),
              ),
              routes: [
                GoRoute(
                  path: 'b',
                  pageBuilder: (_, s) => KDetailPage(
                    key: s.pageKey,
                    child: const SizedBox.expand(key: ValueKey('pair-b')),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
  }
}

List<Override> _onlineOverrides({required bool sourceLoaded}) => [
  installedPluginsProvider.overrideWith(
    (ref) => Stream.value([audiusInstalled()]),
  ),
  pluginRowsProvider.overrideWithValue(OnlineTestRows()),
  installedPluginProvider(sourceId).overrideWithValue(
    sourceLoaded ? AsyncData(audius()) : const AsyncLoading(),
  ),
  installedPluginProvider(_otherId).overrideWithValue(const AsyncLoading()),
  pluginConfigStatusProvider.overrideWith(
    (ref, id) => ref.watch(testConfigStatus),
  ),
  suggestControllerProvider(sourceId).overrideWith(() => FakeSuggest(const [])),
  onlineCapabilitiesProvider(sourceId)
      .overrideWith((ref) => ref.watch(testCapabilities)),
  onlineSourceSearchProvider.overrideWith2(
    (key) => FakeSearch(const SearchLoading(), key),
  ),
  onlineFavoriteLocatorsProvider.overrideWith(
    (ref, installId) => Stream.value(const <String>{}),
  ),
];

enum _Geometry {
  portrait(400, 800, FakeViewPadding(top: _pad)),
  landscape(852, 393, FakeViewPadding(left: _pad, right: _pad));

  const _Geometry(this.width, this.height, this.pad);
  final double width;
  final double height;
  final FakeViewPadding pad;
}

double _padLeft(_Geometry geo) => geo == _Geometry.landscape ? _pad : 0;

/// Where a sub-page push starts from, and what is checked.
enum _Pair {
  rootToInput,
  inputToResults,
  coloredPair;

  String get below => switch (this) {
    rootToInput => '/online',
    inputToResults => OnlineLocations.input(sourceId),
    coloredPair => '/online/pair',
  };
  String get top => switch (this) {
    rootToInput => OnlineLocations.input(sourceId),
    inputToResults => OnlineLocations.results(_otherId, 'x'),
    coloredPair => '/online/pair/b',
  };
  Finder get page => switch (this) {
    rootToInput => find.byType(OnlineInputPage),
    inputToResults => find.byType(OnlineResultsPage),
    coloredPair => find.byKey(const ValueKey('pair-b')),
  };

  /// The colour the page below shows across its whole box, or null.
  Color? get belowColor => this == inputToResults ? null : _magenta;
}

class _Rig {
  _Rig(
    this.tester,
    this.router,
    this.pair,
    this.geo,
    this.box,
    this.surface, [
    this.band,
  ]);

  final WidgetTester tester;
  final GoRouter router;
  final _Pair pair;
  final _Geometry geo;
  final Rect box;
  final Color surface;

  /// Whole rows of the page below that hold text (y range), or null. Its
  /// pixels are not surface at rest, so a see-through ground shows them.
  final ({int top, int bottom})? band;
  final failures = <String>[];

  /// Checks the window now and returns the entering page's left edge.
  Future<double> frame(String step) async {
    final shot = await captureWindow(tester);
    final edge = pair.page.evaluate().isEmpty
        ? box.right
        : tester.getTopLeft(pair.page).dx;
    void fail(String what) =>
        failures.add('$step (edge ${edge.toStringAsFixed(1)}): $what');
    // a: status bar and side strips stay the opaque surface.
    final strips = geo == _Geometry.portrait
        ? [
            for (final y in [2.0, 30.0, 57.0])
              for (final x in [20.0, 200.0]) Offset(x, y),
          ]
        : [
            for (final y in [120.0, 250.0])
              for (final x in [3.0, 30.0, 57.0, 795.0, 820.0, 849.0])
                Offset(x, y),
          ];
    for (final p in strips) {
      final c = shot.at(p.dx, p.dy);
      if (!sameColor(c, surface)) fail('a: strip at $p shows $c');
    }
    // b: right of the edge, inside the box: only the page itself.
    final b = band;
    final rows = [
      box.top + 140,
      box.center.dy,
      box.bottom - 150,
      if (b != null)
        for (var y = b.top; y <= b.bottom; y += 2) y.toDouble(),
    ];
    for (final y in rows) {
      final from = edge.ceil() + 1;
      var bad = 0;
      int? first;
      for (var x = from; x < box.right.floor(); x++) {
        if (!sameColor(shot.at(x, y), surface)) {
          bad++;
          first ??= x;
        }
      }
      if (bad > 0) fail('b: $bad px not surface in row $y, first at x=$first');
    }
    // c: the covered width is the page's own position.
    if (pair.belowColor != null) {
      for (final y in [box.top + 100, box.bottom - 100]) {
        var x = box.right.floor() - 1;
        while (x >= box.left && sameColor(shot.at(x, y), surface)) {
          x--;
        }
        final boundary = (x + 1).toDouble();
        // The ground reaches into the side strips and moves with the page.
        final want = pair.page.evaluate().isEmpty
            ? box.right
            : (edge - _padLeft(geo)).clamp(box.left, box.right);
        if ((boundary - want).abs() > 3) {
          fail(
            'c: covered from x=$boundary (width ${(box.right - boundary).toStringAsFixed(0)}), '
            'page covers from ${want.toStringAsFixed(1)} '
            '(width ${(box.right - want).toStringAsFixed(0)}), row $y',
          );
        }
      }
    }
    return edge;
  }

  /// The failures, the first and the last of each step kind, with a count.
  String summary() {
    final byKind = <String, List<String>>{};
    for (final f in failures) {
      final kind = f.split(RegExp(r' \d+ \(| \(')).first;
      byKind.putIfAbsent(kind, () => []).add(f);
    }
    return [
      for (final e in byKind.entries)
        '${e.key}: ${e.value.length}x, first: ${e.value.first}'
            '${e.value.length > 1 ? '\n   last: ${e.value.last}' : ''}',
    ].join('\n');
  }

  Future<void> pushTop() async {
    unawaited(router.push(pair.top));
  }

  Future<void> frames(String name, int count, int ms) async {
    for (var i = 0; i < count; i++) {
      await tester.pump(Duration(milliseconds: ms));
      await frame('$name $i');
    }
  }

  Future<void> push() async {
    await pushTop();
    await tester.pump();
    await tester.pump();
    await frame('push first');
    await frames('push', 60, 10);
    await tester.pumpAndSettle();
    await frame('push settled');
  }

  Future<void> back() async {
    router.pop();
    await tester.pump();
    await frame('back first');
    await frames('back', 60, 10);
    await tester.pumpAndSettle();
    await frame('back settled');
  }

  /// Drags from the left edge of the page to [fraction] of its width, checks
  /// the hold points and the release.
  Future<void> drag(
    String name,
    double fraction, {
    required bool completes,
  }) async {
    final g = await tester.startGesture(Offset(box.left + 30, box.center.dy));
    final target = box.width * fraction;
    var moved = 0.0;
    final steps = [0.25, 0.5, 1.0];
    for (final s in steps) {
      final to = target * s;
      await g.moveBy(Offset(to - moved, 0));
      moved = to;
      await tester.pump(const Duration(milliseconds: 60));
      final edge = await frame('$name hold ${(s * 100).round()}%');
      // The page follows from where the drag was accepted (the first move,
      // past the slop): it trails the finger by that much.
      final want = box.left + math.max(0.0, moved - target * steps.first);
      if (edge < want - 3 || edge > want + 3) {
        failures.add('$name hold: edge $edge does not follow finger $moved');
      }
    }
    final before = tester.getTopLeft(pair.page).dx;
    await g.up();
    await tester.pump(const Duration(milliseconds: 16));
    final after = await frame('$name release');
    if ((after - before).abs() > 25) {
      failures.add('$name release: edge jumped $before -> $after');
    }
    await frames('$name settle', 60, 10);
    await tester.pumpAndSettle();
    await frame('$name settled');
    final gone = pair.page.evaluate().isEmpty;
    if (gone != completes) {
      failures.add('$name: page ${gone ? "popped" : "still there"}');
    }
  }
}

Future<_Rig> _open(WidgetTester tester, _Pair pair, _Geometry geo) async {
  tester.view.padding = geo.pad;
  tester.view.viewPadding = geo.pad;
  addTearDown(tester.view.reset);
  final store = MemorySettingsStore();
  await store.write('library.searchHistory', const [
    'Shape of You',
    'Blinding Lights',
  ]);
  final c = await pumpKanaruApp(
    tester,
    extensions: const [_SearchRoutes()],
    overrides: _onlineOverrides(sourceLoaded: pair == _Pair.inputToResults),
    settings: store,
    width: geo.width,
    height: geo.height,
  );
  final router = c.read(routerProvider)..go('/online');
  await tester.pumpAndSettle();
  final box = tester.getRect(find.byKey(const ValueKey('root')));
  final surface = Theme.of(tester.element(find.byKey(const ValueKey('root'))))
      .colorScheme
      .surface;
  if (pair != _Pair.rootToInput) {
    unawaited(router.push(pair.below));
    await tester.pumpAndSettle();
  }
  expect(box.left, geo == _Geometry.landscape ? _pad : 0);
  expect(geo == _Geometry.portrait ? box.top : box.left, _pad);
  ({int top, int bottom})? band;
  if (pair == _Pair.inputToResults) {
    // Rows of the recent searches on the input page, read at rest.
    final texts = [
      for (final t in ['Shape of You', 'Blinding Lights'])
        tester.getRect(find.text(t).first),
    ];
    final top = texts.map((r) => r.top).reduce(math.min).floor();
    final bottom = texts.map((r) => r.bottom).reduce(math.max).ceil();
    expect(bottom, lessThan(geo.height), reason: 'recent rows are visible');
    final shot = await captureWindow(tester);
    var ink = 0;
    for (var y = top; y <= bottom; y++) {
      for (var x = box.left.floor(); x < box.right.floor(); x++) {
        if (!sameColor(shot.at(x, y), surface)) ink++;
      }
    }
    expect(ink, greaterThan(0), reason: 'the band holds the input page text');
    band = (top: top, bottom: bottom);
  }
  return _Rig(tester, router, pair, geo, box, surface, band);
}

void main() {
  final ios = TargetPlatformVariant({
    TargetPlatform.android,
    TargetPlatform.iOS,
  });

  for (final pair in _Pair.values) {
    for (final geo in _Geometry.values) {
      for (final step in [
        'push and back',
        'drag completed',
        'drag cancelled',
      ]) {
        testWidgets('${pair.name} ${geo.name}: $step', (tester) async {
          final rig = await _open(tester, pair, geo);
          // The page really is mid-way when the strips are checked.
          switch (step) {
            case 'push and back':
              await rig.push();
              expect(pair.page, findsOneWidget);
              await rig.back();
            case 'drag completed':
              await rig.push();
              await rig.drag('swipe', 0.9, completes: true);
            default:
              await rig.push();
              await rig.drag('cancel', 0.25, completes: false);
          }
          expect(rig.summary(), isEmpty);
        }, variant: ios);
      }
    }
  }

  testWidgets('landscape: motion switched off while the page is open', (
    tester,
  ) async {
    final rig = await _open(tester, _Pair.coloredPair, _Geometry.landscape);
    await rig.push();
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpAndSettle();
    await rig.frame('instant at rest');
    rig.router.pop();
    await tester.pumpAndSettle();
    await rig.frame('instant after back');
    expect(rig.summary(), isEmpty);
  }, variant: ios);

  testWidgets('landscape: motion switched on while the page is open', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final rig = await _open(tester, _Pair.coloredPair, _Geometry.landscape);
    await rig.push();
    tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
    await tester.pumpAndSettle();
    await rig.frame('motion on at rest');
    await rig.back();
    expect(rig.summary(), isEmpty);
  }, variant: ios);
}
