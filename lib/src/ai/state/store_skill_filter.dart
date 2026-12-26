import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../foundation/text/text_fold.dart';
import '../../plugins/state/skins/skin_store_filter.dart'
    show isNetworkRepoError;
import '../../plugins/state/store_filter.dart' show StoreItemState;
import '../../plugins/state/store_ops.dart';
import '../../plugins/state/store_view_models.dart';
import 'store_skill_providers.dart';

/// State chips in Lọc › Trạng thái; Đã cài includes a skill with an update.
enum SkillStateChip {
  installed({StoreItemState.installed, StoreItemState.updateAvailable}),
  notInstalled({StoreItemState.notInstalled}),
  updatable({StoreItemState.updateAvailable});

  const SkillStateChip(this.states);

  final Set<StoreItemState> states;
}

/// Chips in Lọc › Công cụ: what a skill's tools may do at most.
enum SkillRiskChip { read, write }

/// Search text and filter selections of the skill store.
class StoreSkillFilter {
  const StoreSkillFilter({
    this.query = '',
    this.states = const {},
    this.risks = const {},
    this.authors = const {},
    this.repoIds = const {},
  });

  final String query;
  final Set<SkillStateChip> states;
  final Set<SkillRiskChip> risks;
  final Set<String> authors;
  final Set<int> repoIds;

  /// Whether a Lọc value is picked; the search text does not count.
  bool get differsFromDefault =>
      states.isNotEmpty ||
      risks.isNotEmpty ||
      authors.isNotEmpty ||
      repoIds.isNotEmpty;

  bool get isEmpty => query.trim().isEmpty && !differsFromDefault;

  /// Drops the Lọc values and keeps the search text.
  StoreSkillFilter get withoutValues => StoreSkillFilter(query: query);

  StoreSkillFilter toggleState(SkillStateChip chip) =>
      copyWith(states: _flip(states, chip));

  StoreSkillFilter toggleRisk(SkillRiskChip chip) =>
      copyWith(risks: _flip(risks, chip));

  StoreSkillFilter toggleAuthor(String author) =>
      copyWith(authors: _flip(authors, author));

  StoreSkillFilter toggleRepo(int repoId) =>
      copyWith(repoIds: _flip(repoIds, repoId));

  StoreSkillFilter copyWith({
    String? query,
    Set<SkillStateChip>? states,
    Set<SkillRiskChip>? risks,
    Set<String>? authors,
    Set<int>? repoIds,
  }) => StoreSkillFilter(
    query: query ?? this.query,
    states: states ?? this.states,
    risks: risks ?? this.risks,
    authors: authors ?? this.authors,
    repoIds: repoIds ?? this.repoIds,
  );
}

Set<T> _flip<T>(Set<T> set, T value) =>
    set.contains(value) ? ({...set}..remove(value)) : {...set, value};

class StoreSkillFilterNotifier extends Notifier<StoreSkillFilter> {
  @override
  StoreSkillFilter build() => const StoreSkillFilter();

  void set(StoreSkillFilter filter) => state = filter;

  void clear() => state = const StoreSkillFilter();
}

final storeSkillFilterProvider =
    NotifierProvider<StoreSkillFilterNotifier, StoreSkillFilter>(
      StoreSkillFilterNotifier.new,
    );

/// The repositories that list skills: the error band and Lọc › Repository.
final storeSkillReposProvider = Provider<List<RepoView>>((ref) {
  final repos = ref.watch(repoViewsProvider).value ?? const <RepoView>[];
  return [
    for (final repo in repos)
      if (repo.hasSkills) repo,
  ];
});

/// The authors of every known skill, for Lọc › Tác giả.
final storeSkillAuthorsProvider = Provider<List<String>>((ref) {
  final items = ref.watch(storeSkillItemsProvider).value ?? const [];
  final authors = {
    for (final item in items)
      if (item.author.trim().isNotEmpty) item.author.trim(),
  };
  return authors.toList()
    ..sort((a, b) => foldDiacritics(a).compareTo(foldDiacritics(b)));
});

