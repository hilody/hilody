import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/hilody.dart';
import 'package:hilody/src/router/app_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart' show MaterialPage;

/// A page pushed over another one must paint its own opaque ground, or the
/// page below shows through while it moves. Sub-pages get it from
/// `KDetailPage`; only the library list pages, swapped in place by the tab
/// header and swipe, use `NoTransitionPage` (a page that slides in is the one
/// the edge swipe leaves).

/// The library list pages, the only routes allowed a `NoTransitionPage`.
const _libraryLists = {
  '/library/songs',
  '/library/albums',
  '/library/artists',
  '/library/genres',
  '/library/languages',
  '/library/folders',
  '/library/offline',
};

/// A top-level route pushed above the shell that does not produce a
/// `KDetailPage`: path -> why it is safe. The stale check below fails when a
/// route is gone or already follows the rule.
const _topLevelExceptions = <String, String>{
  '/welcome':
      'First-run gate page (plain builder): nothing sits below it, its own '
      'Scaffold paints the theme surface.',
  '/chat': 'Pulled page (KPullPage) with an opaque Scaffold surface.',
};

/// Walks [routes] and returns a line per route that breaks the rule. [tabs]
/// are the shell tab roots (exempt). [pageOf] builds the page of a route.
List<String> groundViolations(
  List<RouteBase> routes, {
  required Set<String> tabs,
  required Page<void>? Function(GoRoute route, String fullPath) pageOf,
  Map<String, String> exceptions = const {},
  Map<String, String> shellExceptions = const {},
  Set<String> noTransition = const {},
  List<String>? seen,
  String prefix = '',
  bool nested = false,
}) {
  final out = <String>[];
  for (final route in routes) {
    if (route is! GoRoute) {
      // A shell route is pushed as a page of its own (transparent Material
      // page): report it unless listed with a reason, then walk its children.
      final name = '$prefix/<${route.runtimeType}>';
      if (!shellExceptions.containsKey(name)) {
        out.add('$name: shell route page is not checked');
      }
      out.addAll(
        groundViolations(
          route.routes,
          tabs: tabs,
          pageOf: pageOf,
          exceptions: exceptions,
          shellExceptions: shellExceptions,
          noTransition: noTransition,
          seen: seen,
          prefix: prefix,
          nested: nested,
        ),
      );
      continue;
    }
    final full = route.path.startsWith('/')
        ? route.path
        : '${prefix.endsWith('/') ? prefix : '$prefix/'}${route.path}';
    seen?.add(full);
    final exempt = !nested && tabs.contains(full);
    final excepted = !nested && exceptions.containsKey(full);
    if (!exempt && !excepted) {
      if (route.builder != null) {
        out.add('$full: builder (use pageBuilder with KDetailPage)');
      } else if (route.pageBuilder != null) {
        final page = pageOf(route, full);
        if (page is NoTransitionPage) {
          if (!noTransition.contains(full)) {
            out.add('$full: NoTransitionPage outside the library lists');
          }
        } else if (page is! KDetailPage) {
          out.add('$full: page is ${page.runtimeType}');
        }
      } else if (route.redirect == null) {
        out.add('$full: no builder, pageBuilder or redirect');
      }
    }
    out.addAll(
      groundViolations(
        route.routes,
        tabs: tabs,
        pageOf: pageOf,
        exceptions: exceptions,
        shellExceptions: shellExceptions,
        noTransition: noTransition,
        seen: seen,
        prefix: full,
        nested: true,
      ),
    );
  }
  return out;
}

