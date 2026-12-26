import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../database/state/database_providers.dart';
import '../../database/tables.dart';
import '../../plugins/data/repos/catalog_cache.dart';
import '../../plugins/domain/skills/catalog_skill_entry.dart';
import '../../plugins/state/async_join.dart';
import '../../plugins/state/plugin_services_provider.dart';
import '../../plugins/state/plugin_store_providers.dart';
import '../../plugins/state/store_filter.dart' show StoreItemState;
import '../data/store_skill_rows.dart';
import '../domain/skills/store_skill.dart';
import '../domain/tools/ai_tool.dart';
import 'chat_providers.dart';

final storeSkillRowsProvider = Provider<StoreSkillRows>((ref) {
  final rows = StoreSkillRows(ref.watch(appDatabaseProvider));
  ref.onDispose(rows.dispose);
  return rows;
});

/// The installed repository skills. Reloads when the rows report a change.
final storeSkillsProvider = FutureProvider<List<StoreSkill>>((ref) async {
  final rows = ref.watch(storeSkillRowsProvider);
  final sub = rows.changes.listen((_) => ref.invalidateSelf());
  ref.onDispose(() => unawaited(sub.cancel()));
  return rows.all();
}, retry: (_, _) => null);

/// Whether the tool [name] may change data, its switch in Settings aside. A
/// name this app does not know does not.
final skillToolChangesDataProvider = Provider<bool Function(String)>((ref) {
  final registry = ref.watch(aiToolRegistryProvider);
  return (name) {
    final tool = registry.byName(name);
    return tool != null && tool.risk != ToolRisk.read;
  };
});

/// A skill installed or listed by a repository. An installed one shows the
/// installed text, not the catalog's.
class StoreSkillItem {
  const StoreSkillItem({
    required this.installId,
    required this.name,
    required this.author,
    required this.description,
    required this.version,
    required this.size,
    required this.tools,
    required this.state,
    this.repoId,
    this.repoName,
    this.installed,
    this.entry,
  });

  final String installId;
  final String name;
  final String author;
  final String description;
  final int version;
  final int size;
  final List<String> tools;

  /// `updateAvailable`, `installed` or `notInstalled`.
  final StoreItemState state;

  /// Null when the repository was removed.
  final int? repoId;
  final String? repoName;
  final StoreSkill? installed;

  /// The catalog's entry; null when it is not listed (with this app's schema).
  final CatalogSkillEntry? entry;
}

/// The installed skills, then the listed ones that are not installed.
final storeSkillItemsProvider = Provider<AsyncValue<List<StoreSkillItem>>>((
  ref,
) {
  final catalogs = ref.watch(pluginServicesProvider).catalogs;
  return joinAsync(
    ref.watch(storeSkillsProvider),
    ref.watch(pluginReposProvider),
    (installed, repos) => _items(installed, repos, catalogs),
  );
});

List<StoreSkillItem> _items(
  List<StoreSkill> installed,
  List<PluginRepoRow> repos,
  CatalogCache catalogs,
) {
  final listed = <String, (PluginRepoRow, CatalogSkillEntry)>{
    for (final repo in repos)
      for (final entry
          in catalogs.catalogOf(repo)?.skills ?? const <CatalogSkillEntry>[])
        storeSkillInstallId(repo.url, entry.id): (repo, entry),
  };
  final items = <StoreSkillItem>[];
  for (final skill in installed) {
    final repo = repos.where((r) => r.url == skill.repoUrl).firstOrNull;
    final entry = listed.remove(skill.skill.id)?.$2;
    items.add(
      StoreSkillItem(
        installId: skill.skill.id,
        name: skill.skill.name,
        author: skill.skill.author,
        description: skill.skill.description,
        version: skill.version,
        size: skill.size,
        tools: skill.skill.tools ?? const [],
        state: entry != null && entry.version > skill.version
            ? StoreItemState.updateAvailable
            : StoreItemState.installed,
        repoId: repo?.id,
        repoName: repo?.name,
        installed: skill,
        entry: entry,
      ),
    );
  }
  for (final MapEntry(key: installId, value: (repo, entry)) in listed.entries) {
    items.add(
      StoreSkillItem(
        installId: installId,
        name: entry.name,
        author: entry.author,
        description: entry.description,
        version: entry.version,
        size: entry.size,
        tools: entry.tools,
        state: StoreItemState.notInstalled,
        repoId: repo.id,
        repoName: repo.name,
        entry: entry,
      ),
    );
  }
  return items;
}
