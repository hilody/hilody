import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../foundation/text/text_fold.dart';
import '../../domain/install/repo_results.dart';
import '../../domain/skins/skin_store_models.dart';
import '../store_ops.dart';
import 'skin_views_provider.dart';

/// Skin types shown in Lọc › Loại skin (Cover and App stay hidden until they
/// exist).
enum SkinKindFilter {
  seekbar('seekbar'),
  lyrics('lyrics');

  const SkinKindFilter(this.part);

  final String part;
}

/// State chips in Lọc › Trạng thái (overlapping: Đã cài includes skins with an
/// available update).
enum SkinStateChip {
  installed({SkinStoreItemState.installed, SkinStoreItemState.updateAvailable}),
  notInstalled({
    SkinStoreItemState.notInstalled,
    SkinStoreItemState.needsNewerApp,
  }),
  updatable({SkinStoreItemState.updateAvailable});

  const SkinStateChip(this.states);

  final Set<SkinStoreItemState> states;

  bool matches(SkinStoreItemState state) => states.contains(state);
}

/// Search text and filter selections of the skin store.
class SkinStoreFilter {
  const SkinStoreFilter({
    this.query = '',
    this.home = SkinKindFilter.seekbar,
    Set<SkinKindFilter>? kinds,
    this.states = const {},
    this.authors = const {},
    this.repoIds = const {},
  }) : _kinds = kinds;

  final String query;

  /// The type the store was opened for: its default Loại skin.
  final SkinKindFilter home;
  final Set<SkinKindFilter>? _kinds;
  Set<SkinKindFilter> get kinds => _kinds ?? {home};
  final Set<SkinStateChip> states;
  final Set<String> authors;
  final Set<int> repoIds;

  /// True when any Lọc sheet value differs from default (lights up the header
  /// dot and enables Đặt lại). Search text does not light up the filter dot.
  bool get differsFromDefault =>
      !setEquals(kinds, {home}) ||
      states.isNotEmpty ||
      authors.isNotEmpty ||
      repoIds.isNotEmpty;

  /// True when neither search nor Lọc sheet differs from default.
  bool get isEmpty => query.trim().isEmpty && !differsFromDefault;

  /// Resets Lọc sheet selections while keeping the search text.
  SkinStoreFilter get withoutValues =>
      SkinStoreFilter(query: query, home: home);

  SkinStoreFilter toggleKind(SkinKindFilter kind) =>
      copyWith(kinds: _flip(kinds, kind));

  SkinStoreFilter toggleState(SkinStateChip chip) =>
      copyWith(states: _flip(states, chip));

  SkinStoreFilter toggleAuthor(String author) =>
      copyWith(authors: _flip(authors, author));

  SkinStoreFilter toggleRepo(int repoId) =>
      copyWith(repoIds: _flip(repoIds, repoId));

  SkinStoreFilter copyWith({
    String? query,
    Set<SkinKindFilter>? kinds,
    Set<SkinStateChip>? states,
    Set<String>? authors,
    Set<int>? repoIds,
  }) => SkinStoreFilter(
    query: query ?? this.query,
    home: home,
    kinds: kinds ?? this.kinds,
    states: states ?? this.states,
    authors: authors ?? this.authors,
    repoIds: repoIds ?? this.repoIds,
  );
}

Set<T> _flip<T>(Set<T> set, T value) =>
    set.contains(value) ? ({...set}..remove(value)) : {...set, value};

class SkinStoreFilterNotifier extends Notifier<SkinStoreFilter> {
  @override
  SkinStoreFilter build() => const SkinStoreFilter();

  void set(SkinStoreFilter filter) => state = filter;

  void clear() => state = SkinStoreFilter(home: state.home);
}

final skinStoreFilterProvider =
    NotifierProvider<SkinStoreFilterNotifier, SkinStoreFilter>(
      SkinStoreFilterNotifier.new,
    );

/// Unique authors across every known skin item, sorted by folded name.
final skinStoreFacetsProvider = Provider<List<String>>((ref) {
  final items = ref.watch(skinStoreItemsProvider).value ?? const [];
  final authors = <String>{};
  for (final item in items) {
    final author = item.author.trim();
    if (author.isNotEmpty) authors.add(author);
  }
  return authors.toList()
    ..sort((a, b) => foldDiacritics(a).compareTo(foldDiacritics(b)));
});

/// Filtered skin store view grouped into Cập nhật / Đã cài / Chưa cài.
class SkinStoreView {
  const SkinStoreView({
    required this.updates,
    required this.installed,
    required this.notInstalled,
    required this.needsNewerAppCount,
    required this.skinRepoCount,
    required this.totalRepoCount,
    required this.installedCount,
    required this.isOffline,
  });

