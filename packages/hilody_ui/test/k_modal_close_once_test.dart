import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';

class _Probe extends StatefulWidget {
  const _Probe({required this.onState});
  final void Function(_ProbeState) onState;

  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> with KModalCloseOnce<_Probe> {
  int closings = 0;

  @override
  void initState() {
    super.initState();
    widget.onState(this);
  }

  @override
  void onModalClosing() => closings++;

  @override
  Widget build(BuildContext context) => const Text('modal');
}

class _Rig {
  _Rig(this.navigator, this.state, this.result);
  final NavigatorState navigator;
  final _ProbeState state;
  final Future<Object?> result;
}

/// A home page, a page below the modal, and the modal on top.
Future<_Rig> _pump(WidgetTester tester) async {
  final nav = GlobalKey<NavigatorState>();
  late _ProbeState probe;
  await tester.pumpWidget(
    WidgetsApp(
      color: const Color(0xFF000000),
      navigatorKey: nav,
      pageRouteBuilder: <T>(settings, builder) => PageRouteBuilder<T>(
        settings: settings,
        pageBuilder: (context, _, _) => builder(context),
      ),
      home: const Text('home'),
    ),
  );
  unawaited(
    nav.currentState!.push(
      PageRouteBuilder<void>(pageBuilder: (_, _, _) => const Text('below')),
    ),
  );
  await tester.pumpAndSettle();
  final result = nav.currentState!.push<Object?>(
    PageRouteBuilder<Object?>(
      opaque: false,
      pageBuilder: (_, _, _) => _Probe(onState: (s) => probe = s),
    ),
  );
  await tester.pumpAndSettle();
  return _Rig(nav.currentState!, probe, result);
}

void main() {
  testWidgets('closes once whatever asks first', (tester) async {
    final rig = await _pump(tester);
    expect(rig.state.requestModalClose(), isTrue);
    expect(rig.state.requestModalClose(), isFalse);
    await tester.pumpAndSettle();
    expect(find.text('modal'), findsNothing);
    expect(find.text('below'), findsOneWidget);
    expect(rig.state.closings, 1);
  });

  testWidgets('a covered modal closes when it is current again', (
    tester,
  ) async {
    final rig = await _pump(tester);
    unawaited(
      rig.navigator.push(
        PageRouteBuilder<void>(pageBuilder: (_, _, _) => const Text('cover')),
      ),
    );
    await tester.pumpAndSettle();
    expect(rig.state.requestModalClose(), isTrue);
    await tester.pumpAndSettle();
    expect(find.text('cover'), findsOneWidget, reason: 'still waiting');
    expect(rig.state.closings, 0);

    rig.navigator.pop();
    await tester.pumpAndSettle();
    expect(find.text('modal'), findsNothing);
    expect(find.text('below'), findsOneWidget);
    expect(rig.state.closings, 1);
  });

  testWidgets('a route that already left is not closed again', (tester) async {
    final rig = await _pump(tester);
    rig.navigator.pop(); // Back got there first; the exit animation runs
    await tester.pump();
    expect(rig.state.requestModalClose(), isFalse);
    expect(rig.state.closings, 0);
    await tester.pumpAndSettle();
    expect(find.text('below'), findsOneWidget);
  });

  testWidgets('Back as the cover leaves does not pop the page below', (
    tester,
  ) async {
    final rig = await _pump(tester);
    unawaited(
      rig.navigator.push(
        PageRouteBuilder<void>(pageBuilder: (_, _, _) => const Text('cover')),
      ),
    );
    await tester.pumpAndSettle();
    rig.state.requestModalClose();
    rig.navigator.pop(); // the cover leaves
    WidgetsBinding.instance.addPostFrameCallback((_) => rig.navigator.pop());
    await tester.pumpAndSettle();
    expect(find.text('below'), findsOneWidget);
    expect(find.text('modal'), findsNothing);
  });

  testWidgets('a second cover before the deferred pop retries when uncovered', (
    tester,
  ) async {
    final rig = await _pump(tester);
    unawaited(
      rig.navigator.push(
        PageRouteBuilder<void>(pageBuilder: (_, _, _) => const Text('cover 1')),
      ),
    );
    await tester.pumpAndSettle();
    expect(rig.state.requestModalClose(), isTrue);

    // Cover 1 leaves, making the modal current during build, then cover 2
    // pushes in an earlier post-frame callback before the deferred pop runs.
    rig.navigator.pop();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(
        rig.navigator.push(
          PageRouteBuilder<void>(
            pageBuilder: (_, _, _) => const Text('cover 2'),
          ),
        ),
      );
    });
    await tester.pumpAndSettle();
    expect(find.text('cover 2'), findsOneWidget);
    expect(rig.state.closings, 0);

    // Cover 2 leaves: the pending close must retry and pop the modal once.
    rig.navigator.pop();
    await tester.pumpAndSettle();
    expect(find.text('modal'), findsNothing);
    expect(find.text('below'), findsOneWidget);
    expect(rig.state.closings, 1);
  });

  testWidgets('forwards result on immediate close and ignores second close', (
    tester,
  ) async {
    final rig = await _pump(tester);
    expect(rig.state.requestModalClose('saved'), isTrue);
    expect(rig.state.requestModalClose('ignored'), isFalse);
    await tester.pumpAndSettle();
    expect(await rig.result, 'saved');
    expect(rig.state.closings, 1);
    expect(find.text('below'), findsOneWidget);
  });

  testWidgets('forwards result when uncovered after a second cover', (
    tester,
  ) async {
    final rig = await _pump(tester);
    unawaited(
      rig.navigator.push(
        PageRouteBuilder<void>(pageBuilder: (_, _, _) => const Text('cover 1')),
      ),
    );
    await tester.pumpAndSettle();
    expect(rig.state.requestModalClose('deferred'), isTrue);
    expect(rig.state.requestModalClose('second'), isFalse);

    rig.navigator.pop();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(
        rig.navigator.push(
          PageRouteBuilder<void>(
            pageBuilder: (_, _, _) => const Text('cover 2'),
          ),
        ),
      );
    });
    await tester.pumpAndSettle();
    expect(find.text('cover 2'), findsOneWidget);
    expect(rig.state.closings, 0);

    rig.navigator.pop();
    await tester.pumpAndSettle();
    expect(find.text('modal'), findsNothing);
    expect(find.text('below'), findsOneWidget);
    expect(rig.state.closings, 1);
    expect(await rig.result, 'deferred');
  });

  testWidgets('dismissed modal while covered does not pop route below', (
    tester,
  ) async {
    final rig = await _pump(tester);
    final modalRoute = ModalRoute.of(rig.state.context)!;
    unawaited(
      rig.navigator.push(
        PageRouteBuilder<void>(pageBuilder: (_, _, _) => const Text('cover')),
      ),
    );
    await tester.pumpAndSettle();
    expect(rig.state.requestModalClose('stale'), isTrue);
    rig.navigator.removeRoute(modalRoute);
    await tester.pumpAndSettle();
    rig.navigator.pop();
    await tester.pumpAndSettle();
    expect(find.text('below'), findsOneWidget);
    expect(rig.state.closings, 0);
  });

  testWidgets(
    'requestModalClose after dispose returns false without throwing',
    (tester) async {
      final rig = await _pump(tester);
      rig.navigator.pop();
      await tester.pumpAndSettle();
      expect(rig.state.mounted, isFalse);
      expect(rig.state.requestModalClose('late'), isFalse);
      expect(rig.state.closings, 0);
      expect(find.text('below'), findsOneWidget);
    },
  );
}
