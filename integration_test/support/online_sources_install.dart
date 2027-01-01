import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/plugins/domain/catalog/repo_url.dart';
import 'package:hilody/src/plugins/domain/install/install_result.dart';
import 'package:hilody/src/plugins/domain/install/repo_results.dart';
import 'package:hilody/src/plugins/state/plugin_actions_provider.dart';
import 'package:hilody/src/plugins/state/plugin_services_provider.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';

import 'online_hls_harness.dart';
import 'online_sources_plan.dart';

const servedRepository = 'http://localhost:8765/plugins.json';

/// Slugs of the `streaming` plugins the served repository lists.
Future<Set<String>> servedStreamingSlugs() async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  try {
    final req = await client.getUrl(Uri.parse(servedRepository));
    final res = await req.close();
    final body = await res.transform(utf8.decoder).join();
    final data = (jsonDecode(body) as Map)['data'] as List;
    return {
      for (final p in data)
        // A catalog lists script names, or a `type` in the older form.
        if ((p as Map)['type'] == 'streaming' ||
            ((p['scripts'] as List?)?.contains('music.search') ?? false))
          p['slug'] as String,
    };
  } on Object catch (e) {
    throw TestFailure(
      'served repository unreachable (${e.runtimeType}); is `python3 -m '
      'http.server 8765` running in the plugins clone (and adb reverse on '
      'the phone)?',
    );
  } finally {
    client.close(force: true);
  }
}

/// The repository id, and whether this call added it (then the test removes
/// it again; plugins installed from it stay installed).
Future<({int id, bool added})> ensureRepo(HlsHarness h) async {
  final services = h.c.read(pluginServicesProvider);
  switch (await services.repos.add(servedRepository)) {
    case RepoAdded(repoId: final id):
      return (id: id, added: true);
    case RepoAddFailed(error: RepoError.duplicate):
      final row = await h.c
          .read(pluginRepoRowsProvider)
          .byUrl(canonicalRepoUrl(servedRepository)!);
      return (id: row!.id, added: false);
    case RepoAddFailed(:final error):
      throw TestFailure('served repository refused ($error)');
  }
}

/// The install id of the plugin [slug]: an already installed one is reused
/// as it is; otherwise it is installed from the repository. [failure] is set
/// (and the id null) when the install did not happen.
Future<({String? id, String how, String? failure})> ensureInstalled(
  HlsHarness h,
  int repoId,
  String slug,
  SourceSpec spec,
) async {
  final rows = await h.c.read(pluginRowsProvider).live();
  final own = rows
      .where((r) => r.repoSlug == slug || r.name == spec.name)
      .firstOrNull;
  if (own != null) {
    return (id: own.installId, how: 'reused v${own.version}', failure: null);
  }
  final prepared = await h.c
      .read(pluginServicesProvider)
      .held
      .prepareFromRepo(repoId, slug)
      .result;
  final held = switch (prepared) {
    Ok(:final value) => value,
    Err() => null,
  };
  if (held == null) {
    final why = switch (prepared) {
      Err(:final error) => error.runtimeType.toString(),
      _ => '',
    };
    return (id: null, how: 'failed', failure: 'prepare failed: $why');
  }
  final done = await h.c
      .read(pluginActionsProvider)
      .installer
      .install(held.token);
  return switch (done) {
    Installed() => (id: held.installId, how: 'installed', failure: null),
    InstallRefused(:final failure) => (
      id: null,
      how: 'refused',
      failure: 'refused: ${failure.name}',
    ),
    InstallPrepareFailed(:final failure) => (
      id: null,
      how: 'failed',
      failure: 'prepare failed: ${failure.runtimeType}',
    ),
  };
}
