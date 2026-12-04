import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/tables.dart' show PluginRow;
import 'package:kanaru/src/online/domain/contract/declared_scripts.dart';
import 'package:kanaru/src/online/domain/contract/source_scripts.dart';
import 'package:kanaru/src/online/domain/failure/online_failure.dart';
import 'package:kanaru/src/online/state/browse/browse_key.dart';
import 'package:kanaru/src/online/state/online_browse_providers.dart';
import 'package:kanaru/src/online/state/search/online_play.dart';
import 'package:kanaru/src/online/ui/online_root/online_search_root.dart';
import 'package:kanaru/src/online/ui/online_root/online_source_root.dart';
import 'package:kanaru/src/online/ui/source/source_page.dart';
import 'package:kanaru/src/playback/state/playback_providers.dart';
import 'package:kanaru/src/plugins/state/plugin_store_providers.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import '../state/browse/browse_test_support.dart';
import 'online_ui_support.dart';
import 'source/source_page_support.dart' show BrowsePlay;

/// The row of the install the page was keyed by; a test swaps it to show a
/// new install generation.
final _scriptsProvider = NotifierProvider<_Scripts, SourceScripts>(
  _Scripts.new,
);

/// What the scripts provider answers; [initial] is read once at build.
SourceScripts _initialScripts = SourceReady(browseScripts);

class _Scripts extends Notifier<SourceScripts> {
  @override
  SourceScripts build() => _initialScripts;

  void set(SourceScripts v) => state = v;
}

final _rowProvider = NotifierProvider<_Row, AsyncValue<PluginRow?>>(_Row.new);

class _Row extends Notifier<AsyncValue<PluginRow?>> {
  @override
  AsyncValue<PluginRow?> build() => _initialRow ?? AsyncData(audius());

  void set(PluginRow row) => state = AsyncData(row);
}

/// What the row provider answers first; null is the installed Audius row.
AsyncValue<PluginRow?>? _initialRow;

Widget _root(BuildContext _) => const PageHeaderScope(
  trailing: [],
  rootTrailing: [],
  child: OnlineSourceRoot(),
);

Finder get _search => iconButton(KIcons.search);

class _Env {
  _Env(this.client, this.container);

  final FakeBrowse client;
  final ProviderContainer container;

  void scripts(SourceScripts v) =>
      container.read(_scriptsProvider.notifier).set(v);
}

Future<_Env> _pump(
  WidgetTester tester, {
  SourceScripts? scripts,
  AsyncValue<PluginRow?>? row,
  List<String> configMissing = const [],
  double width = 412,
}) async {
  final client = FakeBrowse();
  _initialScripts = scripts ?? SourceReady(browseScripts);
  _initialRow = row;
  final h = await pumpOnline(
    tester,
    location: '/online',
    width: width,
    rootBody: _root,
    configMissing: configMissing,
    pluginOverride: installedPluginProvider(sourceId)
        .overrideWith((ref) => ref.watch(_rowProvider)),
    store: {'plugins.streamingSlot': sourceId},
    history: ['Shape of You'],
    overrides: <Override>[
      onlineBrowseClientProvider.overrideWithValue(client),
      onlineSourceScriptsProvider(sourceId)
          .overrideWith((ref) => ref.watch(_scriptsProvider)),
      nowPlayingProvider.overrideWith((ref) => const Stream.empty()),
      onlinePlayActionProvider.overrideWithValue(BrowsePlay()),
    ],
  );
  return _Env(client, h.container);
}

SourceScripts _only(Iterable<String> keys) =>
    SourceReady(DeclaredScripts(sourceId, {for (final k in keys) k: '$k.js'}));

