import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show Colors, showDialog;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/platform/data/edge_to_edge.dart';
import 'package:hilody/src/platform/state/edge_to_edge_provider.dart';

import '../support/app_harness.dart';

void _lifecycle(WidgetTester tester, AppLifecycleState state) =>
    tester.binding.handleAppLifecycleStateChanged(state);

/// The app leaves the screen and comes back, through the legal states.
void _background(WidgetTester tester) {
  for (final s in [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
  ]) {
    _lifecycle(tester, s);
  }
}

void _foreground(WidgetTester tester) {
  for (final s in [
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ]) {
    _lifecycle(tester, s);
  }
}

SystemUiOverlayStyle _rootStyle(WidgetTester tester) => tester
    .widget<AnnotatedRegion<SystemUiOverlayStyle>>(
      find.byType(AnnotatedRegion<SystemUiOverlayStyle>).first,
    )
    .value;

void main() {
  testWidgets('detached then resumed applies the mode again', (tester) async {
    final modes = <SystemUiMode>[];
    var calls = 0;
    final c = await pumpHilodyApp(
      tester,
      overrides: [
        edgeToEdgeResolverProvider.overrideWithValue(() {
          calls++;
          return resolveEdgeToEdge(
            isAndroid: true,
            sdkInt: () async => 34,
            setMode: (mode) async => modes.add(mode),
          );
        }),
      ],
    );
    final before = calls;
    _background(tester);
    _lifecycle(tester, AppLifecycleState.detached);
    await tester.pump();
    expect(calls, before, reason: 'nothing happens while the window is gone');
    _lifecycle(tester, AppLifecycleState.resumed);
    await tester.pump();
    expect(calls, before + 1);
    expect(modes, isNotEmpty);
    expect(modes.last, SystemUiMode.edgeToEdge);
    expect(c.read(edgeToEdgeProvider), isTrue);
  });

  testWidgets('a failure at startup is answered on the next resume', (
    tester,
  ) async {
    var attempt = 0;
    final c = await pumpHilodyApp(
      tester,
      overrides: [
        edgeToEdgeResolverProvider.overrideWithValue(
          () => resolveEdgeToEdge(
            isAndroid: true,
            // The engine began with no Activity: no channel at first.
            sdkInt: () async {
              if (attempt++ == 0) throw StateError('no activity');
              return 33;
            },
            setMode: (_) async {},
          ),
        ),
      ],
    );
    // The first resume hits the failure.
    _background(tester);
    _foreground(tester);
    await tester.pump();
    expect(c.read(edgeToEdgeProvider), isFalse);
    expect(
      _rootStyle(tester).systemNavigationBarColor,
      isNull,
      reason: 'the system bar stays the system\'s while it is unknown',
    );

    _background(tester);
    _foreground(tester);
    await tester.pump();
    expect(c.read(edgeToEdgeProvider), isTrue);
    expect(_rootStyle(tester).systemNavigationBarColor, Colors.transparent);
  });

  testWidgets('API 28 is never edge-to-edge, however often it resumes', (
    tester,
  ) async {
    final modes = <SystemUiMode>[];
    final c = await pumpHilodyApp(
      tester,
      overrides: [
        edgeToEdgeResolverProvider.overrideWithValue(
          () => resolveEdgeToEdge(
            isAndroid: true,
            sdkInt: () async => 28,
            setMode: (mode) async => modes.add(mode),
          ),
        ),
      ],
    );
    for (var i = 0; i < 2; i++) {
      _background(tester);
      _foreground(tester);
      await tester.pump();
    }
    expect(c.read(edgeToEdgeProvider), isFalse);
    expect(modes, isEmpty);
  });

  testWidgets('a resume says again who answers Back, for a new Activity', (
    tester,
  ) async {
    await pumpHilodyApp(
      tester,
      overrides: [
        edgeToEdgeResolverProvider.overrideWithValue(() async => true),
      ],
    );
    final told = <Object?>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemNavigator.setFrameworkHandlesBack') {
        told.add(call.arguments);
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final navigator = tester.state<NavigatorState>(
      find.byType(Navigator).first,
    );
    showDialog<void>(
      context: navigator.context,
      builder: (_) => const SizedBox(),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    told.clear();
    _background(tester);
    _foreground(tester);
    await tester.pump();
    expect(told, [true]);
  });

  testWidgets('a removed app no longer listens', (tester) async {
    var calls = 0;
    await pumpHilodyApp(
      tester,
      overrides: [
        edgeToEdgeResolverProvider.overrideWithValue(() async {
          calls++;
          return true;
        }),
      ],
    );
    await tester.pumpWidget(const SizedBox());
    final before = calls;
    _background(tester);
    _foreground(tester);
    await tester.pump();
    expect(calls, before);
  });
}
