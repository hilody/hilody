import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kanaru/src/library/ui/router_top_location.dart';
import 'package:material_ui/material_ui.dart';

Uri? _seen;

GoRouter _router() => GoRouter(
  initialLocation: '/a',
  routes: [
    for (final path in ['/a', '/b'])
      GoRoute(path: path, builder: (context, _) => Text(path)),
  ],
);

Future<GoRouter> _pump(WidgetTester tester) async {
  final router = _router();
  addTearDown(router.dispose);
  await tester.pumpWidget(MaterialApp.router(routerConfig: router));
  await tester.pumpAndSettle();
  return router;
}

Uri? _top(WidgetTester tester) =>
    routerTopLocation(tester.element(find.byType(Text).last));

void main() {
  testWidgets('a go location is the top', (tester) async {
    final router = await _pump(tester);
    expect(_top(tester), Uri.parse('/a'));
    router.go('/b?section=x');
    await tester.pumpAndSettle();
    expect(_top(tester), Uri.parse('/b?section=x'));
  });

  testWidgets('a pushed page is the top, with its query', (tester) async {
    final router = await _pump(tester);
    router.go('/a');
    router.push('/b?section=x');
    await tester.pumpAndSettle();
    expect(_top(tester), Uri.parse('/b?section=x'));
    router.pop();
    await tester.pumpAndSettle();
    expect(_top(tester), Uri.parse('/a'));
  });

  testWidgets('a replaced page is the top', (tester) async {
    final router = await _pump(tester);
    router.replace('/b?section=y');
    await tester.pumpAndSettle();
    expect(_top(tester), Uri.parse('/b?section=y'));
  });

  testWidgets('no router gives null', (tester) async {
    _seen = Uri();
    await tester.pumpWidget(
      Builder(
        builder: (context) {
          _seen = routerTopLocation(context);
          return const SizedBox.shrink();
        },
      ),
    );
    expect(_seen, isNull);
  });
}
