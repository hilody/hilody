import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/src/shell/state/nav_history.dart';
import 'package:material_ui/material_ui.dart';

/// A page that closes by itself leaves an entry that is not a new visit, also
/// when the entry before it is some other place than the page below.
late GoRouter _router;
late NavHistory _history;

String _place() {
  final cfg = _router.routerDelegate.currentConfiguration;
  var pushed = 0;
  void walk(List<RouteMatchBase> ms) {
    for (final m in ms) {
      if (m is ImperativeRouteMatch) pushed++;
      if (m is ShellRouteMatch) walk(m.matches);
    }
  }

  walk(cfg.matches);
  return '${cfg.uri.path}${pushed == 0 ? '' : '+$pushed'}';
}

Future<void> _pump(WidgetTester tester) async {
  Widget page(String t) => Scaffold(body: Text(t));
  _router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (_, _) => page('root')),
      GoRoute(
        path: '/a',
        builder: (_, _) => page('a'),
        routes: [GoRoute(path: 'p', builder: (_, _) => page('p'))],
      ),
      GoRoute(path: '/b', builder: (_, _) => page('b')),
      GoRoute(path: '/c', builder: (_, _) => page('c')),
    ],
  );
  addTearDown(() {
    _history.dispose();
    _router.dispose();
  });
  await tester.pumpWidget(MaterialApp.router(routerConfig: _router));
  await tester.pumpAndSettle();
  // After the first page is parsed, as in the app (the shell builds it late).
  _history = NavHistory(_router);
}

Future<void> _go(WidgetTester tester, String l) async {
  _router.go(l);
  await tester.pumpAndSettle();
}

Future<void> _push(WidgetTester tester, String l) async {
  _router.push<void>(l);
  await tester.pumpAndSettle();
}

Future<void> _pop(WidgetTester tester) async {
  _router.pop();
  await tester.pumpAndSettle();
}

Future<void> _back(WidgetTester tester) async {
  _history.back();
  await tester.pumpAndSettle();
}

Future<void> _forward(WidgetTester tester) async {
  _history.forward();
  await tester.pumpAndSettle();
}

/// History `/ , /a, /a+1, /b, /a+1 (restored)`, standing on the last one.
/// The place before it is `/b`, not the page below.
Future<void> _restoredPageOverOtherPlace(WidgetTester tester) async {
  await _pump(tester);
  await _go(tester, '/a');
  await _push(tester, '/a/p');
  final snapshot = _router.routerDelegate.currentConfiguration;
  await _go(tester, '/b');
  _router.restore(snapshot);
  await tester.pumpAndSettle();
  expect(_place(), '/a+1');
}

void main() {
  testWidgets('a page that closes replaces its entry', (tester) async {
    await _restoredPageOverOtherPlace(tester);
    await _pop(tester);
    expect(_place(), '/a');
    expect(_history.canGoBack, isTrue);

    await _back(tester);
    expect(_place(), '/b');
    await _back(tester);
    expect(_place(), '/a+1');
    await _back(tester);
    expect(_place(), '/a');
    await _back(tester);
    expect(_place(), '/');
    expect(_history.canGoBack, isFalse);
  });

  testWidgets('forward entries stay after the replace', (tester) async {
    await _restoredPageOverOtherPlace(tester);
    await _go(tester, '/c');
    await _back(tester);
    expect(_place(), '/a+1');
    await _pop(tester);
    expect(_place(), '/a');
    expect(_history.canGoForward, isTrue);
    await _forward(tester);
    expect(_place(), '/c');
    expect(_history.canGoForward, isFalse);
  });

  testWidgets('an equal entry after is merged, Forward never repeats', (
    tester,
  ) async {
    await _restoredPageOverOtherPlace(tester);
    await _go(tester, '/a');
    expect(_place(), '/a');
    await _back(tester);
    expect(_place(), '/a+1');
    await _pop(tester);
    expect(_place(), '/a');
    expect(_history.canGoForward, isFalse);
    await _back(tester);
    expect(_place(), '/b');
    await _forward(tester);
    expect(_place(), '/a');
    expect(_history.canGoForward, isFalse);
  });

  testWidgets('two stacked pages that close one after the other', (
    tester,
  ) async {
    await _pump(tester);
    await _go(tester, '/a');
    await _push(tester, '/a/p');
    await _push(tester, '/a/p');
    final snapshot = _router.routerDelegate.currentConfiguration;
    await _go(tester, '/b');
    _router.restore(snapshot);
    await tester.pumpAndSettle();
    expect(_place(), '/a+2');

    await _pop(tester);
    expect(_place(), '/a+1');
    await _pop(tester);
    expect(_place(), '/a');
    final seen = <String>[_place()];
    while (_history.canGoBack) {
      await _back(tester);
      seen.add(_place());
    }
    for (var i = 1; i < seen.length; i++) {
      expect(seen[i], isNot(seen[i - 1]));
    }
    expect(seen.last, '/');
  });

  testWidgets('a first entry that closes has nothing to replace before it', (
    tester,
  ) async {
    await _pump(tester);
    await _push(tester, '/a/p');
    await _pop(tester);
    expect(_history.canGoBack, isFalse);
    expect(_place(), '/');
  });

  testWidgets('pushReplacement takes the entry of the page it replaces', (
    tester,
  ) async {
    await _pump(tester);
    await _go(tester, '/a');
    await _push(tester, '/a/p');
    _router.pushReplacement<void>('/c');
    await tester.pumpAndSettle();
    await _back(tester);
    expect(_place(), '/a');
    await _forward(tester);
    expect(
      _router.routerDelegate.currentConfiguration.last.matchedLocation,
      '/c',
    );
    expect(_history.canGoForward, isFalse);
  });

  testWidgets('the entry limit holds when a page closes', (tester) async {
    await _restoredPageOverOtherPlace(tester);
    for (var i = 0; i < 60; i++) {
      await _go(tester, i.isEven ? '/c' : '/b');
    }
    var steps = 0;
    while (_history.canGoBack) {
      await _back(tester);
      steps++;
    }
    expect(steps, 49);
  });
}
