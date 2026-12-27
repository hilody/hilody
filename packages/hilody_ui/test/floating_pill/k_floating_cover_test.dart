import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('a cover counts only while active, on the top route and '
      'ticking', (tester) async {
    final navigator = GlobalKey<NavigatorState>();
    final state = ValueNotifier((active: false, ticking: true));
    addTearDown(state.dispose);
    late KFloatingFloorController scope;
    await tester.pumpWidget(
      KFloatingFloorScope(
        child: MaterialApp(
          navigatorKey: navigator,
          home: Builder(
            builder: (context) {
              scope = KFloatingFloorScope.of(context);
              return ValueListenableBuilder(
                valueListenable: state,
                builder: (_, value, _) => TickerMode(
                  enabled: value.ticking,
                  child: KFloatingCover(
                    active: value.active,
                    child: const SizedBox(),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
    Future<bool> covered(bool active, {bool ticking = true}) async {
      state.value = (active: active, ticking: ticking);
      await tester.pumpAndSettle();
      return scope.covered.value;
    }

    expect(await covered(false), isFalse);
    expect(await covered(true), isTrue);
    expect(await covered(true, ticking: false), isFalse);
    expect(await covered(true), isTrue);
    navigator.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => const SizedBox()),
    );
    await tester.pumpAndSettle();
    expect(scope.covered.value, isFalse, reason: 'under another page');
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(scope.covered.value, isTrue);
    // A see-through route leaves the tickers of the page below running.
    navigator.currentState!.push(
      PageRouteBuilder<void>(
        opaque: false,
        pageBuilder: (_, _, _) => const SizedBox(),
      ),
    );
    await tester.pumpAndSettle();
    expect(scope.covered.value, isFalse, reason: 'not the top route');
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(scope.covered.value, isTrue);
    await tester.pumpWidget(KFloatingFloorScope(child: const SizedBox()));
    await tester.pumpAndSettle();
    expect(scope.covered.value, isFalse, reason: 'taken out of the tree');
  });

  testWidgets('an open menu and an open suggestion list cover', (tester) async {
    final menu = KFabMenuController();
    addTearDown(menu.dispose);
    final list = ValueNotifier<Widget?>(null);
    addTearDown(list.dispose);
    late KFloatingFloorController scope;
    await tester.pumpWidget(
      KFloatingFloorScope(
        child: MaterialApp(
          home: Builder(
            builder: (context) {
              scope = KFloatingFloorScope.of(context);
              return Scaffold(
                body: KFabMenu(
                  controller: menu,
                  openTooltip: 'open',
                  closeTooltip: 'close',
                  items: const [KFabMenuItem(icon: Icons.add, label: 'a')],
                  child: ValueListenableBuilder(
                    valueListenable: list,
                    builder: (_, value, _) => KSuggestionAnchor(
                      list: value,
                      onDismiss: () {},
                      child: const SizedBox(height: 40),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(scope.covered.value, isFalse);
    expect(scope.floor.value, isNotNull, reason: 'the menu button is a floor');
    for (final (cover, uncover) in [
      (menu.open, menu.close),
      (() => list.value = const Text('s'), () => list.value = null),
    ]) {
      cover();
      await tester.pumpAndSettle();
      expect(scope.covered.value, isTrue);
      uncover();
      await tester.pumpAndSettle();
      expect(scope.covered.value, isFalse);
    }
  });
}
