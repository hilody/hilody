import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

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
  _Rig(this.navigator, this.state);
  final NavigatorState navigator;
  final _ProbeState state;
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
  unawaited(
    nav.currentState!.push(
      PageRouteBuilder<void>(
        opaque: false,
        pageBuilder: (_, _, _) => _Probe(onState: (s) => probe = s),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return _Rig(nav.currentState!, probe);
}

void unawaited(Future<void> f) {}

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
}