/// The skill store as filtered: Cập nhật / Đã cài / Chưa cài.
class StoreSkillView {
  const StoreSkillView({
    required this.updates,
    required this.installed,
    required this.notInstalled,
    required this.needsNewerAppCount,
    required this.skillRepoCount,
    required this.totalRepoCount,
    required this.installedCount,
    required this.isOffline,
    required this.filtering,
  });

  final List<StoreSkillItem> updates;
  final List<StoreSkillItem> installed;
  final List<StoreSkillItem> notInstalled;
  final int needsNewerAppCount;
  final int skillRepoCount;
  final int totalRepoCount;
  final int installedCount;

  /// Every skill repository failed for lack of a network: only the installed
  /// skills are listed.
  final bool isOffline;

  /// A search or a Lọc value is on.
  final bool filtering;

  int get shownCount => updates.length + installed.length + notInstalled.length;

  /// No skill repository and nothing installed.
  bool get isBare => skillRepoCount == 0 && installedCount == 0;

  bool get noMatch =>
      filtering &&
      shownCount == 0 &&
      !isBare &&
      !(isOffline && installedCount == 0);
}

final storeSkillViewProvider = Provider<AsyncValue<StoreSkillView>>((ref) {
  final items = ref.watch(storeSkillItemsProvider);
  final repos = ref.watch(repoViewsProvider);
  if (items.hasError) return AsyncError(items.error!, items.stackTrace!);
  if (repos.hasError) return AsyncError(repos.error!, repos.stackTrace!);
  if (!items.hasValue || !repos.hasValue) return const AsyncLoading();
  final filter = ref.watch(storeSkillFilterProvider);
  final skillRepos = ref.watch(storeSkillReposProvider);
  final changesData = ref.watch(skillToolChangesDataProvider);

  final offline =
      skillRepos.isNotEmpty &&
      skillRepos.every((r) => isNetworkRepoError(r.errorKind));
  final words = [
    for (final word in filter.query.split(RegExp(r'\s+')))
      if (word.isNotEmpty) foldDiacritics(word),
  ];

  bool matches(StoreSkillItem item) {
    if (filter.states.isNotEmpty &&
        !filter.states.any((chip) => chip.states.contains(item.state))) {
      return false;
    }
    final risk = item.tools.any(changesData)
        ? SkillRiskChip.write
        : SkillRiskChip.read;
    if (filter.risks.isNotEmpty && !filter.risks.contains(risk)) return false;
    if (filter.authors.isNotEmpty &&
        !filter.authors.contains(item.author.trim())) {
      return false;
    }
    if (filter.repoIds.isNotEmpty && !filter.repoIds.contains(item.repoId)) {
      return false;
    }
    final haystack = foldDiacritics(
      [item.name, item.description, item.author, item.repoName ?? ''].join('\n'),
    );
    return words.every(haystack.contains);
  }

  final sorted = [...items.requireValue]
    ..sort((a, b) {
      final byName = foldDiacritics(a.name).compareTo(foldDiacritics(b.name));
      return byName != 0 ? byName : a.installId.compareTo(b.installId);
    });
  final updates = <StoreSkillItem>[];
  final installed = <StoreSkillItem>[];
  final notInstalled = <StoreSkillItem>[];
  for (final item in sorted) {
    if (offline && item.installed == null) continue;
    if (!matches(item)) continue;
    switch (item.state) {
      case StoreItemState.updateAvailable:
        updates.add(item);
      case StoreItemState.installed:
        installed.add(item);
      case StoreItemState.notInstalled:
        notInstalled.add(item);
      // A repository skill is neither locked nor listed for a newer app.
      case StoreItemState.locked || StoreItemState.needsNewerApp:
        break;
    }
  }

  return AsyncData(
    StoreSkillView(
      updates: updates,
      installed: installed,
      notInstalled: notInstalled,
      needsNewerAppCount: skillRepos.fold(
        0,
        (sum, repo) => sum + repo.newerSkillCount,
      ),
      skillRepoCount: skillRepos.length,
      totalRepoCount: repos.requireValue.length,
      installedCount: items.requireValue
          .where((i) => i.installed != null)
          .length,
      isOffline: offline,
      filtering: !filter.isEmpty,
    ),
  );
});
