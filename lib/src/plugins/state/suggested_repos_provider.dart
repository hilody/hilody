import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../platform/state/platform_providers.dart';
import '../data/repos/suggested_repo_list.dart';
import '../domain/catalog/repo_url.dart';
import '../domain/catalog/suggested_repo.dart';
import 'chat_plugins_usable_provider.dart';
import 'plugin_services_provider.dart';
import 'plugin_store_providers.dart';
import 'store_ops.dart';

/// Where the list lives, set by the build (`tool/build_config.json`). Null
/// without a usable `https` address: nothing is suggested and nothing is asked
/// of the network.
final suggestedReposUrlProvider = Provider<Uri?>(
  (ref) => suggestedReposAddress(
    const String.fromEnvironment('HILODY_SUGGESTED_REPOS'),
  ),
);

Uri? suggestedReposAddress(String value) {
  final url = canonicalRepoUrl(value);
  return url == null || !url.startsWith('https://') ? null : Uri.parse(url);
}

/// What was last shown, for a reload that can read neither the kept copy nor
/// the network.
final _shownReposProvider = Provider((ref) => <Uri, List<SuggestedRepo>>{});

/// The list as it is known now: the kept copy at once, then the one from the
/// network. Loaded again when a page that shows it opens, and by a refresh.
final suggestedReposProvider = StreamProvider.autoDispose<List<SuggestedRepo>>((
  ref,
) async* {
  final url = ref.watch(suggestedReposUrlProvider);
  if (url == null) {
    yield const [];
    return;
  }
  final list = SuggestedRepoList(
    fetcher: ref.read(pluginFetcherProvider),
    cache: File(
      '${ref.read(appPathsProvider).cacheDir.path}/suggested-repos.json',
    ),
  );
  final shown = ref.read(_shownReposProvider);
  final known = await list.cached() ?? shown[url] ?? const [];
  yield shown[url] = known;
  final fresh = await list.fetch(url);
  if (fresh != null) yield shown[url] = fresh;
});

/// The suggestions left to show: not added, and nothing that already holds
/// the same content is added. One with plugins left over from such an address
/// is offered under that address, so adding it updates them instead of
/// installing them twice. Empty while the repositories or the plugins are not
/// read yet. A repository of skills alone is left out where there is no chat to
/// use them.
final repoSuggestionsProvider = Provider.autoDispose<List<SuggestedRepo>>((
  ref,
) {
  final suggested = ref.watch(suggestedReposProvider).value;
  final repos = ref.watch(repoViewsProvider).value;
  final plugins = ref.watch(installedPluginsProvider).value;
  if (suggested == null || repos == null || plugins == null) return const [];
  final chat = ref.watch(chatPluginsUsableProvider);
  final added = {for (final repo in repos) repo.url};
  final installed = {for (final plugin in plugins) ?plugin.repoUrl};
  final left = [
    for (final entry in suggested)
      if (!added.contains(entry.url) &&
          !entry.coveredBy.any(
            (url) =>
                added.contains(url) ||
                installed.length == 1 && installed.contains(url),
          ) &&
          (chat || entry.kinds.any((k) => k != SuggestedRepoKind.skill)))
        _underInstalledAddress(entry, installed),
  ];
  // Two entries can end up under one address: adding it once answers both.
  final urls = <String>{};
  return [
    for (final entry in left)
      if (urls.add(entry.url)) entry,
  ];
});

/// Its own address wins; else the first of [SuggestedRepo.coveredBy], in the
/// order the list names them, so the choice never depends on the plugins' order.
SuggestedRepo _underInstalledAddress(
  SuggestedRepo entry,
  Set<String> installed,
) {
  final covering = entry.coveredBy.where(installed.contains).lastOrNull;
  return covering == null ? entry : entry.at(covering);
}
