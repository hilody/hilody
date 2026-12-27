import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/domain/contract/online_page.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody/src/online/state/online_data_providers.dart';
import 'package:hilody/src/online/ui/search/online_locations.dart';
import 'package:hilody/src/plugins/domain/catalog/repo_url.dart';
import 'package:hilody/src/plugins/domain/install/install_result.dart';
import 'package:hilody/src/plugins/domain/install/repo_results.dart';
import 'package:hilody/src/plugins/state/plugin_actions_provider.dart';
import 'package:hilody/src/plugins/state/plugin_services_provider.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody/src/router/state/router_provider.dart';
import 'package:material_ui/material_ui.dart';

import 'harness.dart';
import 'online_detail_steps.dart';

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

OnlineCard? _firstOf(OnlinePage page, OnlineCardKind kind) {
  for (final s in page.sections) {
    for (final c in s.cards) {
      if (c.kind == kind) return c;
    }
  }
  return null;
}

/// The real app, the real Audius plugin and network (Linux only): a search
/// finds an album and an artist, each page opens with rows, and a tap on a
/// row asks the player to play.
Future<void> liveDetailPages(WidgetTester tester) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = desktopShell.size;
  addTearDown(tester.view.reset);
  final app = await startHilody(tester);
  final c = app.container;
  final installId = await _installAudius(c);
  c.read(routerProvider).go('/online');
  await pumpFor(tester, 1500);
  final shot = DetailShots(tester, desktopShell, Brightness.light);

  // Audius lists albums under its "playlists" filter and artists under
  // "users"; the plain search answers tracks only.
  Future<OnlinePage> searchOf(String filter) async {
    final found = await c
        .read(streamingRunClientProvider)
        .search(installId, 'ed sheeran', filter: filter, aiOptions: null);
    return switch (found) {
      OnlineOk(:final value) => value.page,
      _ => throw TestFailure('Audius search ($filter) did not answer: $found'),
    };
  }

  final album = _firstOf(await searchOf('playlists'), OnlineCardKind.album);
  final artist = _firstOf(await searchOf('users'), OnlineCardKind.artist);
  // ignore: avoid_print
  print('LIVE album=${album?.id} artist=${artist?.id}');

  if (album != null) {
    c
        .read(routerProvider)
        .push(OnlineLocations.album(installId, album.id), extra: album.title);
    await pumpUntilFound(
      tester,
      songRows,
      timeout: const Duration(seconds: 60),
    );
    await pumpFor(tester, 800);
    await shot('live-album');
    final started = Stopwatch()..start();
    await tester.tap(songRows.first);
    await pumpFor(tester, 1500);
    // ignore: avoid_print
    print('MEASURE live album_row_tap_ms=${started.elapsedMilliseconds}');
    await shot('live-album-played');
    c.read(routerProvider).pop();
    await pumpFor(tester, 700);
  }
  if (artist != null) {
    c
        .read(routerProvider)
        .push(
          OnlineLocations.artist(installId, artist.id),
          extra: artist.title,
        );
    await pumpUntilFound(
      tester,
      songRows,
      timeout: const Duration(seconds: 60),
    );
    await pumpFor(tester, 800);
    await shot('live-artist');
  }
  expect(
    album != null || artist != null,
    isTrue,
    reason: 'the search found neither an album nor an artist',
  );
}
