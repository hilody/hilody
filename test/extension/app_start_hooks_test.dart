import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/hilody.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/router/ui/hilody_app.dart';

import '../support/app_harness.dart';

class _Ext implements HilodyExtension {
  _Ext(this.hooks);
  final List<AppStartHook> hooks;
  @override
  String get id => 'hooks';
  @override
  void register(ExtensionRegistry registry) =>
      hooks.forEach(registry.addAppStartHook);
}

class _Counter extends Notifier<int> {
  @override
  int build() => 0;
  void bump() => state++;
}

void main() {
  test('hooks run once, in order, and a throwing one stops nothing', () {
    final calls = <int>[];
    final containers = <ProviderContainer>[];
    void record(int n, ProviderContainer c) {
      calls.add(n);
      containers.add(c);
    }

    final registry = ExtensionRegistry()
      ..install([
        _Ext([
          (c) => record(1, c),
          (c) {
            record(2, c);
            throw StateError('boom');
          },
          (c) => record(3, c),
        ]),
      ]);
    final container = ProviderContainer(
      overrides: [extensionRegistryProvider.overrideWithValue(registry)],
    );
    addTearDown(container.dispose);

    container.read(appStartHooksProvider)();
    container.read(appStartHooksProvider)();

    expect(calls, [1, 2, 3]);
    expect(containers, everyElement(same(container)));
  });

  test('a hook may change another provider right away', () {
    final counter = NotifierProvider<_Counter, int>(_Counter.new);
    var finished = false;
    final registry = ExtensionRegistry()
      ..install([
        _Ext([
          (c) {
            c.read(counter.notifier).bump();
            finished = true;
          },
        ]),
      ]);
    final container = ProviderContainer(
      overrides: [extensionRegistryProvider.overrideWithValue(registry)],
    );
    addTearDown(container.dispose);

    container.read(appStartHooksProvider)();

    expect(container.read(counter), 1);
    // Inside a provider build the change lands, then Riverpod throws.
    expect(finished, isTrue);
  });

  testWidgets('the app runs the hooks once and survives a throwing one', (
    tester,
  ) async {
    var calls = 0;
    SchedulerPhase? phase;
    final container = await pumpHilodyApp(
      tester,
      extensions: [
        ...builtInExtensions,
        _Ext([
          (_) => throw StateError('boom'),
          (_) {
            calls++;
            phase = SchedulerBinding.instance.schedulerPhase;
          },
        ]),
      ],
      settle: false,
    );
    expect(calls, 1);
    expect(phase, SchedulerPhase.postFrameCallbacks);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    // A new root State calls the hooks again after its own first frame.
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: HilodyApp(key: UniqueKey()),
      ),
    );
    await tester.pumpAndSettle();

    expect(calls, 1);
    expect(find.byType(ErrorWidget), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
