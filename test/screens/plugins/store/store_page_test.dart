import 'dart:async';

import 'package:flutter/widgets.dart' show Locale, Size, SizedBox;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/plugins/domain/install/repo_results.dart';
import 'package:hilody/src/plugins/domain/package/plugin_kind.dart';
import 'package:hilody/src/plugins/state/alerts_provider.dart';
import 'package:hilody/src/plugins/state/store_filter.dart';
import 'package:hilody/src/plugins/state/store_view_models.dart';
import 'package:hilody/src/plugins/state/suggested_repos_provider.dart';
import 'package:hilody/src/screens/plugins/plugin_paths.dart';
import 'package:hilody/src/screens/plugins/repos/repo_suggestions.dart';
import 'package:hilody/src/screens/plugins/store/store_actions.dart';
import 'package:hilody/src/screens/plugins/store/store_filter_toggles.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart'
    show CustomScrollView, RefreshIndicator, RefreshProgressIndicator;

import '../../../support/icon_button_finders.dart';
import '../support/plugin_fixtures.dart';
import '../support/run_fixtures.dart';

const _wide = Size(1400, 1000);

StoreFixture _full({int updateAllCount = 1}) => StoreFixture(
  items: [
    itemOf('upd', StoreItemState.updateAvailable, name: 'Updatable'),
    itemOf('have', StoreItemState.installed, name: 'Installed one'),
    itemOf('new', StoreItemState.notInstalled, name: 'Fresh'),
    itemOf('future', StoreItemState.needsNewerApp, name: 'Future'),
  ],
  live: [
    liveRow('id-upd', name: 'Updatable'),
    liveRow('id-have', name: 'Installed one'),
  ],
  repos: const [
    RepoView(
      id: 1,
      name: 'Kho',
      url: 'https://r.example.com/p.json',
      pluginCount: 4,
    ),
  ],
  updateAllCount: updateAllCount,
);

double _top(WidgetTester tester, String text) =>
    tester.getTopLeft(find.text(text)).dy;

