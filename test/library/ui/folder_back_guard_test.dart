import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kanaru/src/library/ui/folders/folder_back.dart';
import 'package:kanaru/src/library/ui/folders/folder_locations.dart';
import 'package:material_ui/material_ui.dart';

FolderLocation _at(String key) => FolderLocation(sourceUid: 's', key: key);

Widget _guard({
  required FolderLocation entry,
  required FolderLocation current,
  required FolderLocation? parent,
  FolderLocation? left,
}) => FolderBackGuard(
  parent: parent,
  entry: entry,
  current: current,
  left: left,
  filterOpen: false,
  child: const SizedBox(),
);

Future<bool> _canPop(
  WidgetTester tester, {
  required FolderLocation entry,
  required FolderLocation current,
  required FolderLocation? parent,
}) async {
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: _guard(entry: entry, current: current, parent: parent),
    ),
  );
  return tester
      .widget<PopScope<Object?>>(find.byWidgetPredicate((w) => w is PopScope))
      .canPop;
}

void main() {
  testWidgets('a page opened at a music folder root climbs, then leaves', (
    tester,
  ) async {
    final root = _at('');
    // Deep inside: Back climbs (the page does not pop).
    expect(
      await _canPop(tester, entry: root, current: _at('X/Y'), parent: _at('X')),
      isFalse,
    );
    // Back at the root level it was opened at: the page leaves.
    expect(
      await _canPop(tester, entry: root, current: root, parent: null),
      isTrue,
    );
    expect(
      await _canPop(
        tester,
        entry: root,
        current: root,
        parent: FolderLocation.top,
      ),
      isTrue,
    );
  });

  testWidgets('climbing one level at a time never skips the entry level', (
    tester,
  ) async {
    // Opened at X; one real level up from X/Y is X, where the page leaves.
    expect(
      await _canPop(
        tester,
        entry: _at('X'),
        current: _at('X/Y'),
        parent: _at('X'),
      ),
      isFalse,
    );
    expect(
      await _canPop(
        tester,
        entry: _at('X'),
        current: _at('X'),
        parent: _at(''),
      ),
      isTrue,
    );
  });

  testWidgets('Back moves up with the folder it left and the entry level', (
    tester,
  ) async {
    final seen = <Object?>[];
    final router = GoRouter(
      initialLocation: _at('X/Y').path,
      routes: [
        GoRoute(
          path: '/library/folders',
          builder: (context, state) {
            seen.add(state.extra);
            return _guard(
              entry: _at('X'),
              current: FolderLocation.parse(state.uri),
              parent: _at('X'),
              left: _at('X/Y'),
            );
          },
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    final extra = seen.last as FolderRouteExtra;
    expect(extra.entry, _at('X'));
    expect(extra.left, _at('X/Y'));
    expect(router.routeInformationProvider.value.uri.toString(), _at('X').path);
  });
}
