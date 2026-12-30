import 'dart:async';

import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show ValueKey;
import 'package:flutter_riverpod/flutter_riverpod.dart'
    show AsyncData, ProviderContainer, UncontrolledProviderScope;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/ai/state/store_skill_providers.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/plugins/domain/install/repo_results.dart';
import 'package:hilody/src/plugins/domain/net/address_rules.dart';
import 'package:hilody/src/plugins/state/skins/skin_ops.dart';
import 'package:hilody/src/plugins/state/skins/skin_services_provider.dart';
import 'package:hilody/src/plugins/state/skins/skin_views_provider.dart';
import 'package:hilody/src/plugins/state/store_view_models.dart';
import 'package:hilody/src/plugins/state/suggested_repos_provider.dart';
import 'package:hilody/src/screens/plugins/plugin_paths.dart';
import 'package:hilody/src/screens/plugins/repos/add_repository_dialog.dart';
import 'package:hilody/src/screens/plugins/repos/repo_suggestions.dart';
import 'package:hilody/src/screens/plugins/repos/repositories_page.dart';
import 'package:hilody/src/screens/plugins/store/store_page.dart';
import 'package:hilody/src/screens/settings/ui/settings_scaffold.dart';
import 'package:hilody/src/screens/skills/skill_paths.dart';
import 'package:hilody/src/screens/skills/store/skill_store_page.dart';
import 'package:hilody/src/screens/skins/skin_paths.dart';
import 'package:hilody/src/screens/skins/store/skin_store_page.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart'
    show
        AlertDialog,
        Brightness,
        CustomScrollView,
        Dialog,
        FilledButton,
        Locale,
        Material,
        ModalRoute,
        MaterialApp,
        RefreshIndicator,
        RefreshProgressIndicator,
        Scaffold,
        TextButton,
        TextField;

import '../../../support/icon_button_finders.dart';
import '../../../support/memory_settings_store.dart';
import '../../../support/suggested_repos.dart';
import '../../settings/ai/ai_skills_host.dart' show SkillDb;
import '../../skins/support/skin_store_fixtures.dart' show FakeSkinOps;
import '../support/plugin_fixtures.dart';

const _repos = [
  RepoView(
    id: 1,
    name: 'Nhạc Việt Plugins',
    url: 'https://nhacviet.example.org/plugins.json?token=abc',
    pluginCount: 13,
  ),
  RepoView(
    id: 2,
    name: 'Broken',
    url: 'https://broken.example.org/plugins.json',
    pluginCount: 0,
    errorKind: 'network',
  ),
];

const _path = '/settings/plugins/repositories';

StoreFixture _fixture({FakeStoreOps? ops}) =>
    StoreFixture(repos: _repos, ops: ops);

class _ThrowingDescribe extends FakeStoreOps {
  @override
  Future<RepoView?> describe(int repoId) async => throw StateError('db');
}

Future<void> _openAdd(WidgetTester tester) async {
  await tester.tap(find.byType(KFab));
  await tester.pumpAndSettle();
}

Finder get _addButton => find.widgetWithText(FilledButton, 'Add');