void main() {
  test('the Free limit sentence in Vietnamese, with the number', () {
    expect(
      lookupAppLocalizations(const Locale('vi')).pluginsFreeStreamingLimit(2),
      'Bản Free cài được 2 plugin nguồn nhạc. '
      'Gỡ một plugin để cài plugin này.',
    );
  });

  for (final (name, size) in [
    ('narrow', const Size(400, 1000)),
    ('wide', _wide),
  ]) {
    group(name, () {
      testWidgets('blocks run Updates, Installed, Not installed', (
        tester,
      ) async {
        await pumpPlugins(tester, _full(), size: size);
        expect(find.text('Updates (1)'), findsOneWidget);
        expect(find.text('Installed (1)'), findsOneWidget);
        expect(find.text('Not installed (1)'), findsOneWidget);
        expect(
          _top(tester, 'Updates (1)'),
          lessThan(_top(tester, 'Installed (1)')),
        );
        expect(
          _top(tester, 'Installed (1)'),
          lessThan(_top(tester, 'Not installed (1)')),
        );
        // An updatable plugin is listed once, under Updates.
        expect(find.text('Updatable'), findsOneWidget);
        expect(find.text('Installed one'), findsOneWidget);
        expect(find.text('Fresh'), findsOneWidget);
        // An entry that needs a newer app has no row, only the footer count.
        expect(find.text('Future'), findsNothing);
        expect(find.text('1 plugin needs a newer Hilody'), findsOneWidget);
        expect(
          find.text(
            'Plugins run in a sandbox and can only connect to the '
            'addresses declared when installed. Music and covers may load '
            'from other servers those addresses redirect to.',
          ),
          findsOneWidget,
        );
      });

      testWidgets('an empty block is left out', (tester) async {
        await pumpPlugins(
          tester,
          StoreFixture(
            items: [itemOf('new', StoreItemState.notInstalled)],
            repos: const [
              RepoView(id: 1, name: 'Kho', url: 'u', pluginCount: 1),
            ],
          ),
          size: size,
        );
        expect(find.textContaining('Updates ('), findsNothing);
        expect(find.textContaining('Installed ('), findsNothing);
        expect(find.text('Not installed (1)'), findsOneWidget);
      });
    });
  }

  testWidgets('update rows: one button, Review when hosts are new', (
    tester,
  ) async {
    final fixture = StoreFixture(
      items: [
        itemOf('a', StoreItemState.updateAvailable, name: 'Alpha'),
        itemOf('b', StoreItemState.updateAvailable, name: 'Beta'),
      ],
      live: [
        liveRow('id-a', name: 'Alpha'),
        liveRow('id-b', name: 'Beta'),
      ],
      repos: const [RepoView(id: 1, name: 'Kho', url: 'u', pluginCount: 2)],
      reviewIds: ['id-b'],
      updateAllCount: 1,
    );
    await pumpPlugins(tester, fixture);
    expect(find.bySemanticsLabel('Update Alpha'), findsOneWidget);
    expect(find.bySemanticsLabel('Review the update of Beta'), findsOneWidget);
    // Icon buttons only: no text button on an update row.
    expect(find.text('Update'), findsNothing);
    expect(find.text('Review'), findsNothing);
    // The title button counts what "update all" installs, not Review ones.
    expect(find.text('Update all (1)'), findsOneWidget);
  });

  testWidgets('no update-all button when every update needs review', (
    tester,
  ) async {
    final fixture = StoreFixture(
      items: [itemOf('b', StoreItemState.updateAvailable, name: 'Beta')],
      live: [liveRow('id-b', name: 'Beta')],
      repos: const [RepoView(id: 1, name: 'Kho', url: 'u', pluginCount: 1)],
      reviewIds: ['id-b'],
    );
    await pumpPlugins(tester, fixture);
    expect(find.textContaining('Update all'), findsNothing);
  });

  testWidgets('a row button runs the flow behind it', (tester) async {
    final calls = <String>[];
    final h = await pumpPlugins(
      tester,
      _full(),
      overrides: [
        storeActionsProvider.overrideWithValue(
          StoreActions(
            onOpenPlugin: (_, row) => calls.add('open ${row.name}'),
            onInstall: (_, row) => calls.add('install ${row.name}'),
            onUpdate: (_, row) => calls.add('update ${row.name}'),
            onRemove: (_, row) => calls.add('remove ${row.name}'),
            onUpdateAll: (_) => calls.add('all'),
          ),
        ),
      ],
    );
    expect(h.container, isNotNull);
    await tester.tap(find.text('Update all (1)'));
    await tester.tap(find.bySemanticsLabel('Update Updatable'));
    await tester.tap(byIconButton('Install Fresh'));
    await tester.tap(byIconButton('Remove Installed one'));
    await tester.tap(find.text('Installed one'));
    expect(calls, [
      'all',
      'update Updatable',
      'install Fresh',
      'remove Installed one',
      'open Installed one',
    ]);
  });

  testWidgets(
    'a streaming plugin past the Free limit says why instead of installing',
    (tester) async {
      var installs = 0;
      await pumpPlugins(
        tester,
        StoreFixture(
          items: [
            itemOf(
              'two',
              StoreItemState.locked,
              name: 'Second',
              kind: PluginKind.streaming,
            ),
          ],
          repos: const [RepoView(id: 1, name: 'Kho', url: 'u', pluginCount: 1)],
        ),
        overrides: [
          storeActionsProvider.overrideWithValue(
            StoreActions(onInstall: (_, _) => installs++),
          ),
        ],
      );
      await tester.tap(byIconButton('Install Second'));
      await tester.pump();
      expect(
        find.text(
          'The Free edition installs 2 music source plugins. '
          'Remove one to install this.',
        ),
        findsOneWidget,
      );
      expect(installs, 0);
    },
  );

  testWidgets('an alerted plugin shows only the dot, no status text', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpPlugins(
      tester,
      StoreFixture(
        items: [itemOf('have', StoreItemState.installed, name: 'Broken')],
        live: [liveRow('id-have', name: 'Broken')],
        repos: const [RepoView(id: 1, name: 'Kho', url: 'u', pluginCount: 1)],
        alerts: {
          'id-have': {
            PluginAlert.proRequired,
            PluginAlert.missingRequiredConfig,
          },
        },
      ),
    );
    expect(find.bySemanticsLabel(RegExp('Has a problem')), findsOneWidget);
    expect(find.text('Needs Hilody Pro'), findsNothing);
    expect(find.text('Reinstall from file'), findsNothing);
    handle.dispose();
  });

  testWidgets('a plugin installed from a file is listed as installed', (
    tester,
  ) async {
    await pumpPlugins(
      tester,
      StoreFixture(
        live: [liveRow('file-1', name: 'From file', origin: 'file')],
        repos: const [],
      ),
    );
    expect(find.text('Installed (1)'), findsOneWidget);
    expect(find.text('From file'), findsOneWidget);
    // Nothing from a repository, but this plugin: no guide card in its place
    // of the search; the guide card stands where Not installed would be.
    expect(find.text('No repository yet'), findsOneWidget);
  });

  group('kind from the route', () {
    testWidgets('?kind=translate fills the search with its tag, Lọc empty', (
      tester,
    ) async {
      final fixture = StoreFixture(
        items: [
          itemOf('l', StoreItemState.notInstalled, name: 'Lyr'),
          itemOf(
            't',
            StoreItemState.notInstalled,
            name: 'Trans',
            kind: PluginKind.translate,
          ),
        ],
        repos: const [RepoView(id: 1, name: 'Kho', url: 'u', pluginCount: 2)],
      );
      final h = await pumpPlugins(
        tester,
        fixture,
        location: '/settings/plugins?kind=translate',
      );
      expect(find.text('Trans'), findsOneWidget);
      expect(find.text('Lyr'), findsNothing);
      expect(
        tester.widget<KFilterField>(find.byType(KFilterField)).controller.text,
        '#translate ',
      );
      expect(h.container.read(storeFilterProvider).kinds, isEmpty);
      final badge = tester.widget<KIconButton>(byIconButton('Filter'));
      expect(badge.badgeDot, isFalse);
      expect(badge.selected, isFalse);
    });

    testWidgets('?kind=seekbar is ignored like any unknown kind', (
      tester,
    ) async {
      final fixture = StoreFixture(
        items: [itemOf('l', StoreItemState.notInstalled, name: 'Lyr')],
        repos: const [RepoView(id: 1, name: 'Kho', url: 'u', pluginCount: 1)],
      );
      final h = await pumpPlugins(
        tester,
        fixture,
        location: PluginPaths.storeForKind('seekbar'),
      );
      expect(find.text('Lyr'), findsOneWidget);
      expect(
        tester.widget<KFilterField>(find.byType(KFilterField)).controller.text,
        isEmpty,
      );
      expect(h.container.read(storeFilterProvider).isEmpty, isTrue);
      expect(
        tester.widget<KIconButton>(byIconButton('Filter')).badgeDot,
        isFalse,
      );
    });

    testWidgets('another ?kind= on the open store updates the search', (
      tester,
    ) async {
      final fixture = StoreFixture(
        items: [
          itemOf('l', StoreItemState.notInstalled, name: 'Lyr'),
          itemOf(
            't',
            StoreItemState.notInstalled,
            name: 'Trans',
            kind: PluginKind.translate,
          ),
        ],
        repos: const [RepoView(id: 1, name: 'Kho', url: 'u', pluginCount: 2)],
      );
      final h = await pumpPlugins(
        tester,
        fixture,
        location: '/settings/plugins?kind=translate',
      );
      expect(find.text('Lyr'), findsNothing);
      h.router.go('/settings/plugins?kind=lyrics');
      await tester.pumpAndSettle();
      expect(
        tester.widget<KFilterField>(find.byType(KFilterField)).controller.text,
        '#lyric ',
      );
      expect(find.text('Lyr'), findsOneWidget);
      expect(find.text('Trans'), findsNothing);
      expect(h.container.read(storeFilterProvider).query, '#lyric ');
    });

    testWidgets('an unknown kind or none leaves the search empty', (
      tester,
    ) async {
      final fixture = StoreFixture(
        items: [itemOf('l', StoreItemState.notInstalled, name: 'Lyr')],
        repos: const [RepoView(id: 1, name: 'Kho', url: 'u', pluginCount: 1)],
      );
      final h = await pumpPlugins(
        tester,
        fixture,
        location: '/settings/plugins?kind=skill',
      );
      expect(h.container.read(storeFilterProvider).isEmpty, isTrue);
      expect(find.text('Lyr'), findsOneWidget);
    });
  });

  testWidgets('opening the store refreshes and retries once', (tester) async {
    final fixture = _full();
    await pumpPlugins(tester, fixture);
    expect(fixture.ops.opens, 1);
  });

  group('search and no match', () {
    testWidgets('typing filters; Clear filters resets search and kinds', (
      tester,
    ) async {
      final fixture = _full();
      final h = await pumpPlugins(tester, fixture);
      await tester.enterText(find.byType(KFilterField), 'zzz');
      await tester.pump();
      expect(find.text('No matching plugins.'), findsOneWidget);
      h.container
          .read(storeFilterProvider.notifier)
          .set(
            h.container
                .read(storeFilterProvider)
                .copyWith(kinds: {PluginKind.streaming}),
          );
      await tester.pump();
      await tester.tap(find.text('Clear filters'));
      await tester.pump();
      expect(h.container.read(storeFilterProvider).isEmpty, isTrue);
      expect(find.text('Fresh'), findsOneWidget);
      // The field is emptied too.
      expect(
        tester.widget<KFilterField>(find.byType(KFilterField)).controller.text,
        isEmpty,
      );
    });
  });

  group('search tags', () {
    testWidgets(
      '#tag filters, leaves the Lọc badge alone, clears with the text',
      (tester) async {
        final fixture = StoreFixture(
          items: [
            itemOf('a', StoreItemState.notInstalled, name: 'Lyric one'),
            itemOf(
              'b',
              StoreItemState.notInstalled,
              name: 'Stream one',
              kind: PluginKind.streaming,
            ),
          ],
          live: const [],
          repos: const [RepoView(id: 1, name: 'Kho', url: 'u', pluginCount: 2)],
        );
        final h = await pumpPlugins(tester, fixture);
        await tester.enterText(find.byType(KFilterField), '#ly');
        await tester.pump();
        expect(find.text('Lyric one'), findsOneWidget);
        expect(find.text('Stream one'), findsOneWidget, reason: 'partial tag');

        await tester.enterText(find.byType(KFilterField), '#streaming');
        await tester.pump();
        expect(find.text('Lyric one'), findsNothing);
        expect(find.text('Stream one'), findsOneWidget);
        expect(h.container.read(storeFilterProvider).kinds, isEmpty);
        expect(
          h.container.read(storeFilterProvider).differsFromDefault,
          isFalse,
        );

        await tester.enterText(find.byType(KFilterField), '#lyric #music');
        await tester.pump();
        expect(find.text('Lyric one'), findsOneWidget);
        expect(find.text('Stream one'), findsOneWidget);

        await tester.enterText(find.byType(KFilterField), '');
        await tester.pump();
        expect(find.text('Lyric one'), findsOneWidget);
      },
    );
  });

  group('no repository', () {
    for (final (what, live) in [
      ('nothing installed', const <PluginRow>[]),
      ('a plugin from a file', [liveRow('f', name: 'Mine', origin: 'file')]),
    ]) {
      testWidgets('$what: only the plugin suggestion, under the card', (
        tester,
      ) async {
        await pumpPlugins(
          tester,
          StoreFixture(
            live: live,
            items: [
              if (live.isNotEmpty)
                itemOf('f', StoreItemState.installed, name: 'Mine'),
            ],
            suggestions: builtInSuggestedRepos,
          ),
        );
        expect(find.byType(RepoSuggestionRow), findsOneWidget);
        expect(find.text('Hilody Plugins'), findsOneWidget);
        expect(
          tester.getTopLeft(find.byType(RepoSuggestionRow)).dy,
          greaterThan(tester.getBottomLeft(find.text('Add repository')).dy),
        );
      });
    }

    testWidgets('nothing at all: only the guide card, no search', (
      tester,
    ) async {
      var files = 0;
      await pumpPlugins(
        tester,
        StoreFixture(),
        overrides: [
          storeActionsProvider.overrideWithValue(
            StoreActions(onInstallFromFile: (_) => files++),
          ),
        ],
      );
      expect(find.text('No repository yet'), findsOneWidget);
      expect(find.byType(KFilterField), findsNothing);
      expect(find.text('Add repository'), findsOneWidget);
      await tester.tap(find.text('Install from file…'));
      expect(files, 1);
      // Lọc stays tappable on an empty store.
      expect(
        tester.widget<KIconButton>(byIconButton('Filter')).onPressed,
        isNotNull,
      );
    });
  });

  group('bands', () {
    testWidgets('one failed repository: its name, why, retry', (tester) async {
      final fixture = StoreFixture(
        items: [itemOf('new', StoreItemState.notInstalled)],
        repos: const [
          RepoView(id: 1, name: 'Good', url: 'a', pluginCount: 1),
          RepoView(
            id: 2,
            name: 'Nhạc Việt',
            url: 'b',
            pluginCount: 0,
            errorKind: 'badStatus',
          ),
        ],
      );
      await pumpPlugins(tester, fixture);
      expect(
        find.text('Couldn\'t load Nhạc Việt: file not found'),
        findsOneWidget,
      );
      await tester.tap(find.text('Try again'));
      expect(fixture.ops.refreshed, [2]);
    });

    testWidgets(
      'two or more repositories all failing for the network: offline',
      (tester) async {
        final fixture = StoreFixture(
          items: [itemOf('new', StoreItemState.notInstalled)],
          repos: const [
            RepoView(
              id: 1,
              name: 'A',
              url: 'a',
              pluginCount: 1,
              errorKind: 'network',
            ),
            RepoView(
              id: 2,
              name: 'B',
              url: 'b',
              pluginCount: 1,
              errorKind: 'timeout',
            ),
          ],
        );
        await pumpPlugins(tester, fixture);
        expect(find.text('No network connection'), findsOneWidget);
        await tester.tap(find.text('Try again'));
        expect(fixture.ops.refreshAlls, 1);
      },
    );

    testWidgets(
      'a single repository failing for the network keeps its own band',
      (tester) async {
        final fixture = StoreFixture(
          items: [itemOf('new', StoreItemState.notInstalled)],
          repos: const [
            RepoView(
              id: 1,
              name: 'Solo',
              url: 'a',
              pluginCount: 1,
              errorKind: 'network',
            ),
          ],
        );
        await pumpPlugins(tester, fixture);
        expect(find.text('No network connection'), findsNothing);
        expect(find.textContaining('Couldn\'t load Solo'), findsOneWidget);
        await tester.tap(find.text('Try again'));
        expect(fixture.ops.refreshed, [1]);
      },
    );

    testWidgets('no band when every repository loaded', (tester) async {
      await pumpPlugins(tester, _full());
      expect(find.text('Try again'), findsNothing);
    });
  });

  testWidgets('header and search stay while the list scrolls', (tester) async {
    final items = [
      for (var i = 0; i < 40; i++)
        itemOf('n$i', StoreItemState.notInstalled, name: 'Plugin $i'),
    ];
    await pumpPlugins(
      tester,
      StoreFixture(
        items: items,
        repos: const [RepoView(id: 1, name: 'Kho', url: 'u', pluginCount: 40)],
      ),
    );
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -3000));
    await tester.pump();
    expect(find.text('Plugin store'), findsOneWidget);
    expect(find.byType(KFilterField), findsOneWidget);
    expect(find.text('Not installed (40)'), findsNothing);
  });

  testWidgets('200 % text keeps every row action reachable', (tester) async {
    await pumpPlugins(tester, _full(), textScale: 2);
    expect(tester.takeException(), isNull);
    expect(find.text('Update all (1)'), findsOneWidget);
    expect(byIconButton('Remove Installed one'), findsOneWidget);
  });

  group('the log entry of the ⋮ menu', () {
    Future<FakeFileManager> openMenu(
      WidgetTester tester,
      Size size, {
      bool canReveal = true,
    }) async {
      final files = FakeFileManager(canReveal: canReveal);
      await pumpPlugins(
        tester,
        _full(),
        size: size,
        overrides: RunState(files: files).overrides,
      );
      await tester.tap(byIconButton('More options'));
      await tester.pumpAndSettle();
      return files;
    }

    testWidgets('desktop: "Open log folder" shows the folder', (tester) async {
      final files = await openMenu(tester, _wide);
      expect(find.text('Share plugin logs…'), findsNothing);
      expect(find.text('Coming soon'), findsNothing);
      await tester.tap(find.text('Open log folder'));
      await tester.pumpAndSettle();
      expect(files.revealed, ['/data/plugin-logs']);
    });

    testWidgets('desktop: a folder that cannot be opened says so', (
      tester,
    ) async {
      final files = await openMenu(tester, _wide);
      files.fails = true;
      await tester.tap(find.text('Open log folder'));
      await tester.pumpAndSettle();
      expect(find.text('Couldn’t open the log folder'), findsOneWidget);
    });

    testWidgets('a narrow window still opens the log folder', (tester) async {
      final files = await openMenu(tester, const Size(400, 1000));
      await tester.tap(find.text('Open log folder'));
      await tester.pumpAndSettle();
      expect(files.revealed, ['/data/plugin-logs']);
    });

    testWidgets('a wide window without a file manager offers no folder', (
      tester,
    ) async {
      await openMenu(tester, _wide, canReveal: false);
      expect(find.text('Open log folder'), findsNothing);
      expect(find.text('Share plugin logs…'), findsOneWidget);
    });

    testWidgets('phone: sharing is dimmed "Coming soon" and does nothing', (
      tester,
    ) async {
      final files = await openMenu(
        tester,
        const Size(400, 1000),
        canReveal: false,
      );
      expect(find.text('Open log folder'), findsNothing);
      // The only dimmed row of the menu is the share entry.
      expect(find.text('Coming soon'), findsOneWidget);
      await tester.tap(find.text('Share plugin logs…'));
      await tester.pumpAndSettle();
      expect(files.revealed, isEmpty);
      expect(find.text('Share plugin logs…'), findsOneWidget, reason: 'open');
    });
  });

  group('pull to refresh', () {
    testWidgets(
      'mobile pull calls refreshAll once and shows refreshing row then SnackBar',
      (tester) async {
        final gate = Completer<void>();
        final ops = FakeStoreOps()..refreshAllGate = gate.future;
        final fixture = StoreFixture(
          items: [itemOf('new', StoreItemState.notInstalled, name: 'Fresh')],
          repos: const [
            RepoView(id: 1, name: 'Kho A', url: 'a', pluginCount: 1),
            RepoView(id: 2, name: 'Kho B', url: 'b', pluginCount: 0),
          ],
          ops: ops,
        );
        await pumpPlugins(tester, fixture, size: const Size(400, 900));
        expect(find.byType(RefreshIndicator), findsOneWidget);

        await tester.fling(
          find.byType(CustomScrollView),
          const Offset(0, 300),
          1000,
        );
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
        expect(ops.refreshAlls, 1);
        expect(find.text('Refreshing 2 repositories…'), findsOneWidget);
        expect(find.byType(RefreshProgressIndicator), findsNothing);

        gate.complete();
        await tester.pumpAndSettle();
        expect(find.text('Refreshing 2 repositories…'), findsNothing);
        expect(find.text('Refreshed 2 repositories.'), findsOneWidget);
        expect(ops.refreshAlls, 1);
      },
    );

    Future<void> pullWith(
      WidgetTester tester,
      List<RepoRefreshResult> results,
    ) async {
      final ops = FakeStoreOps()..refreshAllResults = results;
      final fixture = StoreFixture(
        items: [itemOf('new', StoreItemState.notInstalled, name: 'Fresh')],
        repos: const [
          RepoView(id: 1, name: 'Kho A', url: 'a', pluginCount: 1),
          RepoView(id: 2, name: 'Kho B', url: 'b', pluginCount: 0),
        ],
        ops: ops,
      );
      await pumpPlugins(tester, fixture, size: const Size(400, 900));
      await tester.fling(
        find.byType(CustomScrollView),
        const Offset(0, 300),
        1000,
      );
      await tester.pumpAndSettle();
    }

    testWidgets(
      'pull SnackBar counts only succeeded repos on partial failure',
      (tester) async {
        await pullWith(tester, const [
          RepoRefreshResult(1),
          RepoRefreshResult(2, RepoError.badStatus),
        ]);
        expect(find.text('Refreshed 1 repository.'), findsOneWidget);
      },
    );

    testWidgets('pull SnackBar reports offline when every repo fails network', (
      tester,
    ) async {
      await pullWith(tester, const [
        RepoRefreshResult(1, RepoError.network),
        RepoRefreshResult(2, RepoError.timeout),
      ]);
      expect(
        find.text("Couldn't refresh: no network connection"),
        findsOneWidget,
      );
    });

    testWidgets(
      'pull SnackBar reports generic failure when every repo fails non-offline',
      (tester) async {
        await pullWith(tester, const [
          RepoRefreshResult(1, RepoError.badStatus),
          RepoRefreshResult(2, RepoError.notACatalog),
        ]);
        expect(find.text("Couldn't refresh any repository."), findsOneWidget);
      },
    );

    testWidgets(
      'banner Retry runs through frame refresh flow (row + SnackBar)',
      (tester) async {
        final gate = Completer<void>();
        final ops = FakeStoreOps()
          ..refreshAllGate = gate.future
          ..refreshAllResults = const [
            RepoRefreshResult(1),
            RepoRefreshResult(2),
          ];
        final fixture = StoreFixture(
          items: [itemOf('new', StoreItemState.notInstalled, name: 'Fresh')],
          repos: const [
            RepoView(
              id: 1,
              name: 'A',
              url: 'a',
              pluginCount: 1,
              errorKind: 'network',
            ),
            RepoView(
              id: 2,
              name: 'B',
              url: 'b',
              pluginCount: 1,
              errorKind: 'timeout',
            ),
          ],
          ops: ops,
        );
        await pumpPlugins(tester, fixture, size: const Size(400, 900));
        await tester.tap(find.text('Try again'));
        await tester.pump();
        expect(ops.refreshAlls, 1);
        expect(find.text('Refreshing 2 repositories…'), findsOneWidget);

        gate.complete();
        await tester.pumpAndSettle();
        expect(find.text('Refreshing 2 repositories…'), findsNothing);
        expect(find.text('Refreshed 2 repositories.'), findsOneWidget);
      },
    );

    testWidgets(
      'single-repo banner Retry runs through frame refresh flow (row + SnackBar)',
      (tester) async {
        final gate = Completer<void>();
        final ops = FakeStoreOps()..refreshGate = gate.future;
        final fixture = StoreFixture(
          items: [itemOf('new', StoreItemState.notInstalled, name: 'Fresh')],
          repos: const [
            RepoView(id: 1, name: 'Good', url: 'a', pluginCount: 1),
            RepoView(
              id: 2,
              name: 'Broken',
              url: 'b',
              pluginCount: 0,
              errorKind: 'badStatus',
            ),
          ],
          ops: ops,
        );
        await pumpPlugins(tester, fixture, size: const Size(400, 900));
        await tester.tap(find.text('Try again'));
        await tester.pump();
        expect(ops.refreshed, [2]);
        expect(find.text('Refreshing 1 repository…'), findsOneWidget);

        gate.complete();
        await tester.pumpAndSettle();
        expect(find.text('Refreshing 1 repository…'), findsNothing);
        expect(find.text('Refreshed 1 repository.'), findsOneWidget);
      },
    );

    testWidgets('desktop omits pull to refresh and bare store disables it', (
      tester,
    ) async {
      await pumpPlugins(tester, _full(), size: _wide);
      expect(find.byType(RefreshIndicator), findsNothing);

      // A second container under the same scope would never get the frames
      // that dispose its providers: unmount the first tree.
      await tester.pumpWidget(const SizedBox.shrink());
      await pumpPlugins(tester, StoreFixture(), size: const Size(400, 900));
      expect(find.byType(RefreshIndicator), findsNothing);
    });

    test('Vietnamese refresh strings match mockup copy', () {
      final vi = lookupAppLocalizations(const Locale('vi'));
      expect(vi.pluginsRefreshingRepos(2), 'Đang làm mới 2 repository…');
      expect(vi.pluginsRefreshedRepos(2), 'Đã làm mới 2 repository.');
      expect(
        vi.pluginsRefreshOffline,
        'Không làm mới được: không có kết nối mạng',
      );
      expect(vi.pluginsRefreshFailed, 'Không làm mới được repository nào.');
    });
  });

  group('skins-only repository isolation (C4)', () {
    testWidgets(
      'a skins-only repo keeps Kho plugin bare and shows no error band',
      (tester) async {
        final fixture = StoreFixture(
          repos: const [
            RepoView(
              id: 1,
              name: 'Hilody Skins',
              url: 'https://raw.githubusercontent.com/hilody/hilody-skins/main/skins.json',
              pluginCount: 0,
              skinCount: 28,
              errorKind: 'network',
            ),
          ],
        );
        await pumpPlugins(tester, fixture);
        expect(find.text('No repository with plugins yet'), findsOneWidget);
        expect(find.byType(KFilterField), findsNothing);
        expect(find.textContaining('Hilody Skins'), findsNothing);
        expect(find.text('Try again'), findsNothing);
      },
    );
  });
}
