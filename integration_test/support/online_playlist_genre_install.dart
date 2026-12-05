import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/foundation/result.dart';
import 'package:kanaru/src/online/domain/contract/online_card.dart';
import 'package:kanaru/src/online/ui/rows/online_card_tile.dart';
import 'package:kanaru/src/plugins/domain/catalog/repo_url.dart';
import 'package:kanaru/src/plugins/domain/install/install_result.dart';
import 'package:kanaru/src/plugins/domain/install/repo_results.dart';
import 'package:kanaru/src/plugins/state/plugin_actions_provider.dart';
import 'package:kanaru/src/plugins/state/plugin_services_provider.dart';
import 'package:kanaru/src/plugins/state/plugin_store_providers.dart';

const _servedRepository = 'http://localhost:8765/plugins.json';

/// Installs [slug] from the served plugins repository through the calls of
/// the store's Cài button; returns the install id.
Future<String> installPlugin(ProviderContainer c, String slug) async {
  final services = c.read(pluginServicesProvider);
  final int repoId;
  switch (await services.repos.add(_servedRepository)) {
    case RepoAdded(repoId: final id):
      repoId = id;
    case RepoAddFailed(error: RepoError.duplicate):
      repoId =
          (await c
                  .read(pluginRepoRowsProvider)
                  .byUrl(canonicalRepoUrl(_servedRepository)!))!
              .id;
    case RepoAddFailed(:final error):
      throw TestFailure(
        'repository $_servedRepository refused ($error); is '
        '`python3 -m http.server 8765` running in the plugins clone?',
      );
  }
  final prepared = await services.held.prepareFromRepo(repoId, slug).result;
  final held = switch (prepared) {
    Ok(:final value) => value,
    Err(:final error) => throw TestFailure('$slug package not ready: $error'),
  };
  final done = await c
      .read(pluginActionsProvider)
      .installer
      .install(held.token);
  if (done is! Installed) {
    throw TestFailure('$slug install ended as ${done.runtimeType}');
  }
  return held.installId;
}

/// The first card of [kind] on screen, or null.
OnlineCard? cardOf(WidgetTester tester, OnlineCardKind kind) => tester
    .widgetList<OnlineCardTile>(find.byType(OnlineCardTile))
    .map((t) => t.card)
    .where((c) => c.kind == kind)
    .firstOrNull;

Finder tileOf(OnlineCard card) =>
    find.byWidgetPredicate((w) => w is OnlineCardTile && w.card.id == card.id);