void main() {
  late BuildContext context;
  late RouteConfiguration config;
  late ExtensionRegistry registry;

  setUp(() {
    registry = ExtensionRegistry()..install(builtInExtensions);
  });

  Page<void>? pageOf(GoRoute route, String full) {
    // A cloud page is only built for a registered kind, others are redirected.
    final params = {
      for (final m in RegExp(r':(\w+)').allMatches(full))
        m[1]!: m[1] == 'kind' ? 'webdav' : 'x',
    };
    final state = GoRouterState(
      config,
      uri: Uri.parse(full),
      matchedLocation: full,
      fullPath: full,
      pathParameters: params,
      pageKey: ValueKey(full),
    );
    return route.pageBuilder!(context, state);
  }

  Future<void> pumpContext(WidgetTester tester) async {
    final router = buildRouter(registry);
    addTearDown(router.dispose);
    config = router.configuration;
    await tester.pumpWidget(
      ProviderScope(
        child: Builder(
          builder: (c) {
            context = c;
            return const SizedBox();
          },
        ),
      ),
    );
  }

  testWidgets('every sub-page of the real route tree has an opaque ground', (
    tester,
  ) async {
    await pumpContext(tester);
    final tabs = registry.branchNavItems.map((n) => n.path).toSet();
    final seen = <String>[];
    final violations = groundViolations(
      registry.routes,
      tabs: tabs,
      pageOf: pageOf,
      exceptions: _topLevelExceptions,
      noTransition: _libraryLists,
      seen: seen,
    );
    expect(violations, isEmpty);
    // The allowance is not stale: every named list is a route.
    expect(seen, containsAll(_libraryLists));
    // The walk saw the tree, both search routes included.
    expect(seen.length, greaterThan(40));
    expect(seen, contains('/online/search/:installId'));
    expect(seen, contains('/online/search/:installId/results'));
    expect(seen, contains('/settings/plugins/p/:installId/logs'));
    expect(seen, contains('/library/albums/:album'));
  });

  testWidgets(
    'the exceptions are not stale: top level, not following the rule',
    (tester) async {
      await pumpContext(tester);
      final top = registry.routes.whereType<GoRoute>();
      for (final e in _topLevelExceptions.entries) {
        final route = top.where((r) => r.path == e.key).firstOrNull;
        expect(route, isNotNull, reason: '${e.key} is no longer a route');
        final page = route!.pageBuilder == null ? null : pageOf(route, e.key);
        expect(
          page is KDetailPage || page is NoTransitionPage,
          isFalse,
          reason: '${e.key} now follows the rule: drop its exception',
        );
      }
      // Every other top-level route outside the tabs is covered by the rule or
      // an exception (the walk above fails for one that is neither).
    },
  );

  group('the rule itself', () {
    testWidgets('a shell route is reported, unless listed, children walked', (
      tester,
    ) async {
      final tree = [
        ShellRoute(
          builder: (_, _, child) => child,
          routes: [GoRoute(path: '/a', builder: (_, _) => const SizedBox())],
        ),
      ];
      List<String> run(Map<String, String> allowed) => groundViolations(
        tree,
        tabs: {},
        pageOf: (r, full) => null,
        shellExceptions: allowed,
      );
      expect(run({}), [
        '/<ShellRoute>: shell route page is not checked',
        '/a: builder (use pageBuilder with KDetailPage)',
      ]);
      expect(run({'/<ShellRoute>': 'paints its own ground'}), [
        '/a: builder (use pageBuilder with KDetailPage)',
      ]);
    });

    final route = GoRoute(path: '/tab', builder: (_, _) => const SizedBox());
    GoRoute detail(String path) => GoRoute(
      path: path,
      pageBuilder: (_, s) =>
          KDetailPage(key: s.pageKey, child: const SizedBox()),
    );

    List<String> check(List<RouteBase> tree) => groundViolations(
      tree,
      tabs: {'/tab'},
      pageOf: (r, full) => const MaterialPage<void>(child: SizedBox()),
    );

    testWidgets('a nested builder is reported', (tester) async {
      final tree = [
        GoRoute(
          path: '/tab',
          builder: (_, _) => const SizedBox(),
          routes: [GoRoute(path: 'sub', builder: (_, _) => const SizedBox())],
        ),
      ];
      expect(check(tree), [
        '/tab/sub: builder (use pageBuilder with KDetailPage)',
      ]);
    });

    testWidgets('a nested page that is not a KDetailPage is reported', (
      tester,
    ) async {
      final tree = [
        GoRoute(
          path: '/tab',
          builder: (_, _) => const SizedBox(),
          routes: [
            GoRoute(
              path: 'sub',
              pageBuilder: (_, s) =>
                  MaterialPage<void>(child: const SizedBox()),
            ),
          ],
        ),
      ];
      expect(check(tree), ['/tab/sub: page is MaterialPage<void>']);
    });

    testWidgets('NoTransitionPage passes only for the named routes', (
      tester,
    ) async {
      final tree = [
        GoRoute(path: '/list', builder: (_, _) => const SizedBox()),
        GoRoute(
          path: '/tab',
          builder: (_, _) => const SizedBox(),
          routes: [
            GoRoute(
              path: 'a',
              pageBuilder: (_, s) =>
                  const NoTransitionPage<void>(child: SizedBox()),
            ),
            GoRoute(
              path: 'b',
              pageBuilder: (_, s) =>
                  const NoTransitionPage<void>(child: SizedBox()),
            ),
          ],
        ),
      ];
      List<String> run(Set<String> allowed) => groundViolations(
        tree,
        tabs: {'/tab', '/list'},
        pageOf: (r, full) => const NoTransitionPage<void>(child: SizedBox()),
        noTransition: allowed,
      );
      expect(run({'/tab/a'}), [
        '/tab/b: NoTransitionPage outside the library lists',
      ]);
      expect(run({'/tab/a', '/tab/b'}), isEmpty);
    });

    testWidgets('a top-level route outside the tabs is held to the rule', (
      tester,
    ) async {
      final tree = [
        route,
        GoRoute(path: '/other', builder: (_, _) => const SizedBox()),
      ];
      expect(check(tree), hasLength(1));
    });

    testWidgets('detail pages, redirect-only routes and tab roots pass', (
      tester,
    ) async {
      final tree = [
        GoRoute(
          path: '/tab',
          builder: (_, _) => const SizedBox(),
          routes: [
            GoRoute(path: 'dir', redirect: (_, _) => '/tab'),
            detail('sub'),
          ],
        ),
      ];
      final out = groundViolations(
        tree,
        tabs: {'/tab'},
        pageOf: (r, full) =>
            const KDetailPage(key: ValueKey('k'), child: SizedBox()),
      );
      expect(out, isEmpty);
    });
  });
}
