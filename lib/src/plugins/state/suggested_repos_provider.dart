import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../platform/state/platform_providers.dart';
import '../data/repos/suggested_repo_list.dart';
import '../domain/catalog/suggested_repo.dart';
import 'chat_plugins_usable_provider.dart';
import 'plugin_services_provider.dart';
import 'plugin_store_providers.dart';
import 'skins/skin_ops.dart';
import 'store_ops.dart';

/// Where the list lives. Every installed app reads this address.
const String suggestedReposUrl =
    'https://raw.githubusercontent.com/hilody/hilody-plugins/main/suggested-repos.json';

/// Shown until a list was loaded once. The same entries as in the file.
const List<SuggestedRepo> builtInSuggestedRepos = [
  SuggestedRepo(
    name: 'Hilody skin',
    url: hilodySkinsRepoUrl,
    kinds: {SuggestedRepoKind.skin},
    description: {
      'vi': 'Kiểu thanh tua do Hilody làm.',
      'en': 'Seek bar styles made by Hilody.',
    },
    coveredBy: {
      'https://raw.githubusercontent.com/hilody/hilody-skins/refs/heads/main/skins.json',
    },
  ),
  SuggestedRepo(
    name: 'Hilody Plugins',
    url: 'https://raw.githubusercontent.com/hilody/hilody-plugins/main/plugins-basic.json',
    kinds: {SuggestedRepoKind.plugin},
    description: {
      'vi': 'Lời bài hát, dịch, thông tin bài và AI.',
      'en': 'Lyrics, translation, song info and AI.',
    },
    coveredBy: {
      'https://raw.githubusercontent.com/hilody/hilody-plugins/main/plugins.json',
      'https://raw.githubusercontent.com/hilody/hilody-plugins/refs/heads/main/plugins-basic.json',
      'https://raw.githubusercontent.com/hilody/hilody-plugins/refs/heads/main/plugins.json',
    },
  ),
  SuggestedRepo(
    name: 'Hilody skill',
    url: 'https://raw.githubusercontent.com/hilody/hilody-plugins/main/skills.json',
    kinds: {SuggestedRepoKind.skill},
    description: {
      'vi': 'Lời dặn dùng lại cho Trò chuyện AI, do Hilody làm.',
      'en': 'Reusable instructions for AI chat, made by Hilody.',
    },
  ),
];

/// The list as it is known now: the kept copy or the built-in entries at once,
/// then the one from the network. Loaded again when a page that shows it opens.
final suggestedReposProvider = StreamProvider.autoDispose<List<SuggestedRepo>>((
  ref,
) async* {
  final list = SuggestedRepoList(
    fetcher: ref.read(pluginFetcherProvider),
    cache: File(
      '${ref.read(appPathsProvider).cacheDir.path}/suggested-repos.json',
    ),
  );
  yield await list.cached() ?? builtInSuggestedRepos;
  final fresh = await list.fetch(Uri.parse(suggestedReposUrl));
  if (fresh != null) yield fresh;
});

/// The suggestions left to show: not added, and nothing that already holds
/// the same content is added or still has a plugin installed. Empty while the
/// repositories or the plugins are not read yet. A repository of skills alone
/// is left out where there is no chat to use them.
final repoSuggestionsProvider = Provider.autoDispose<List<SuggestedRepo>>((
  ref,
) {
  final suggested = ref.watch(suggestedReposProvider).value;
  final repos = ref.watch(repoViewsProvider).value;
  final plugins = ref.watch(installedPluginsProvider).value;
  if (suggested == null || repos == null || plugins == null) return const [];
  final chat = ref.watch(chatPluginsUsableProvider);
  final added = {for (final repo in repos) repo.url};
  final held = {...added, for (final plugin in plugins) ?plugin.repoUrl};
  return [
    for (final entry in suggested)
      if (!added.contains(entry.url) &&
          !entry.coveredBy.any(held.contains) &&
          (chat || entry.kinds.any((k) => k != SuggestedRepoKind.skill)))
        entry,
  ];
});