  final List<SkinStoreItem> updates;
  final List<SkinStoreItem> installed;
  final List<SkinStoreItem> notInstalled;
  final int needsNewerAppCount;
  final int skinRepoCount;
  final int totalRepoCount;
  final int installedCount;

  /// True when every skin repository failed with a network/timeout error:
  /// uninstalled catalog entries are hidden and an offline notice with Retry is
  /// shown.
  final bool isOffline;

  int get shownCount => updates.length + installed.length + notInstalled.length;

  /// No skin repository and nothing installed.
  bool get isBare => skinRepoCount == 0 && installedCount == 0;

  /// True when nothing matches the active search/filter (excluding the bare
  /// empty-store state and an offline store with no installed skins).
  bool get noMatch =>
      shownCount == 0 && !isBare && !(isOffline && installedCount == 0);
}

/// Whether a repository's last failure was the network being down.
bool isNetworkRepoError(String? errorKind) =>
    errorKind == RepoError.network.name || errorKind == RepoError.timeout.name;

/// Filtered and grouped skin store state watched by `SkinStorePage`.
final skinStoreViewProvider = Provider<AsyncValue<SkinStoreView>>((ref) {
  final itemsAsync = ref.watch(skinStoreItemsProvider);
  final reposAsync = ref.watch(repoViewsProvider);
  if (itemsAsync.hasError) {
    return AsyncError(itemsAsync.error!, itemsAsync.stackTrace!);
  }
  if (reposAsync.hasError) {
    return AsyncError(reposAsync.error!, reposAsync.stackTrace!);
  }
  if (!itemsAsync.hasValue || !reposAsync.hasValue) {
    return const AsyncLoading();
  }
  final allItems = itemsAsync.requireValue;
  final repos = reposAsync.requireValue;
  final filter = ref.watch(skinStoreFilterProvider);
  final skinRepos = ref.watch(skinStoreFilterReposProvider);
  final bannerRepos = ref.watch(skinStoreBannerReposProvider);

  final offline =
      bannerRepos.isNotEmpty &&
      bannerRepos.every((r) => isNetworkRepoError(r.errorKind));

  final installedCount = allItems
      .where(
        (i) =>
            i.state == SkinStoreItemState.installed ||
            i.state == SkinStoreItemState.updateAvailable,
      )
      .length;

  final words = filter.query
      .trim()
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .map(foldDiacritics)
      .toList();

  final updates = <SkinStoreItem>[];
  final installed = <SkinStoreItem>[];
  final notInstalled = <SkinStoreItem>[];
  var newerAppCount = 0;

  final sorted = [...allItems]..sort(_byName);
  for (final item in sorted) {
    final isInstalled =
        item.state == SkinStoreItemState.installed ||
        item.state == SkinStoreItemState.updateAvailable;
    if (offline && !isInstalled) continue;
    if (!_matches(item, filter, words)) continue;
    switch (item.state) {
      case SkinStoreItemState.updateAvailable:
        updates.add(item);
      case SkinStoreItemState.installed:
        installed.add(item);
      case SkinStoreItemState.notInstalled:
        notInstalled.add(item);
      case SkinStoreItemState.needsNewerApp:
        newerAppCount++;
    }
  }

  return AsyncData(
    SkinStoreView(
      updates: updates,
      installed: installed,
      notInstalled: notInstalled,
      needsNewerAppCount: newerAppCount,
      skinRepoCount: skinRepos.length,
      totalRepoCount: repos.length,
      installedCount: installedCount,
      isOffline: offline,
    ),
  );
});

bool _matches(
  SkinStoreItem item,
  SkinStoreFilter filter,
  List<String> foldedWords,
) {
  if (filter.kinds.isEmpty) return false;
  final kindOk = filter.kinds.any((k) => item.parts.contains(k.part));
  if (!kindOk) return false;
  if (filter.states.isNotEmpty &&
      !filter.states.any((chip) => chip.matches(item.state))) {
    return false;
  }
  if (filter.authors.isNotEmpty &&
      !filter.authors.contains(item.author.trim())) {
    return false;
  }
  if (filter.repoIds.isNotEmpty &&
      (item.sourceRepoId == null ||
          !filter.repoIds.contains(item.sourceRepoId))) {
    return false;
  }
  if (foldedWords.isEmpty) return true;
  final haystack = foldDiacritics(
    [item.name, item.author, item.sourceRepoName ?? ''].join('\n'),
  );
  return foldedWords.every(haystack.contains);
}

int _byName(SkinStoreItem a, SkinStoreItem b) {
  final c = foldDiacritics(a.name).compareTo(foldDiacritics(b.name));
  return c != 0 ? c : a.installId.compareTo(b.installId);
}
