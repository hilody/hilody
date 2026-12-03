import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kanaru/src/extension/state/extension_providers.dart';
import 'package:kanaru/src/extension/state/extension_registry.dart';
import 'package:kanaru/src/extension/state/registry_entries.dart';
import 'package:kanaru/src/library/state/browse/selection_providers.dart';
import 'package:kanaru/src/shell/ui/mobile_shell.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../playback/support/ui_host.dart';
import '../support/async_settle.dart';

/// Opens each kind of tab-page modal from the root page of a non-Home tab of
/// the real [MobileShell] (a branch navigator under the root one), so the
/// shell's own Back chain is live.
final _items = [
  for (final (i, id, path) in [(0, 'home', '/'), (1, 'shell', '/shell')])
    NavItem(
      id: id,
      path: path,
      icon: KIcons.placeholder,
      selectedIcon: KIcons.placeholder,
      label: (_) => id,
      order: i,
    ),
];

final _routes = <RouteBase>[
  StatefulShellRoute.indexedStack(
    builder: (context, state, shell) =>
        MobileShell(navigationShell: shell, items: _items),
    branches: [
      // Home. The harness's own `/` route matches first, so this branch only
      // gives the shell its Home index (Back from the other tab goes there).
      StatefulShellBranch(
        routes: [GoRoute(path: '/', builder: (_, _) => const SizedBox())],
      ),
      StatefulShellBranch(
        routes: [
          GoRoute(
            path: '/shell',
            builder: (_, _) => Builder(
              builder: (context) => Column(
                children: [
                  TextButton(
                    onPressed: () => showSelectionPicker<int>(
                      context,
                      title: const Text('Pick'),
                      options: const [
                        SelectionOption(value: 1, title: Text('One')),
                        SelectionOption(value: 2, title: Text('Two')),
                      ],
                      selected: 1,
                    ),
                    child: const Text('open picker'),
                  ),
                  TextButton(
                    onPressed: () => showMultiSelectionPicker<int>(
                      context,
                      title: const Text('Multi'),
                      options: const [
                        SelectionOption(value: 1, title: Text('One')),
                        SelectionOption(value: 2, title: Text('Two')),
                      ],
                      initial: const {1},
                      cancelLabel: 'Cancel',
                      confirmLabel: (_) => 'Done',
                    ),
                    child: const Text('open multi'),
                  ),
                  TextButton(
                    onPressed: () => showKSheet<void>(
                      context,
                      builder: (_) => const Text('sheet content'),
                    ),
                    child: const Text('open sheet'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    ],
  ),
];

Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// True when [content] sits on the app's root navigator, not a tab's.
bool _onRoot(WidgetTester tester, Finder content) {
  final context = tester.element(content);
  return identical(
    Navigator.of(context),
    Navigator.of(context, rootNavigator: true),
  );
}

Future<UiHost> _pump(WidgetTester tester) async {
  final host = await pumpWithPlayer(
    tester,
    const SizedBox(),
    routes: _routes,
    size: const Size(390, 844),
    overrides: [
      extensionRegistryProvider.overrideWithValue(ExtensionRegistry()),
    ],
  );
  host.router!.go('/shell');
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  await settleIo(tester);
  return host;
}

void main() {
  for (final (opener, content) in [
    ('open picker', 'Two'),
    ('open multi', 'Two'),
    ('open sheet', 'sheet content'),
  ]) {
    testWidgets('"$opener" from a tab page opens on the root navigator, Back '
        'closes only it', (tester) async {
      final host = await _pump(tester);
      expect(find.text('open picker'), findsOneWidget);

      await tester.tap(find.text(opener));
      await _frames(tester);
      expect(find.text(content), findsOneWidget);
      expect(_onRoot(tester, find.text(content)), isTrue);

      await tester.binding.handlePopRoute();
      await _frames(tester);
      expect(find.text(content), findsNothing);
      // The tab page is still there.
      expect(find.text('open picker'), findsOneWidget);
      // The shell did not also leave the tab for Home.
      expect(host.router!.state.uri.path, '/shell');
    });
  }

  testWidgets('selection panel expanded: Back closes the picker sheet first, '
      'the selection and the panel stay', (tester) async {
    final host = await _pump(tester);
    final selection = host.container.read(librarySelectionProvider.notifier);
    selection.toggle(host.h.tracks[1]);
    selection.setExpanded(true);
    await tester.pump();
    await _frames(tester);

    await tester.tap(find.text('open picker'));
    await _frames(tester);
    expect(find.text('Two'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await _frames(tester);
    expect(find.text('Two'), findsNothing);
    final state = host.container.read(librarySelectionProvider);
    expect(state.expanded, isTrue);
    expect(state.ids, [host.h.tracks[1]]);
    expect(host.router!.state.uri.path, '/shell');
    expect(find.text('open picker'), findsOneWidget);

    selection.clear();
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
  });
}
