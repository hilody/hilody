import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../database/tables.dart';
import '../../foundation/text/text_fold.dart';
import '../data/install/update_candidates.dart';
import '../data/repos/catalog_cache.dart';
import '../data/store/plugin_row_types.dart';
import '../domain/catalog/catalog.dart';
import '../domain/install/free_rule.dart';
import '../domain/install/install_id.dart';
import '../domain/search/store_search.dart';
import 'async_join.dart';
import 'chat_plugins_usable_provider.dart';
import 'plugin_actions_provider.dart';
import 'plugin_services_provider.dart';
import 'plugin_store_providers.dart';
import 'store_filter.dart';
import 'streaming_slot_preference.dart';
import 'web_plugins_usable_provider.dart';

export 'store_filter.dart';

/// One catalog entry with what is known about it locally.
class StoreItem {
  const StoreItem({
    required this.repo,
    required this.entry,
    required this.installId,
    required this.state,
    this.installed,
  });

  final PluginRepoRow repo;
  final CatalogEntry entry;
  final String installId;
  final StoreItemState state;

  /// The live plugin installed from this entry, if any.
  final PluginRow? installed;

  /// Metadata as the store shows this entry: the installed plugin's values
  /// win over a newer catalog so row display, search, filters and facets agree.
  String get displayName => installed?.name ?? entry.name;
  String get displayAuthor => (installed?.author ?? entry.author).trim();
  PluginKind? get displayKind => installed?.pluginKind ?? entry.kind;
}

/// The list the store shows: updates first, then installed, then the rest.
class StoreSections {
  const StoreSections({
    required this.updates,
    required this.installed,
    required this.notInstalled,
  });

  /// An updatable plugin is listed here only, never under [installed].
  final List<StoreItem> updates;
  final List<StoreItem> installed;
  final List<StoreItem> notInstalled;

  int get length => updates.length + installed.length + notInstalled.length;
  bool get isEmpty => length == 0;
}

/// Every entry of every repository against the installed plugins (no filter).
/// A chat or web search plugin that nothing can run is listed only once
/// installed, to be set up or removed.
final storeItemsProvider = Provider<AsyncValue<List<StoreItem>>>((ref) {
  final catalogs = ref.watch(pluginServicesProvider).catalogs;
  final unlocked = ref.watch(pluginStreamingUnlockedProvider);
  final recent = ref.watch(streamingSlotPreferenceProvider);
  final chat = ref.watch(chatPluginsUsableProvider);
  final web = ref.watch(webPluginsUsableProvider);
  final limits = ref.watch(freePluginLimitsProvider);
  final missing =
      ref
          .watch(pluginActivityProvider.select((a) => a.value?.missing))
          ?.keys
          .toSet() ??
      const <String>{};
  return joinAsync(
    ref.watch(pluginReposProvider),
    ref.watch(installedPluginsProvider),
    (repos, live) => [
      for (final item in buildStoreItems(
        repos,
        live,
        catalogs,
        unlocked,
        missing,
        recent: recent,
        limits: limits,
      ))
        if (item.installed != null ||
            ((chat || item.displayKind != PluginKind.aiChat) &&
                (web || item.displayKind != PluginKind.web)))
          item,
    ],
  );
});