void main() {
  for (final (name, size) in [
    ('narrow', const Size(400, 900)),
    ('wide', const Size(1400, 900)),
  ]) {
    testWidgets('$name: rows show name, URL as entered, count or error', (
      tester,
    ) async {
      final fixture = _fixture();
      await pumpPlugins(tester, fixture, location: _path, size: size);
      expect(find.text('Repositories'), findsWidgets);
      expect(find.text('Nhạc Việt Plugins'), findsOneWidget);
      // The address is shown whole, query token included.
      expect(
        find.text('https://nhacviet.example.org/plugins.json?token=abc'),
        findsOneWidget,
      );
      expect(find.text('13 plugins'), findsOneWidget);
      expect(find.text('Last load failed: network error'), findsOneWidget);
      await tester.tap(find.text('Try again'));
      expect(fixture.ops.refreshed, [2]);
      expect(
        find.text(
          'Removing a repository keeps the plugins installed from it, '
          'but they no longer get updates.',
        ),
        findsOneWidget,
      );
    });
  }

  group('copy address', () {
    const url = 'https://nhacviet.example.org/plugins.json?token=abc';
    late List<String> copied;

    setUp(() {
      copied = [];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'Clipboard.setData') {
              copied.add((call.arguments as Map)['text'] as String);
            }
            return null;
          });
    });
    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });

    for (final (name, size) in [
      ('narrow', const Size(400, 900)),
      ('wide', const Size(1400, 900)),
    ]) {
      testWidgets('$name: long press copies the address and says so', (
        tester,
      ) async {
        await pumpPlugins(tester, _fixture(), location: _path, size: size);
        await tester.longPress(find.text('Nhạc Việt Plugins'));
        await tester.pump();
        expect(copied, [url]);
        expect(find.text('Repository address copied'), findsOneWidget);
      });
    }

    testWidgets('wide: a secondary tap copies', (tester) async {
      await pumpPlugins(
        tester,
        _fixture(),
        location: _path,
        size: const Size(1400, 900),
      );
      await tester.tap(
        find.text('Nhạc Việt Plugins'),
        buttons: kSecondaryButton,
      );
      await tester.pump();
      expect(copied, [url]);
    });

    testWidgets('a failing clipboard shows no copied message', (tester) async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'Clipboard.setData') {
              throw PlatformException(code: 'unavailable');
            }
            return null;
          });
      await pumpPlugins(tester, _fixture(), location: _path);
      await tester.longPress(find.text('Nhạc Việt Plugins'));
      await tester.pump();
      expect(tester.takeException(), isNotNull);
      expect(find.text('Could not copy'), findsOneWidget);
      expect(find.text('Repository address copied'), findsNothing);
    });

    testWidgets('a long press on the trash or Retry copies nothing', (
      tester,
    ) async {
      await pumpPlugins(tester, _fixture(), location: _path);
      await tester.longPress(byIconButton('Remove repository Broken'));
      await tester.longPress(find.text('Try again'));
      await tester.tap(
        byIconButton('Remove repository Broken'),
        buttons: kSecondaryButton,
      );
      await tester.pump();
      expect(copied, isEmpty);
      expect(find.text('Repository address copied'), findsNothing);
    });

    testWidgets('the row has a Copy address action', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpPlugins(tester, _fixture(), location: _path);
      final data = tester
          .getSemantics(find.text('Nhạc Việt Plugins'))
          .getSemanticsData();
      expect(
        data.customSemanticsActionIds!.map(
          (id) => CustomSemanticsAction.getAction(id)!.label,
        ),
        contains('Copy address'),
      );
      handle.dispose();
    });
  });

  testWidgets('the header refreshes every repository', (tester) async {
    final fixture = _fixture();
    await pumpPlugins(tester, fixture, location: _path);
    await tester.tap(byIconButton('Refresh all'));
    expect(fixture.ops.refreshAlls, 1);
  });

  group('refresh', () {
    const running = 'Refreshing 2 repositories…';
    const done = 'Refreshed 2 repositories.';
    final suggestionsUrl = suggestedReposUrlProvider.overrideWithValue(
      Uri.parse('https://lists.example.com/l.json'),
    );

    // The row spins for as long as a run lasts, so no pumpAndSettle then.
    Future<void> pull(WidgetTester tester) async {
      await tester.fling(
        find.byType(CustomScrollView),
        const Offset(0, 300),
        1000,
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
    }

    testWidgets('pull: the row shows while running, then the result', (
      tester,
    ) async {
      final gate = Completer<void>();
      final ops = FakeStoreOps()..refreshAllGate = gate.future;
      await pumpPlugins(tester, _fixture(ops: ops), location: _path);
      await pull(tester);
      expect(ops.refreshAlls, 1);
      expect(find.byType(KStoreRefreshingRow), findsOneWidget);
      expect(find.text(running), findsOneWidget);
      expect(find.byType(RefreshProgressIndicator), findsNothing);
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.byType(KStoreRefreshingRow), findsNothing);
      expect(find.text(done), findsOneWidget);
    });

    testWidgets('the button and a pull share one run', (tester) async {
      final gate = Completer<void>();
      final ops = FakeStoreOps()..refreshAllGate = gate.future;
      await pumpPlugins(tester, _fixture(ops: ops), location: _path);
      await tester.tap(byIconButton('Refresh all'));
      await tester.pump();
      await tester.tap(byIconButton('Refresh all'));
      await pull(tester);
      expect(ops.refreshAlls, 1);
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text(done), findsOneWidget);
    });

    for (final (name, errors, message) in [
      (
        'offline',
        [RepoError.network, RepoError.timeout],
        "Couldn't refresh: no network connection",
      ),
      (
        'failed',
        [RepoError.badStatus, RepoError.network],
        "Couldn't refresh any repository.",
      ),
    ]) {
      testWidgets('every repository $name: says so', (tester) async {
        final ops = FakeStoreOps()
          ..refreshAllResults = [
            for (final (i, e) in errors.indexed) RepoRefreshResult(i + 1, e),
          ];
        await pumpPlugins(tester, _fixture(ops: ops), location: _path);
        await tester.tap(byIconButton('Refresh all'));
        await tester.pumpAndSettle();
        expect(find.text(message), findsOneWidget);
      });
    }

    testWidgets('Try again runs the same flow for one repository', (
      tester,
    ) async {
      final gate = Completer<void>();
      final ops = FakeStoreOps()..refreshGate = gate.future;
      await pumpPlugins(tester, _fixture(ops: ops), location: _path);
      await tester.tap(find.text('Try again'));
      await tester.pump();
      expect(find.text('Refreshing 1 repository…'), findsOneWidget);
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text('Refreshing 1 repository…'), findsNothing);
      expect(find.text('Refreshed 1 repository.'), findsOneWidget);
    });

    testWidgets('Try again on a second row during a run is not lost', (
      tester,
    ) async {
      final gate = Completer<void>();
      final ops = FakeStoreOps()..refreshGate = gate.future;
      final fixture = StoreFixture(
        ops: ops,
        repos: const [
          RepoView(
            id: 1,
            name: 'One',
            url: 'https://one.example.org/plugins.json',
            pluginCount: 0,
            errorKind: 'network',
          ),
          RepoView(
            id: 2,
            name: 'Two',
            url: 'https://two.example.org/plugins.json',
            pluginCount: 0,
            errorKind: 'network',
          ),
        ],
      );
      await pumpPlugins(tester, fixture, location: _path);
      await tester.tap(find.text('Try again').first);
      await tester.pump();
      await tester.tap(find.text('Try again').last);
      await tester.pump();
      expect(ops.refreshed, [1, 2]);
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text('Refreshed 1 repository.'), findsOneWidget);
    });

    testWidgets('no repository: the pull and the button only load the '
        'suggestions, with no row and no message', (tester) async {
      final gate = Completer<void>();
      final ops = FakeStoreOps()..refreshAllGate = gate.future;
      await pumpPlugins(
        tester,
        StoreFixture(ops: ops, suggestions: testSuggestedRepos),
        location: _path,
        overrides: [suggestionsUrl],
      );
      await pull(tester);
      expect(ops.refreshAlls, 1);
      expect(find.byType(KStoreRefreshingRow), findsNothing);
      expect(find.byType(RepoSuggestionRow), findsNWidgets(3));
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.textContaining('Refreshed'), findsNothing);
      expect(find.textContaining("Couldn't refresh"), findsNothing);
      await tester.tap(byIconButton('Refresh all'));
      await tester.pumpAndSettle();
      expect(ops.refreshAlls, 2);
    });

    testWidgets('no repository and no suggestion address: no pull', (
      tester,
    ) async {
      final ops = FakeStoreOps();
      await pumpPlugins(
        tester,
        StoreFixture(ops: ops),
        location: _path,
        overrides: [suggestedReposUrlProvider.overrideWithValue(null)],
      );
      expect(find.byType(RefreshIndicator), findsNothing);
      await tester.tap(byIconButton('Refresh all'));
      await pull(tester);
      expect(ops.refreshAlls, 0);
    });

    testWidgets('leaving the page during a run throws nothing', (tester) async {
      final gate = Completer<void>();
      final ops = FakeStoreOps()..refreshAllGate = gate.future;
      await pumpPlugins(tester, _fixture(ops: ops), location: _path);
      await tester.tap(byIconButton('Refresh all'));
      await tester.pump();
      await tester.tap(byIconButton('Back'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(RepositoriesPage), findsNothing);
      gate.complete();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text(done), findsNothing);
    });

    testWidgets('wide: no pull, the button shows the row', (tester) async {
      final gate = Completer<void>();
      final ops = FakeStoreOps()..refreshAllGate = gate.future;
      await pumpPlugins(
        tester,
        _fixture(ops: ops),
        location: _path,
        size: const Size(1400, 900),
      );
      expect(find.byType(RefreshIndicator), findsNothing);
      await pull(tester);
      expect(ops.refreshAlls, 0);
      await tester.tap(byIconButton('Refresh all'));
      await tester.pump();
      expect(find.text(running), findsOneWidget);
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text(done), findsOneWidget);
    });
  });

  testWidgets('the add button is an icon-only FAB named Add repository', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpPlugins(tester, _fixture(), location: _path);
    expect(tester.getSize(find.byType(KFab)), const Size(56, 56));
    expect(find.bySemanticsLabel('Add repository'), findsOneWidget);
    expect(find.text('Add repository'), findsNothing);
    handle.dispose();
  });

  testWidgets('the last row stays reachable above the button', (tester) async {
    final many = [
      for (var i = 1; i <= 15; i++)
        RepoView(
          id: i,
          name: 'Repo $i',
          url: 'https://r$i.example.org/p',
          pluginCount: i,
        ),
    ];
    await pumpPlugins(
      tester,
      StoreFixture(repos: many),
      location: _path,
      size: const Size(400, 700),
    );
    await tester.drag(find.byType(KPage), const Offset(0, -4000));
    await tester.pumpAndSettle();
    final fab = tester.getRect(find.byType(KFab));
    final last = tester.getRect(find.text('Repo 15'));
    expect(last.bottom, lessThanOrEqualTo(fab.top));
  });

  testWidgets('on a wide window the button sits at the end of the column', (
    tester,
  ) async {
    await pumpPlugins(
      tester,
      _fixture(),
      location: _path,
      size: const Size(1600, 900),
    );
    final fab = tester.getRect(find.byType(KFab));
    final column = tester.getRect(find.byType(CustomScrollView));
    // Inside the centred page column, not at the window edge.
    expect(fab.right, lessThanOrEqualTo(column.right));
    expect(fab.right, greaterThan(column.right - 80));
    expect(fab.right, lessThan(1600 - 100));
  });

  group('add dialog', () {
    testWidgets('an add that throws gives the dialog back with an error', (
      tester,
    ) async {
      final ops = FakeStoreOps()..onAdd = (_) => throw StateError('boom');
      await pumpPlugins(tester, _fixture(ops: ops), location: _path);
      await _openAdd(tester);
      await tester.enterText(
        find.byType(TextField),
        'https://x.example.com/plugins.json',
      );
      await tester.pump();
      await tester.tap(_addButton);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(tester.widget<FilledButton>(_addButton).onPressed, isNotNull);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
    });

    testWidgets('a describe that throws still closes: the repository is '
        'added', (tester) async {
      final ops = _ThrowingDescribe();
      await pumpPlugins(tester, _fixture(ops: ops), location: _path);
      await _openAdd(tester);
      await tester.enterText(
        find.byType(TextField),
        'https://x.example.com/plugins.json',
      );
      await tester.pump();
      await tester.tap(_addButton);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(TextField), findsNothing);
      expect(
        find.textContaining('https://x.example.com/plugins.json'),
        findsOneWidget,
      );
    });

    testWidgets('Add is disabled while the field is empty', (tester) async {
      await pumpPlugins(tester, _fixture(), location: _path);
      await _openAdd(tester);
      expect(tester.widget<FilledButton>(_addButton).onPressed, isNull);
      expect(
        find.text(
          'The address of the repository\'s catalog. Must be https, except for '
          'machines on your home network (localhost, 192.168.x…).',
        ),
        findsOneWidget,
      );
      await tester.enterText(find.byType(TextField), 'https://a.example/p');
      await tester.pump();
      expect(tester.widget<FilledButton>(_addButton).onPressed, isNotNull);
    });

    testWidgets('an error replaces the helper line', (tester) async {
      final ops = FakeStoreOps()
        ..onAdd = (_) => const RepoAddFailed(RepoError.duplicate);
      await pumpPlugins(tester, _fixture(ops: ops), location: _path);
      await _openAdd(tester);
      await tester.enterText(find.byType(TextField), 'https://a.example/p');
      await tester.pump();
      await tester.tap(_addButton);
      await tester.pumpAndSettle();
      expect(find.text('This repository is already added'), findsOneWidget);
      expect(
        find.textContaining('The address of the plugins.json'),
        findsNothing,
      );
      // The dialog stays and keeps what was typed.
      expect(find.text('https://a.example/p'), findsOneWidget);
    });

    testWidgets('the service result maps to the six spec lines', (
      tester,
    ) async {
      final cases = <RepoAddFailed, String>{
        const RepoAddFailed(RepoError.needsHttps):
            'Public addresses need https',
        const RepoAddFailed(RepoError.invalidUrl): 'Invalid URL',
        const RepoAddFailed(RepoError.network):
            'Couldn\'t load the list: network error',
        const RepoAddFailed(RepoError.notACatalog):
            'The file is not a valid plugin list',
        const RepoAddFailed(RepoError.badStatus):
            'No plugin list found at this address',
        const RepoAddFailed(RepoError.blocked, reason: AddressProblem.userInfo): 'This address is blocked: the address must not contain a user name or password',
      };
      final ops = FakeStoreOps();
      await pumpPlugins(tester, _fixture(ops: ops), location: _path);
      await _openAdd(tester);
      await tester.enterText(find.byType(TextField), 'https://a.example/p');
      await tester.pump();
      for (final entry in cases.entries) {
        ops.onAdd = (_) => entry.key;
        await tester.tap(_addButton);
        await tester.pumpAndSettle();
        expect(find.text(entry.value), findsOneWidget, reason: entry.value);
      }
    });

    testWidgets('while loading the field and Cancel are locked', (
      tester,
    ) async {
      final gate = Completer<void>();
      final ops = FakeStoreOps()..addGate = gate.future;
      await pumpPlugins(tester, _fixture(ops: ops), location: _path);
      await _openAdd(tester);
      await tester.enterText(find.byType(TextField), 'https://a.example/p');
      await tester.pump();
      final size = tester.getSize(_addButton);
      await tester.tap(_addButton);
      await tester.pump();
      expect(tester.getSize(_addButton), size);
      expect(find.bySemanticsLabel('Loading…'), findsOneWidget);
      expect(tester.widget<TextField>(find.byType(TextField)).enabled, isFalse);
      expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, 'Cancel'))
            .onPressed,
        isNull,
      );
      gate.complete();
      await tester.pumpAndSettle();
    });

    for (final (name, close) in <(String, Future<void> Function(WidgetTester))>[
      ('Back', (t) => t.binding.handlePopRoute()),
      ('Cancel', (t) => t.tap(find.widgetWithText(TextButton, 'Cancel'))),
    ]) {
      testWidgets('$name right after Add, before the next frame, closes '
          'nothing', (tester) async {
        final gate = Completer<void>();
        final ops = FakeStoreOps()..addGate = gate.future;
        await pumpPlugins(tester, _fixture(ops: ops), location: _path);
        await _openAdd(tester);
        await tester.enterText(find.byType(TextField), 'https://a.example/p');
        await tester.pump();
        await tester.tap(_addButton);
        await close(tester);
        final route = ModalRoute.of(tester.element(find.byType(TextField)))!;
        expect(route.isCurrent, isTrue);
        gate.complete();
        await tester.pumpAndSettle();
        expect(
          find.text('Added Nhạc Việt Plugins · 6 plugins'),
          findsOneWidget,
        );
        expect(find.byType(RepositoriesPage), findsOneWidget);
      });
    }

    testWidgets('success closes and says what was added', (tester) async {
      final ops = FakeStoreOps();
      await pumpPlugins(tester, _fixture(ops: ops), location: _path);
      await _openAdd(tester);
      await tester.enterText(find.byType(TextField), 'https://a.example/p');
      await tester.pump();
      await tester.tap(_addButton);
      await tester.pumpAndSettle();
      expect(ops.added, ['https://a.example/p']);
      expect(find.text('Added Nhạc Việt Plugins · 6 plugins'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
    });

    testWidgets('a handed-over link opens the dialog prefilled', (
      tester,
    ) async {
      await pumpPlugins(tester, _fixture(), location: _path);
      unawaited(
        showAddRepositoryDialog(
          tester.element(find.byType(RepositoriesPage)),
          initialUrl: 'https://raw.example.org/plugins.json',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('https://raw.example.org/plugins.json'), findsOneWidget);
      expect(tester.widget<FilledButton>(_addButton).onPressed, isNotNull);
    });

    testWidgets('wide window keeps the add-repository card at 440 dp', (
      tester,
    ) async {
      await pumpPlugins(
        tester,
        _fixture(),
        location: _path,
        size: const Size(1300, 900),
      );
      await _openAdd(tester);
      final cardWidth = tester
          .getSize(
            find
                .descendant(
                  of: find.byType(Dialog),
                  matching: find.byType(Material),
                )
                .first,
          )
          .width;
      expect(cardWidth, KLayout.dialog);
    });
  });

  group('remove', () {
    testWidgets('asks first, then removes', (tester) async {
      final fixture = _fixture();
      await pumpPlugins(tester, fixture, location: _path);
      await tester.tap(byIconButton('Remove repository Nhạc Việt Plugins'));
      await tester.pumpAndSettle();
      expect(find.text('Remove Nhạc Việt Plugins?'), findsOneWidget);
      expect(
        find.text(
          'Everything already installed from this repository is kept, but it '
          'will no longer get updates.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(fixture.ops.removed, isEmpty);
      await tester.tap(byIconButton('Remove repository Nhạc Việt Plugins'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
      await tester.pumpAndSettle();
      expect(fixture.ops.removed, [1]);
    });

    testWidgets('a failed removal is said', (tester) async {
      final ops = FakeStoreOps()..removeResult = RepoRemoveResult.failed;
      await pumpPlugins(tester, _fixture(ops: ops), location: _path);
      await tester.tap(byIconButton('Remove repository Broken'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
      await tester.pumpAndSettle();
      expect(find.text('Couldn\'t remove Broken'), findsOneWidget);
    });
  });

  testWidgets('from the skill store: its sentence, and Back returns to it', (
    tester,
  ) async {
    final h = await pumpPlugins(
      tester,
      _fixture(),
      location: SkillPaths.repositories,
      overrides: [
        ...SkillDb().overrides,
        storeSkillItemsProvider.overrideWithValue(const AsyncData([])),
      ],
    );
    expect(
      find.textContaining('This page is shared with the plugin store and the'),
      findsOneWidget,
    );
    // Where Back goes when there is nothing under the page to pop to.
    expect(
      tester.widget<SettingsScaffold>(find.byType(SettingsScaffold)).parentPath,
      SkillPaths.home,
    );
    await tester.tap(byIconButton('Back'));
    await tester.pumpAndSettle();
    expect(
      h.router.routerDelegate.currentConfiguration.last.matchedLocation,
      SkillPaths.home,
    );
    expect(find.byType(SkillStorePage), findsOneWidget);
  });

  group('plugin and skin counts', () {
    testWidgets('row shows mixed, skins-only, and plugins-only counts', (
      tester,
    ) async {
      final fixture = StoreFixture(
        repos: const [
          RepoView(
            id: 1,
            name: 'Mixed Repo',
            url: 'https://m.example.org/p.json',
            pluginCount: 3,
            skinCount: 5,
          ),
          RepoView(
            id: 2,
            name: 'Hilody Skins',
            url: 'https://s.example.org/skins.json',
            pluginCount: 0,
            skinCount: 28,
          ),
          RepoView(
            id: 3,
            name: 'All Three',
            url: 'https://a.example.org/p.json',
            pluginCount: 3,
            skinCount: 2,
            skillCount: 4,
          ),
          RepoView(
            id: 4,
            name: 'Skills',
            url: 'https://k.example.org/skills.json',
            pluginCount: 0,
            skillCount: 4,
          ),
        ],
      );
      await pumpPlugins(tester, fixture, location: _path);
      expect(find.text('3 plugins · 5 skins'), findsOneWidget);
      expect(find.text('28 skins'), findsOneWidget);
      expect(find.text('3 plugins · 2 skins · 4 skills'), findsOneWidget);
      expect(find.text('4 skills'), findsOneWidget);
    });

    testWidgets('add dialog SnackBar shows both plugin and skin counts', (
      tester,
    ) async {
      final ops = FakeStoreOps()
        ..described = const RepoView(
          id: 9,
          name: 'Mixed Repo',
          url: 'https://m.example.org/p.json',
          pluginCount: 3,
          skinCount: 5,
        );
      await pumpPlugins(tester, _fixture(ops: ops), location: _path);
      await _openAdd(tester);
      await tester.enterText(find.byType(TextField), 'https://m.example.org/p');
      await tester.pump();
      await tester.tap(_addButton);
      await tester.pumpAndSettle();
      expect(
        find.text('Added Mixed Repo · 3 plugins · 5 skins'),
        findsOneWidget,
      );
    });
  });

  group('opened from skin store vs plugin store', () {
    for (final (store, location) in [
      ('Kho plugin', _path),
      ('the skin store', SkinPaths.repositories),
    ]) {
      testWidgets('no repository, from $store: the suggestions stand between '
          'the empty card and the last sentence', (tester) async {
        await pumpPlugins(
          tester,
          StoreFixture(suggestions: testSuggestedRepos),
          location: location,
        );
        final rows = find.byType(RepoSuggestionRow);
        expect(rows, findsNWidgets(3));
        expect(
          tester.getTopLeft(rows.first).dy,
          greaterThan(tester.getBottomLeft(find.text('No repository yet.')).dy),
        );
        expect(
          tester.getBottomLeft(rows.last).dy,
          lessThan(tester.getTopLeft(find.byIcon(KIcons.info)).dy),
        );
      });
    }

    testWidgets('with a repository in the list the suggestions stay under it', (
      tester,
    ) async {
      await pumpPlugins(
        tester,
        StoreFixture(repos: _repos, suggestions: testSuggestedRepos),
        location: _path,
      );
      expect(find.byType(RepoSuggestionRow), findsNWidgets(3));
      expect(
        tester.getTopLeft(find.text('Suggested')).dy,
        greaterThan(tester.getBottomLeft(find.text('Broken')).dy),
      );
    });

    testWidgets('with an address for suggestions, refresh works with no '
        'repository', (tester) async {
      final ops = FakeStoreOps();
      await pumpPlugins(
        tester,
        StoreFixture(ops: ops),
        location: _path,
        overrides: [
          suggestedReposUrlProvider.overrideWithValue(
            Uri.parse('https://lists.example.com/l.json'),
          ),
        ],
      );
      await tester.tap(find.byIcon(KIcons.refresh));
      await tester.pumpAndSettle();
      expect(ops.refreshAlls, 1);
    });

    testWidgets('no suggestion left: no heading', (tester) async {
      await pumpPlugins(tester, StoreFixture(), location: _path);
      expect(find.text('No repository yet.'), findsOneWidget);
      expect(find.byType(RepoSuggestions), findsNothing);
      expect(find.text('Suggested'), findsNothing);
    });

    testWidgets(
      'opened from skin store: a suggestion adds its address, the Add dialog '
      'has none, and Back returns to skin store',
      (tester) async {
        final ops = FakeStoreOps();
        await pumpPlugins(
          tester,
          StoreFixture(ops: ops, suggestions: testSuggestedRepos),
          location: SkinPaths.repositories,
          overrides: [
            skinOpsProvider.overrideWithValue(FakeSkinOps()),
            skinStoreItemsProvider.overrideWithValue(const AsyncData([])),
            installedSkinsProvider.overrideWithValue(const AsyncData([])),
            skinActivityProvider.overrideWith(
              (_) => Stream.value(const SkinActivitySnapshot()),
            ),
          ],
        );

        // Add repository dialog has no suggestion inside it.
        await _openAdd(tester);
        expect(find.byType(AlertDialog), findsOneWidget);
        expect(find.byType(TextField), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(RepoSuggestionRow),
          ),
          findsNothing,
        );
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey(hilodySkinsRepoUrl)));
        await tester.pumpAndSettle();
        expect(ops.added, [hilodySkinsRepoUrl]);
        expect(find.textContaining('Added Nhạc Việt Plugins'), findsOneWidget);

        // Back arrow returns to Cửa hàng skin.
        await tester.tap(byIconButton('Back'));
        await tester.pumpAndSettle();
        expect(find.byType(SkinStorePage), findsOneWidget);
      },
    );

    testWidgets(
      'deep-linked Repositories from skin store (canPop false) navigates Back to SkinStorePage',
      (tester) async {
        final fixture = StoreFixture(repos: const []);
        addTearDown(fixture.close);
        final container = ProviderContainer(
          overrides: [
            settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
            nativeVersionsProvider.overrideWithValue('bridge 0.1.0'),
            extensionRegistryProvider.overrideWithValue(ExtensionRegistry()),
            ...fixture.overrides,
            skinOpsProvider.overrideWithValue(FakeSkinOps()),
            skinStoreItemsProvider.overrideWithValue(const AsyncData([])),
            installedSkinsProvider.overrideWithValue(const AsyncData([])),
            skinActivityProvider.overrideWith(
              (_) => Stream.value(const SkinActivitySnapshot()),
            ),
          ],
        );
        addTearDown(container.dispose);

        final router = GoRouter(
          initialLocation: SkinPaths.repositories,
          routes: [
            GoRoute(
              path: SkinPaths.repositories,
              builder: (_, _) =>
                  const RepositoriesPage(from: RepositoriesFrom.skins),
            ),
            GoRoute(
              path: SkinPaths.store,
              builder: (_, _) => const SkinStorePage(),
            ),
            GoRoute(
              path: PluginPaths.store,
              builder: (_, _) => const StorePage(),
            ),
          ],
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp.router(
              theme: buildHilodyTheme(brightness: Brightness.light),
              locale: const Locale('en'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              builder: (_, child) => Scaffold(body: child),
              routerConfig: router,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(router.canPop(), isFalse);
        await tester.tap(byIconButton('Back'));
        await tester.pumpAndSettle();

        expect(find.byType(SkinStorePage), findsOneWidget);
        expect(find.byType(StorePage), findsNothing);
      },
    );
  });
}
