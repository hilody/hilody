import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/src/library/ui/leave_page.dart';
import 'package:material_ui/material_ui.dart';

/// A page at `/page`, pushed over `/`, whose tab [shown] can hide.
class _Rig {
  _Rig(this.router, this.shown);

  final GoRouter router;
  final ValueNotifier<bool> shown;

  BuildContext context(WidgetTester tester) =>
      tester.element(find.text('page', skipOffstage: false));

  void leave(WidgetTester tester) =>
      leavePageWhenShown(context(tester), fallback: '/fallback');
}

Future<_Rig> _pump(WidgetTester tester, {bool pageBelow = true}) async {
  final shown = ValueNotifier(true);
  final router = GoRouter(
    initialLocation: pageBelow ? '/' : '/page',
    routes: [
      GoRoute(path: '/', builder: (_, _) => const Text('home')),
      GoRoute(path: '/fallback', builder: (_, _) => const Text('fallback')),
      GoRoute(
        path: '/page',
        builder: (_, _) => ValueListenableBuilder<bool>(
          valueListenable: shown,
          builder: (_, value, child) =>
              TickerMode(enabled: value, child: child!),
          child: const Text('page'),
        ),
      ),
    ],
  );
  addTearDown(router.dispose);
  addTearDown(shown.dispose);
  await tester.pumpWidget(MaterialApp.router(routerConfig: router));
  if (pageBelow) unawaited(router.push<void>('/page'));
  await tester.pumpAndSettle();
  return _Rig(router, shown);
}

void main() {
  testWidgets('waits while its tab is hidden, then leaves once', (
    tester,
  ) async {
    final rig = await _pump(tester);
    rig.shown.value = false;
    await tester.pump();
    rig.leave(tester);
    await tester.pumpAndSettle();
    expect(find.text('page'), findsOneWidget);
    rig.shown.value = true;
    await tester.pumpAndSettle();
    expect(find.text('page'), findsNothing);
    expect(find.text('home'), findsOneWidget);
  });

  testWidgets('leaves a dialog above it open and goes when the dialog closes', (
    tester,
  ) async {
    final rig = await _pump(tester);
    final context = rig.context(tester);
    unawaited(
      showDialog<void>(
        context: context,
        builder: (_) => const Text('a dialog'),
      ),
    );
    await tester.pumpAndSettle();
    rig.leave(tester);
    await tester.pumpAndSettle();
    expect(find.text('a dialog'), findsOneWidget);
    expect(find.text('page'), findsOneWidget);
    Navigator.of(context, rootNavigator: true).pop();
    await tester.pumpAndSettle();
    expect(find.text('a dialog'), findsNothing);
    expect(find.text('page'), findsNothing);
    expect(find.text('home'), findsOneWidget);
  });

  testWidgets('goes to the fallback with no page below', (tester) async {
    final rig = await _pump(tester, pageBelow: false);
    rig.leave(tester);
    await tester.pumpAndSettle();
    expect(find.text('fallback'), findsOneWidget);
  });

  testWidgets('leaves on the next frame when none was pending', (tester) async {
    final rig = await _pump(tester);
    final route = ModalRoute.of(rig.context(tester))!;
    expect(tester.binding.hasScheduledFrame, isFalse);
    rig.leave(tester);
    expect(tester.binding.hasScheduledFrame, isTrue);
    await tester.pump();
    expect(route.isActive, isFalse);
    await tester.pumpAndSettle();
  });
}