/// Pure core of [storeItemsProvider].
List<StoreItem> buildStoreItems(
  List<PluginRepoRow> repos,
  List<PluginRow> live,
  CatalogCache catalogs,
  bool unlocked,
  Set<String> missingIds, {
  required Map<FreeSlot, int> limits,
  List<String> recent = const [],
}) {
  final byId = {for (final row in live) row.installId: row};
  final streaming = [
    for (final row in live)
      if (row.takesMusicSlot) row.installId,
  ];
  final locked = lockedStreamingIds(
    unlocked: unlocked,
    liveStreamingIds: streaming,
    missingIds: missingIds,
    recent: recent,
  );
  final counts = <FreeSlot, int>{};
  for (final row in live) {
    final slot = freeSlotOf(row.pluginKind, playsMusic: row.takesMusicSlot);
    if (slot != null) counts[slot] = (counts[slot] ?? 0) + 1;
  }
  // Whether a new install of [entry] as [id] would be refused.
  bool full(CatalogEntry entry, String id) {
    final slot = freeSlotOf(entry.kind, playsMusic: entry.playsMusic);
    return switch (slot) {
      null => false,
      FreeSlot.music => !streamingInstallAllowed(
        unlocked: unlocked,
        installId: id,
        liveStreamingIds: streaming,
        missingIds: missingIds,
        recent: recent,
      ),
      _ => !kindInstallAllowed(
        unlocked: unlocked,
        installed: false,
        installedCount: counts[slot] ?? 0,
        limit: limits[slot],
      ),
    };
  }

  return [
    for (final repo in repos)
      for (final entry
          in catalogs.catalogOf(repo)?.entries ?? const <CatalogEntry>[])
        () {
          final id = repoInstallId(repo.url, entry.slug);
          final row = byId[id];
          // The same test as the updates count: a newer entry of a kind the
          // app would refuse is no update.
          final update = row == null
              ? null
              : resolveUpdate(row, repo, catalogs).update;
          final state = row != null
              ? (update != null && !update.kindRefused && !locked.contains(id)
                    ? StoreItemState.updateAvailable
                    : StoreItemState.installed)
              : entry.needsNewerApp
              ? StoreItemState.needsNewerApp
              : full(entry, id)
              ? StoreItemState.locked
              : StoreItemState.notInstalled;
          return StoreItem(
            repo: repo,
            entry: entry,
            installId: id,
            state: state,
            installed: row,
          );
        }(),
  ];
}

/// Whether [item] passes [filter]: the search folds case and diacritics over
/// name, author and repository name; every word must be found. For an
/// installed entry, its installed metadata wins over a newer catalog so the
/// displayed name, author, kind and languages match what the user filters on.
bool storeItemMatches(
  StoreItem item,
  StoreFilter filter, {
  List<String>? installedLanguages,
}) {
  final entry = item.entry;
  if (!storeKindVisible(kind: item.displayKind, filter: filter)) {
    return false;
  }
  final search = parseStoreSearch(filter.query);
  if (filter.states.isNotEmpty &&
      !filter.states.any((chip) => chip.matches(item.state))) {
    return false;
  }
  if (filter.authors.isNotEmpty &&
      !filter.authors.contains(item.displayAuthor)) {
    return false;
  }
  if (filter.repoIds.isNotEmpty && !filter.repoIds.contains(item.repo.id)) {
    return false;
  }
  final languages = installedLanguages ?? entry.languages;
  if (filter.languages.isNotEmpty &&
      languages.isNotEmpty &&
      !languages.any(filter.languages.contains)) {
    return false;
  }
  final words = [for (final w in search.words) foldDiacritics(w)];
  if (words.isEmpty) return true;
  final haystack = foldDiacritics(
    [item.displayName, item.displayAuthor, item.repo.name].join('\n'),
  );
  return words.every(haystack.contains);
}

/// [storeItemsProvider] filtered by [storeFilterProvider], in the sections
/// Cập nhật / Đã cài / Chưa cài, each sorted by folded name.
final storeSectionsProvider = Provider<AsyncValue<StoreSections>>((ref) {
  final filter = ref.watch(storeFilterProvider);
  final manifests = ref.watch(pluginRowsProvider);
  return ref.watch(storeItemsProvider).whenData((items) {
    final shown = [
      for (final item in items)
        if (storeItemMatches(
          item,
          filter,
          installedLanguages: item.installed == null
              ? null
              : manifests.manifestOf(item.installed!)?.languages,
        ))
          item,
    ]..sort(_byName);
    List<StoreItem> pick(bool Function(StoreItemState) test) => [
      for (final item in shown)
        if (test(item.state)) item,
    ];
    return StoreSections(
      updates: pick((s) => s == StoreItemState.updateAvailable),
      installed: pick((s) => s == StoreItemState.installed),
      notInstalled: pick(
        (s) =>
            s == StoreItemState.notInstalled ||
            s == StoreItemState.locked ||
            s == StoreItemState.needsNewerApp,
      ),
    );
  });
});

int _byName(StoreItem a, StoreItem b) {
  final byName = foldDiacritics(a.displayName)
      .compareTo(foldDiacritics(b.displayName));
  return byName != 0 ? byName : a.installId.compareTo(b.installId);
}
