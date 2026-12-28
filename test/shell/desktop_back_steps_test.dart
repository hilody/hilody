import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'support/desktop_now_playing_host.dart';

/// A page with two steps: Back on the second goes to the first.
class _Steps extends StatefulWidget {
  const _Steps();

  @override
  State<_Steps> createState() => _StepsState();
}

class _StepsState extends State<_Steps> {
  int _step = 2;

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _step == 1,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) setState(() => _step--);
    },
    child: Text('step $_step'),
  );
}

/// A page whose steps are places: Back replaces it with the level above, as the
/// Folders page does. The top has no query there either.
Widget _level(BuildContext context, GoRouterState state) {
  final n = int.parse(state.uri.queryParameters['n'] ?? '0');
  return PopScope(
    canPop: n == 0,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) context.replace(n == 1 ? '/levels' : '/levels?n=${n - 1}');
    },
    child: Text('level $n'),
  );
}

Future<void> _esc(WidgetTester tester) =>
    tester.sendKeyEvent(LogicalKeyboardKey.escape);

Future<void> _altLeft(WidgetTester tester) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
  await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
}

Future<void> _mouseBack(WidgetTester tester) => tester.tapAt(
  const Offset(640, 300),
  buttons: kBackMouseButton,
  kind: PointerDeviceKind.mouse,
);

Future<DesktopHost> _pump(WidgetTester tester) => pumpDesktopShell(
  tester,
  routes: [
    GoRoute(path: '/steps', builder: (_, _) => const _Steps()),
    GoRoute(path: '/levels', builder: _level),
  ],
);

Future<void> _open(WidgetTester tester, DesktopHost host) async {
  unawaited(host.routerRef.push('/steps'));
  await tester.pump();
  await settleSlide(tester);
}

void main() {
  for (final (name, press) in [
    ('Esc', _esc),
    ('Alt+Left', _altLeft),
    ('the mouse Back button', _mouseBack),
  ]) {
    testWidgets('$name takes a step of the page, then leaves it', (
      tester,
    ) async {
      final host = await _pump(tester);
      await _open(tester, host);

      await press(tester);
      await settleSlide(tester);
      expect(find.text('step 1'), findsOneWidget);

      await press(tester);
      await settleSlide(tester);
      expect(find.text('step 1'), findsNothing);
      expect(find.text('row 0'), findsOneWidget);
    });
  }

  for (final (name, visited) in [
    ('opened from the top', ['/levels', '/levels?n=1', '/levels?n=2']),
    ('opened deep', ['/levels?n=2']),
  ]) {
    testWidgets('steps that are places lead out of the page, $name', (
      tester,
    ) async {
      final host = await _pump(tester);
      for (final place in visited) {
        host.routerRef.go(place);
        await settleSlide(tester);
      }

      for (final shown in ['level 1', 'level 0', 'row 0']) {
        await _esc(tester);
        await settleSlide(tester);
        expect(find.text(shown), findsOneWidget);
      }
    });
  }

  testWidgets('a plain page still goes back in the history', (tester) async {
    final host = await _pump(tester);
    // Not pushed: only the history leads back.
    host.routerRef.go('/other');
    await settleSlide(tester);

    await _esc(tester);
    await settleSlide(tester);

    expect(find.text('row 0'), findsOneWidget);
  });

  testWidgets('a dialog closes before the page takes a step', (tester) async {
    final host = await _pump(tester);
    await _open(tester, host);
    unawaited(
      showDialog<void>(
        context: tester.element(find.text('step 2')),
        builder: (_) => const AlertDialog(content: Text('dialog')),
      ),
    );
    await settleSlide(tester);

    await _esc(tester);
    await settleSlide(tester);

    expect(find.text('dialog'), findsNothing);
    expect(find.text('step 2'), findsOneWidget);
  });
}
