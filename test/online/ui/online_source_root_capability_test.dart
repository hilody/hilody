import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/tables.dart' show PluginRow;
import 'package:hilody/src/online/domain/contract/source_scripts.dart';
import 'package:hilody/src/online/state/browse/browse_key.dart';
import 'package:hilody/src/online/ui/online_root/online_search_root.dart';
import 'package:hilody/src/online/ui/source/source_page.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../state/browse/browse_test_support.dart';
import 'online_ui_support.dart';

import 'online_source_root_support.dart';

void main() {
  testWidgets('a source with home opens the source page and runs home', (
    tester,
  ) async {
    final env = await pumpRoot(tester);
    expect(find.byType(SourcePage), findsOneWidget);
    expect(find.byType(OnlineSearchRoot), findsNothing);
    expect(env.client.homes, hasLength(1));
    expect(searchButton, findsOneWidget);
    env.client.homes.single.answer(homeTabs(['Hot', 'New']));
    await tester.pumpAndSettle();
    expect(find.byType(KSecondaryTabBar), findsOneWidget);
    expect(searchButton, findsOneWidget);
  });

  testWidgets('a search-only source keeps the search root', (tester) async {
    final env = await pumpRoot(
      tester,
      scripts: onlyScripts(['music.search', 'music.stream']),
    );
    expect(find.byType(OnlineSearchRoot), findsOneWidget);
    expect(find.byType(SourcePage), findsNothing);
    expect(find.text('Shape of You'), findsOneWidget);
    expect(env.client.calls, isEmpty);
  });

  testWidgets('a genre-only source keeps the search root', (tester) async {
    final env = await pumpRoot(
      tester,
      scripts: onlyScripts(['music.search', 'music.genre']),
    );
    expect(find.byType(OnlineSearchRoot), findsOneWidget);
    expect(find.byType(SourcePage), findsNothing);
    expect(env.client.calls, isEmpty);
  });

  testWidgets('while the scripts load there is only the bare frame', (
    tester,
  ) async {
    final env = await pumpRoot(tester, scripts: const SourceScriptsLoading());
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
      final env = await pumpRoot(tester, scripts: scripts);
      expect(find.byType(OnlineSearchRoot), findsOneWidget);
      expect(find.byType(SourcePage), findsNothing);
      expect(env.client.calls, isEmpty);
    });
  }

  testWidgets('a new package generation re-keys the page and cancels the old', (
    tester,
  ) async {
    final env = await pumpRoot(tester);
    final first = env.client.homes.single;
    expect(first.cancel.isCancelled, isFalse);
    env.container
        .read(rootRowProvider.notifier)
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
      final env = await pumpRoot(tester, row: row);
      expect(find.byType(OnlineSearchRoot), findsOneWidget);
      expect(find.byType(SourcePage), findsNothing);
      expect(env.client.calls, isEmpty);
    });
  }

  testWidgets('a new generation builds the page again from scratch', (
    tester,
  ) async {
    final env = await pumpRoot(tester);
    env.client.homes.single.answer(homeTabs(['Hot', 'New']));
    await tester.pumpAndSettle();
    final before = tester.element(find.byType(SourcePage));
    env.container
        .read(rootRowProvider.notifier)
        .set(audius().copyWith(packageSha256: 'c' * 64));
    await tester.pumpAndSettle();
    expect(identical(tester.element(find.byType(SourcePage)), before), isFalse);
  });
}
