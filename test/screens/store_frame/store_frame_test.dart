import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/platform/state/settings_save_status_provider.dart';
import 'package:hilody/src/plugins/domain/install/repo_results.dart';
import 'package:hilody/src/plugins/state/store_view_models.dart';
import 'package:hilody/src/screens/store_frame/store_frame.dart';
import 'package:hilody/src/screens/store_frame/store_repo_banner.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/icon_button_finders.dart';

Future<void> _pumpFrame(
  WidgetTester tester, {
  required Widget child,
  Size size = const Size(400, 900),
  double textScale = 1,
  bool reduceMotion = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsSaveFailingProvider.overrideWith((ref) => Stream.value(false)),
      ],
      child: MaterialApp(
        theme: buildHilodyTheme(brightness: Brightness.light),
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, inner) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            disableAnimations: reduceMotion,
          ),
          child: inner!,
        ),
        home: Scaffold(body: child),
      ),
    ),
  );
  await tester.pump();
}

StoreFrame _frame({
  required TextEditingController search,
  bool filterDiffers = false,
  Widget Function(BuildContext, bool)? filterBuilder,
  void Function(
    BuildContext, {
    required bool viaKeyboard,
    required VoidCallback triggerRefreshAll,
  })?
  onOpenMenu,
  Widget Function(
    BuildContext, {
    required VoidCallback triggerRefreshAll,
    required void Function(int repoId) triggerRefreshRepo,
  })?
  bannerBuilder,
  int repoCount = 0,
  Future<List<RepoRefreshResult>> Function()? onRefreshAll,
  Future<RepoRefreshResult?> Function(int repoId)? onRefreshRepo,
  String Function(int count)? refreshingMessage,
  String Function(int count)? refreshedMessage,
  String? refreshOfflineMessage,
  String? refreshFailedMessage,
  bool noMatch = false,
  bool loading = false,
  VoidCallback? onClearFilters,
  List<KStoreSection> sections = const [],
  Widget? footer,
  double maxWidth = KLayout.settings,
}) => StoreFrame(
  title: 'Demo store',
  parentPath: '/settings',
  searchController: search,
  searchHint: 'Search items',
  searchClearTooltip: 'Clear',
  onSearchChanged: (_) {},
  filterTooltip: 'Filter',
  filterDiffers: filterDiffers,
  filterDiffersLabel: 'differs from default',
  filterBuilder:
      filterBuilder ??
      (_, raised) => KStoreFilterBody(
        raised: raised,
        title: 'Filter',
        groups: const [],
        showingLabel: 'Showing 0 items',
        resetLabel: 'Reset',
        doneLabel: 'Done',
        onReset: null,
      ),
  menuTooltip: 'More options',
  onOpenMenu:
      onOpenMenu ?? (_, {required viaKeyboard, required triggerRefreshAll}) {},
  bannerBuilder: bannerBuilder,
  repoCount: repoCount,
  onRefreshAll: onRefreshAll,
  onRefreshRepo: onRefreshRepo,
  refreshingMessage: refreshingMessage,
  refreshedMessage: refreshedMessage,
  refreshOfflineMessage: refreshOfflineMessage,
  refreshFailedMessage: refreshFailedMessage,
  noMatch: noMatch,
  loading: loading,
  noMatchMessage: 'No matching items.',
  clearFiltersLabel: 'Clear filters',
  onClearFilters: onClearFilters,
  sections: sections,
  footer: footer,
  maxWidth: maxWidth,
);

