import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/registry_entries.dart';
import 'package:material_ui/material_ui.dart';

import '../../library/home/state/fake_home_store.dart';
import '../../support/fake_local_copies_ui.dart';
import 'support/home_host.dart';

FakeHomeStore _played() => FakeHomeStore()
  ..hasTracksValue = true
  ..recent = FakeHomeStore.ids(1, 3)
  ..added = FakeHomeStore.ids(100, 3);

Future<HomeHost> _pump(
  WidgetTester tester,
  LocalCopiesUi ui, {
  FakeHomeStore? store,
}) => pumpHome(
  tester,
  store: store ?? _played(),
  height: 1800,
  overrides: [localCopiesUiProvider.overrideWithValue(ui)],
);

double _top(WidgetTester tester, String text) =>
    tester.getTopLeft(find.text(text)).dy;

void main() {
  testWidgets('the shelf sits after Recently played and follows available', (
    tester,
  ) async {
    final available = ValueNotifier(false);
    final host = await _pump(tester, fakeLocalCopiesUi(available));
    expect(find.text('offline shelf'), findsNothing);
    final added = _top(tester, 'Recently added');
    available.value = true;
    await tester.pumpAndSettle();
    expect(
      _top(tester, 'offline shelf'),
      greaterThan(_top(tester, 'Recently played')),
    );
    expect(
      _top(tester, 'offline shelf'),
      lessThan(_top(tester, 'Recently added')),
    );
    available.value = false;
    await tester.pumpAndSettle();
    expect(find.text('offline shelf'), findsNothing);
    expect(_top(tester, 'Recently added'), added);
    await endHome(tester, host);
  });

  testWidgets('with nothing played the shelf comes first', (tester) async {
    final host = await _pump(
      tester,
      fakeLocalCopiesUi(ValueNotifier(true)),
      store: _played()..recent = [],
    );
    expect(
      _top(tester, 'offline shelf'),
      lessThan(_top(tester, 'Recently added')),
    );
    await endHome(tester, host);
  });

  testWidgets('a shelf that throws leaves Home', (tester) async {
    final host = await _pump(
      tester,
      LocalCopiesUi(
        available: ValueNotifier(true),
        homeShelf: (_) => throw StateError('boom'),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Recently added'), findsOneWidget);
    await endHome(tester, host);
  });
}