void main() {
  testWidgets('a source with home opens the source page and runs home', (
    tester,
  ) async {
    final env = await _pump(tester);
    expect(find.byType(SourcePage), findsOneWidget);
    expect(find.byType(OnlineSearchRoot), findsNothing);
    expect(env.client.homes, hasLength(1));
    expect(_search, findsOneWidget);
    env.client.homes.single.answer(homeTabs(['Hot', 'New']));
    await tester.pumpAndSettle();
    expect(find.byType(KSecondaryTabBar), findsOneWidget);
    expect(_search, findsOneWidget);
  });

  testWidgets('a search-only source keeps the search root', (tester) async {
    final env = await _pump(tester, scripts: _only(['search', 'stream']));
    expect(find.byType(OnlineSearchRoot), findsOneWidget);
    expect(find.byType(SourcePage), findsNothing);
    expect(find.text('Shape of You'), findsOneWidget);
    expect(env.client.calls, isEmpty);
  });

  testWidgets('a genre-only source keeps the search root', (tester) async {
    final env = await _pump(tester, scripts: _only(['search', 'genre']));
    expect(find.byType(OnlineSearchRoot), findsOneWidget);
    expect(find.byType(SourcePage), findsNothing);
    expect(env.client.calls, isEmpty);
  });

  testWidgets('while the scripts load there is only the bare frame', (
    tester,
  ) async {
    final env = await _pump(tester, scripts: const SourceScriptsLoading());
    expect(find.byType(OnlineSearchRoot), findsNothing);
    expect(find.byType(SourcePage), findsNothing);
    expect(find.text('Audius'), findsOneWidget);
    expect(env.client.calls, isEmpty);
    // The scripts arrive: the page takes the place, no search root between.
    env.scripts(SourceReady(browseScripts));
    await tester.pump();
    expect(find.byType(OnlineSearchRoot), findsNothing);
    expect(find.byType(SourcePage), findsOneWidget);
  });

  for (final (name, scripts) in [
    ('a locked source', const SourceLocked()),
    ('an unreadable source', const SourceUnreadable()),
  ]) {
    testWidgets('$name shows the search root as before', (tester) async {
      final env = await _pump(tester, scripts: scripts);
      expect(find.byType(OnlineSearchRoot), findsOneWidget);
      expect(find.byType(SourcePage), findsNothing);
      expect(env.client.calls, isEmpty);
    });
  }

  testWidgets('a new package generation re-keys the page and cancels the old', (
    tester,
  ) async {
    final env = await _pump(tester);
    final first = env.client.homes.single;
    expect(first.cancel.isCancelled, isFalse);
    env.container
        .read(_rowProvider.notifier)
        .set(audius().copyWith(packageSha256: 'b' * 64));
    await tester.pumpAndSettle();
    expect(first.cancel.isCancelled, isTrue);
    expect(env.client.homes, hasLength(2));
    expect(find.byType(SourcePage), findsOneWidget);
    final BrowseKey key = (
      installId: sourceId,
      installedAt: audius().installedAt,
      packageSha256: 'b' * 64,
    );
    expect(tester.widget<SourcePage>(find.byType(SourcePage)).pageKey, key);
  });

  for (final (name, row) in <(String, AsyncValue<PluginRow?>)>[
    ('gone', const AsyncData(null)),
    ('unreadable', AsyncError(Exception('read'), StackTrace.empty)),
  ]) {
    testWidgets('a home source whose row is $name shows the search root', (
      tester,
    ) async {
      final env = await _pump(tester, row: row);
      expect(find.byType(OnlineSearchRoot), findsOneWidget);
      expect(find.byType(SourcePage), findsNothing);
      expect(env.client.calls, isEmpty);
    });
  }

  testWidgets('a new generation builds the page again from scratch', (
    tester,
  ) async {
    final env = await _pump(tester);
    env.client.homes.single.answer(homeTabs(['Hot', 'New']));
    await tester.pumpAndSettle();
    final before = tester.element(find.byType(SourcePage));
    env.container
        .read(_rowProvider.notifier)
        .set(audius().copyWith(packageSha256: 'c' * 64));
    await tester.pumpAndSettle();
    expect(identical(tester.element(find.byType(SourcePage)), before), isFalse);
  });

  testWidgets('the offline view hides the search button', (tester) async {
    final env = await _pump(tester);
    env.client.homes.single.answer(failed(OnlineFailureKind.network));
    await tester.pumpAndSettle();
    expect(find.text('Không có mạng.'), findsOneWidget);
    expect(_search, findsNothing);
    expect(
      find.byWidgetPredicate(
        (w) => w is KIconButton && w.tooltip == 'Tiện ích: Audius',
      ),
      findsOneWidget,
    );
  });

  testWidgets('the server-down view hides it too', (tester) async {
    final env = await _pump(tester);
    env.client.homes.single.answer(failed(OnlineFailureKind.server));
    await tester.pumpAndSettle();
    expect(_search, findsNothing);
  });

  testWidgets('a busy source keeps the search button', (tester) async {
    final env = await _pump(tester);
    env.client.homes.single.answer(failed(OnlineFailureKind.busy));
    await tester.pumpAndSettle();
    expect(_search, findsOneWidget);
  });

  testWidgets('the button comes back after a retry succeeds', (tester) async {
    final env = await _pump(tester);
    env.client.homes.single.answer(failed(OnlineFailureKind.network));
    await tester.pumpAndSettle();
    expect(_search, findsNothing);
    await tester.tap(find.text('Thử lại'));
    await tester.pump();
    env.client.homes.last.answer(homeTabs(['Hot', 'New']));
    await tester.pumpAndSettle();
    expect(_search, findsOneWidget);
  });

  testWidgets('a missing setting runs nothing and keeps the button', (
    tester,
  ) async {
    final env = await _pump(tester, configMissing: ['API key']);
    expect(find.byType(SourcePage), findsOneWidget);
    expect(env.client.calls, isEmpty);
    expect(_search, findsOneWidget);
  });
}
