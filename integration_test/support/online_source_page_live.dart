import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/queue_store.dart';
import 'package:kanaru/src/database/state/database_providers.dart';
import 'package:kanaru/src/foundation/result.dart';
import 'package:kanaru/src/plugins/domain/catalog/repo_url.dart';
import 'package:kanaru/src/plugins/domain/install/install_result.dart';
import 'package:kanaru/src/plugins/domain/install/repo_results.dart';
import 'package:kanaru/src/plugins/state/plugin_actions_provider.dart';
import 'package:kanaru/src/plugins/state/plugin_services_provider.dart';
import 'package:kanaru/src/plugins/state/plugin_store_providers.dart';
import 'package:kanaru/src/router/state/router_provider.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';
import 'online_source_page_shots.dart';

const _servedRepository = 'http://localhost:8765/plugins.json';

/// Adds the served plugins repository and installs Audius through the same
/// calls as the plugin store's Cài button; returns the install id.
Future<String> _installAudius(ProviderContainer c) async {
  final services = c.read(pluginServicesProvider);
  final int repoId;
  switch (await services.repos.add(_servedRepository)) {
    case RepoAdded(repoId: final id):
      repoId = id;
    case RepoAddFailed(error: RepoError.duplicate):
      final row = await c
          .read(pluginRepoRowsProvider)
          .byUrl(canonicalRepoUrl(_servedRepository)!);
      repoId = row!.id;
    case RepoAddFailed(:final error):
      throw TestFailure(
        'repository $_servedRepository refused ($error); is '
        '`python3 -m http.server 8765` running in the plugins clone?',
      );
  }
  final prepared = await services.held.prepareFromRepo(repoId, 'audius').result;
  final held = switch (prepared) {
    Ok(:final value) => value,
    Err(:final error) => throw TestFailure('Audius package not ready: $error'),
  };
  final done = await c
      .read(pluginActionsProvider)
      .installer
      .install(held.token);
  if (done is! Installed) {
    throw TestFailure('Audius install ended as ${done.runtimeType}');
  }
  return held.installId;
}

/// The real app, the real Audius plugin and network (Linux only): the source
/// page opens with its one "Khám phá" page (no tab bar), shows rows, and a
/// tap on the first row queues tracks.
Future<void> liveSourcePage(WidgetTester tester) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = desktopShell.size;
  addTearDown(tester.view.reset);
  final app = await startKanaru(tester);
  final c = app.container;
  await _installAudius(c);
  final db = c.read(appDatabaseProvider);
  c.read(routerProvider).go('/online');
  await app.pumpUntil(
    () => songRows.evaluate().isNotEmpty,
    what: 'the Audius source page showing rows',
    timeout: const Duration(seconds: 90),
  );
  expect(find.byType(KSecondaryTabBar), findsNothing, reason: 'one page');
  await saveShot(tester, desktopShell, Brightness.light, 'source-live-page');

  final first = songRows.first;
  final started = Stopwatch()..start();
  await tester.tap(first);
  await app.pumpUntil(
    () async => (await readQueue(db, shuffled: false)).isNotEmpty,
    what: 'the queue holding the played window',
    timeout: const Duration(seconds: 30),
  );
  // ignore: avoid_print
  print(
    'MEASURE live tap_to_queue_ms=${started.elapsedMilliseconds} '
    'rows=${songRows.evaluate().length}',
  );
  await tester.pump(const Duration(seconds: 2));
  await saveShot(tester, desktopShell, Brightness.light, 'source-live-played');
}