void main() {
  testWidgets('the first load says it is loading', (tester) async {
    final semantics = tester.ensureSemantics();
    final search = TextEditingController();
    addTearDown(search.dispose);
    await _pumpFrame(
      tester,
      reduceMotion: true,
      child: _frame(search: search, loading: true),
    );
    // Would never return with the ring animating.
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Loading…'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('empty sections are hidden while populated ones render', (
    tester,
  ) async {
    final search = TextEditingController();
    addTearDown(search.dispose);
    var actionTaps = 0;
    await _pumpFrame(
      tester,
      child: _frame(
        search: search,
        sections: [
          KStoreSection.rows(
            title: 'Updates (1)',
            action: TextButton(
              onPressed: () => actionTaps++,
              child: const Text('Update all (1)'),
            ),
            itemCount: 1,
            itemBuilder: (_, _) => const SizedBox(
              height: 48,
              child: Center(child: Text('Item U')),
            ),
          ),
          KStoreSection.rows(
            title: 'Installed (0)',
            itemCount: 0,
            itemBuilder: (_, _) => const SizedBox.shrink(),
          ),
          KStoreSection.rows(
            title: 'Available (2)',
            itemCount: 2,
            itemBuilder: (_, i) =>
                SizedBox(height: 48, child: Center(child: Text('Item A$i'))),
          ),
        ],
        footer: const Text('Store footer note'),
      ),
    );
    expect(find.text('Updates (1)'), findsOneWidget);
    expect(find.text('Installed (0)'), findsNothing);
    expect(find.text('Available (2)'), findsOneWidget);
    expect(find.text('Item U'), findsOneWidget);
    expect(find.text('Item A0'), findsOneWidget);
    expect(find.text('Item A1'), findsOneWidget);
    expect(find.text('Store footer note'), findsOneWidget);
    await tester.tap(find.text('Update all (1)'));
    expect(actionTaps, 1);
  });

  testWidgets('filter button shows a primary dot only when filter differs', (
    tester,
  ) async {
    final search = TextEditingController();
    addTearDown(search.dispose);
    await _pumpFrame(
      tester,
      child: _frame(search: search, filterDiffers: false),
    );
    var button = tester.widget<KIconButton>(byIconButton('Filter'));
    expect(button.badgeDot, isFalse);
    expect(button.selected, isFalse);

    await _pumpFrame(
      tester,
      child: _frame(search: search, filterDiffers: true),
    );
    button = tester.widget<KIconButton>(byIconButton('Filter'));
    expect(button.badgeDot, isTrue);
    expect(button.selected, isTrue);
    expect(find.bySemanticsLabel('Filter, differs from default'), findsOne);
  });

  for (final (name, size) in [
    ('mobile sheet', const Size(400, 900)),
    ('desktop panel', const Size(1400, 900)),
  ]) {
    testWidgets('filter $name renders groups, toggles chips, and resets', (
      tester,
    ) async {
      final search = TextEditingController();
      addTearDown(search.dispose);
      final selected = <String>{'Alpha'};
      await _pumpFrame(
        tester,
        size: size,
        child: StatefulBuilder(
          builder: (context, setFrameState) => _frame(
            search: search,
            filterDiffers: selected.length != 1 || !selected.contains('Alpha'),
            filterBuilder: (_, raised) => StatefulBuilder(
              builder: (context, setSheetState) {
                final differs =
                    selected.length != 1 || !selected.contains('Alpha');
                return KStoreFilterBody(
                  raised: raised,
                  title: 'Filter',
                  showingLabel: 'Showing ${selected.length} items',
                  resetLabel: 'Reset',
                  doneLabel: 'Done',
                  onReset: differs
                      ? () {
                          selected
                            ..clear()
                            ..add('Alpha');
                          setSheetState(() {});
                          setFrameState(() {});
                        }
                      : null,
                  groups: [
                    KStoreFilterGroup(
                      title: 'Category',
                      chips: [
                        for (final label in ['Alpha', 'Beta'])
                          KStoreFilterChip(
                            label: label,
                            selected: selected.contains(label),
                            onTap: () {
                              if (!selected.remove(label)) selected.add(label);
                              setSheetState(() {});
                              setFrameState(() {});
                            },
                          ),
                      ],
                    ),
                    const KStoreFilterGroup(title: 'Empty group', chips: []),
                  ],
                );
              },
            ),
          ),
        ),
      );

      await tester.tap(byIconButton('Filter'));
      await tester.pumpAndSettle();
      expect(find.text('Category'), findsOneWidget);
      expect(find.text('Empty group'), findsNothing);
      expect(find.text('Showing 1 items'), findsOneWidget);
      expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, 'Reset'))
            .onPressed,
        isNull,
      );

      await tester.tap(find.widgetWithText(KChip, 'Beta'));
      await tester.pump();
      expect(find.text('Showing 2 items'), findsOneWidget);
      expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, 'Reset'))
            .onPressed,
        isNotNull,
      );

      await tester.tap(find.text('Reset'));
      await tester.pump();
      expect(find.text('Showing 1 items'), findsOneWidget);
      expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, 'Reset'))
            .onPressed,
        isNull,
      );

      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.text('Category'), findsNothing);
    });
  }

  testWidgets('no match renders notice and Clear filters invokes callback', (
    tester,
  ) async {
    final search = TextEditingController();
    addTearDown(search.dispose);
    var clears = 0;
    await _pumpFrame(
      tester,
      child: _frame(
        search: search,
        noMatch: true,
        onClearFilters: () => clears++,
      ),
    );
    expect(find.text('No matching items.'), findsOneWidget);
    await tester.tap(find.text('Clear filters'));
    expect(clears, 1);
  });

  testWidgets(
    'pull to refresh on mobile calls refresh once, drops RefreshIndicator '
    'spinner while row stays, then shows SnackBar',
    (tester) async {
      final search = TextEditingController();
      addTearDown(search.dispose);
      var calls = 0;
      final gate = Completer<List<RepoRefreshResult>>();
      VoidCallback? menuRefresh;
      await _pumpFrame(
        tester,
        size: const Size(400, 900),
        child: _frame(
          search: search,
          repoCount: 2,
          onRefreshAll: () {
            calls++;
            return gate.future;
          },
          refreshingMessage: (n) => n == 1
              ? 'Refreshing 1 repository…'
              : 'Refreshing $n repositories…',
          refreshedMessage: (n) =>
              n == 1 ? 'Refreshed 1 repository.' : 'Refreshed $n repositories.',
          refreshOfflineMessage: "Couldn't refresh: no network connection",
          refreshFailedMessage: "Couldn't refresh any repository.",
          onOpenMenu: (_, {required viaKeyboard, required triggerRefreshAll}) {
            menuRefresh = triggerRefreshAll;
          },
          sections: [
            KStoreSection.rows(
              title: 'Available (1)',
              itemCount: 1,
              itemBuilder: (_, _) =>
                  const SizedBox(height: 56, child: Text('One')),
            ),
          ],
        ),
      );
      expect(find.byType(RefreshIndicator), findsOneWidget);

      await tester.fling(
        find.byType(CustomScrollView),
        const Offset(0, 300),
        1000,
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(calls, 1);
      expect(find.text('Refreshing 2 repositories…'), findsOneWidget);
      // L2: only the refreshing row spins; RefreshIndicator spinner is gone.
      expect(find.byType(RefreshProgressIndicator), findsNothing);
      expect(find.byType(KStoreRefreshingRow), findsOneWidget);

      // Triggering via ⋮ while in flight must not start a second refresh.
      await tester.tap(byIconButton('More options'));
      await tester.pump();
      menuRefresh!();
      await tester.pump();
      expect(calls, 1);

      gate.complete(const [RepoRefreshResult(1), RepoRefreshResult(2)]);
      await tester.pumpAndSettle();
      expect(find.text('Refreshing 2 repositories…'), findsNothing);
      expect(find.text('Refreshed 2 repositories.'), findsOneWidget);
      expect(calls, 1);
    },
  );

  group('refresh result SnackBar (M1)', () {
    Future<void> runRefreshOutcome(
      WidgetTester tester,
      List<RepoRefreshResult> results,
    ) async {
      final search = TextEditingController();
      addTearDown(search.dispose);
      await _pumpFrame(
        tester,
        size: const Size(1400, 900),
        child: _frame(
          search: search,
          repoCount: results.length,
          onRefreshAll: () async => results,
          refreshingMessage: (n) => n == 1
              ? 'Refreshing 1 repository…'
              : 'Refreshing $n repositories…',
          refreshedMessage: (n) =>
              n == 1 ? 'Refreshed 1 repository.' : 'Refreshed $n repositories.',
          refreshOfflineMessage: "Couldn't refresh: no network connection",
          refreshFailedMessage: "Couldn't refresh any repository.",
          onOpenMenu: (_, {required viaKeyboard, required triggerRefreshAll}) {
            triggerRefreshAll();
          },
        ),
      );
      await tester.tap(byIconButton('More options'));
      await tester.pumpAndSettle();
    }

    testWidgets('all ok reports total count', (tester) async {
      await runRefreshOutcome(tester, const [
        RepoRefreshResult(1),
        RepoRefreshResult(2),
      ]);
      expect(find.text('Refreshed 2 repositories.'), findsOneWidget);
    });

    testWidgets('partial failure counts only succeeded repos', (tester) async {
      await runRefreshOutcome(tester, const [
        RepoRefreshResult(1),
        RepoRefreshResult(2, RepoError.badStatus),
      ]);
      expect(find.text('Refreshed 1 repository.'), findsOneWidget);
      expect(find.text('Refreshed 2 repositories.'), findsNothing);
    });

    testWidgets('every repo failing offline shows offline SnackBar', (
      tester,
    ) async {
      await runRefreshOutcome(tester, const [
        RepoRefreshResult(1, RepoError.network),
        RepoRefreshResult(2, RepoError.timeout),
      ]);
      expect(
        find.text("Couldn't refresh: no network connection"),
        findsOneWidget,
      );
    });

    testWidgets(
      'every repo failing non-offline shows generic failure SnackBar',
      (tester) async {
        await runRefreshOutcome(tester, const [
          RepoRefreshResult(1, RepoError.badStatus),
          RepoRefreshResult(2, RepoError.network),
        ]);
        expect(find.text("Couldn't refresh any repository."), findsOneWidget);
      },
    );
  });

  testWidgets('desktop omits pull to refresh; menu refresh still runs once', (
    tester,
  ) async {
    final search = TextEditingController();
    addTearDown(search.dispose);
    var calls = 0;
    final gate = Completer<List<RepoRefreshResult>>();
    await _pumpFrame(
      tester,
      size: const Size(1400, 900),
      child: _frame(
        search: search,
        repoCount: 1,
        onRefreshAll: () {
          calls++;
          return gate.future;
        },
        refreshingMessage: (n) =>
            n == 1 ? 'Refreshing 1 repository…' : 'Refreshing $n repositories…',
        refreshedMessage: (n) =>
            n == 1 ? 'Refreshed 1 repository.' : 'Refreshed $n repositories.',
        onOpenMenu: (_, {required viaKeyboard, required triggerRefreshAll}) {
          triggerRefreshAll();
        },
      ),
    );
    expect(find.byType(RefreshIndicator), findsNothing);
    await tester.tap(byIconButton('More options'));
    await tester.pump();
    expect(calls, 1);
    expect(find.text('Refreshing 1 repository…'), findsOneWidget);
    gate.complete(const [RepoRefreshResult(1)]);
    await tester.pumpAndSettle();
    expect(find.text('Refreshing 1 repository…'), findsNothing);
    expect(find.text('Refreshed 1 repository.'), findsOneWidget);
  });

  testWidgets(
    'banner Retry uses frame refresh flow (row + SnackBar) for single and all',
    (tester) async {
      final search = TextEditingController();
      addTearDown(search.dispose);
      final retried = <int>[];
      final oneGate = Completer<RepoRefreshResult?>();
      await _pumpFrame(
        tester,
        child: _frame(
          search: search,
          repoCount: 1,
          onRefreshRepo: (id) {
            retried.add(id);
            return oneGate.future;
          },
          refreshingMessage: (n) => n == 1
              ? 'Refreshing 1 repository…'
              : 'Refreshing $n repositories…',
          refreshedMessage: (n) =>
              n == 1 ? 'Refreshed 1 repository.' : 'Refreshed $n repositories.',
          refreshOfflineMessage: "Couldn't refresh: no network connection",
          refreshFailedMessage: "Couldn't refresh any repository.",
          bannerBuilder:
              (_, {required triggerRefreshAll, required triggerRefreshRepo}) =>
                  StoreRepoBanner(
                    repos: const [
                      RepoView(
                        id: 7,
                        name: 'Demo Repo',
                        url: 'https://r.example.com/p.json',
                        pluginCount: 0,
                        errorKind: 'badStatus',
                      ),
                    ],
                    onRetryAll: triggerRefreshAll,
                    onRetryRepo: triggerRefreshRepo,
                  ),
          sections: [
            KStoreSection.rows(
              title: 'Available (1)',
              itemCount: 1,
              itemBuilder: (_, _) =>
                  const SizedBox(height: 56, child: Text('Entry')),
            ),
          ],
        ),
      );
      expect(
        find.text("Couldn't load Demo Repo: file not found"),
        findsOneWidget,
      );
      await tester.tap(find.text('Try again'));
      await tester.pump();
      expect(retried, [7]);
      expect(find.text('Refreshing 1 repository…'), findsOneWidget);

      oneGate.complete(const RepoRefreshResult(7));
      await tester.pumpAndSettle();
      expect(find.text('Refreshing 1 repository…'), findsNothing);
      expect(find.text('Refreshed 1 repository.'), findsOneWidget);
    },
  );

  group('grid builder column layout', () {
    Widget gridFrame(TextEditingController search) => _frame(
      search: search,
      maxWidth: KLayout.settingsWide,
      sections: [
        KStoreSection.grid(
          title: 'Cards (6)',
          itemCount: 6,
          gridChildAspectRatio: 1.5,
          itemBuilder: (_, i) => Material(
            key: ValueKey('card-$i'),
            child: Center(child: Text('Card $i')),
          ),
        ),
      ],
    );

    testWidgets('mobile lays out 2 columns', (tester) async {
      final search = TextEditingController();
      addTearDown(search.dispose);
      await _pumpFrame(
        tester,
        size: const Size(400, 900),
        child: gridFrame(search),
      );
      final r0 = tester.getRect(find.byKey(const ValueKey('card-0')));
      final r1 = tester.getRect(find.byKey(const ValueKey('card-1')));
      final r2 = tester.getRect(find.byKey(const ValueKey('card-2')));
      expect(r1.top, closeTo(r0.top, 0.5));
      expect(r1.left, greaterThan(r0.right));
      expect(r2.top, greaterThan(r0.bottom));
      expect(r2.left, closeTo(r0.left, 0.5));
    });

    testWidgets('desktop lays out 4 columns', (tester) async {
      final search = TextEditingController();
      addTearDown(search.dispose);
      await _pumpFrame(
        tester,
        size: const Size(1400, 900),
        child: gridFrame(search),
      );
      final rects = [
        for (var i = 0; i < 5; i++)
          tester.getRect(find.byKey(ValueKey('card-$i'))),
      ];
      for (var i = 1; i < 4; i++) {
        expect(rects[i].top, closeTo(rects[0].top, 0.5));
        expect(rects[i].left, greaterThan(rects[i - 1].right));
      }
      expect(rects[4].top, greaterThan(rects[0].bottom));
      expect(rects[4].left, closeTo(rects[0].left, 0.5));
    });

    testWidgets('mobile at 200 % text lays out 1 column', (tester) async {
      final search = TextEditingController();
      addTearDown(search.dispose);
      await _pumpFrame(
        tester,
        size: const Size(400, 900),
        textScale: 2,
        child: gridFrame(search),
      );
      final r0 = tester.getRect(find.byKey(const ValueKey('card-0')));
      final r1 = tester.getRect(find.byKey(const ValueKey('card-1')));
      expect(r1.top, greaterThan(r0.bottom));
      expect(r1.left, closeTo(r0.left, 0.5));
    });

    testWidgets('desktop at 200 % text lays out 2 columns', (tester) async {
      final search = TextEditingController();
      addTearDown(search.dispose);
      await _pumpFrame(
        tester,
        size: const Size(1400, 900),
        textScale: 2,
        child: gridFrame(search),
      );
      final r0 = tester.getRect(find.byKey(const ValueKey('card-0')));
      final r1 = tester.getRect(find.byKey(const ValueKey('card-1')));
      final r2 = tester.getRect(find.byKey(const ValueKey('card-2')));
      expect(r1.top, closeTo(r0.top, 0.5));
      expect(r1.left, greaterThan(r0.right));
      expect(r2.top, greaterThan(r0.bottom));
      expect(r2.left, closeTo(r0.left, 0.5));
    });
  });

  testWidgets('all repositories offline show the no-network icon', (
    tester,
  ) async {
    RepoView repo(int id, String errorKind) => RepoView(
      id: id,
      name: 'Repo $id',
      url: 'https://r$id.example.com/p.json',
      pluginCount: 0,
      errorKind: errorKind,
    );
    await _pumpFrame(
      tester,
      child: StoreRepoBanner(
        repos: [repo(1, 'network'), repo(2, 'timeout')],
        onRetryAll: () {},
        onRetryRepo: (_) {},
      ),
    );
    expect(find.byIcon(KIcons.offlineNetwork), findsOneWidget);
    expect(find.text('No network connection'), findsOneWidget);
  });
}
