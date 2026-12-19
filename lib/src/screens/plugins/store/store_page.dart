import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../plugins/domain/search/store_search.dart';
import '../../../plugins/state/store_filter.dart';
import '../../../plugins/state/store_ops.dart';
import '../../../plugins/state/store_view_provider.dart';
import '../../settings/settings_routes.dart';
import '../../store_frame/store_frame.dart';
import '../../store_frame/store_repo_banner.dart';
import '../common/restore_trigger.dart';
import 'store_actions.dart';
import 'store_empty.dart';
import 'store_filter_body.dart';
import 'store_filter_toggles.dart';
import 'store_menu.dart';
import 'store_sections.dart';

/// Kho plugin: one list under a pinned header and search, in the blocks
/// Cập nhật → Đã cài → Chưa cài. Opening it starts from a fresh filter
/// ([kind] fills the search with its `#tag`), refreshes the stale repositories
/// and retries the plugins that were missing their package.
class StorePage extends ConsumerStatefulWidget {
  const StorePage({super.key, this.kind});

  /// The `kind` query of the route: `lyrics`, `translate` or `streaming`.
  final String? kind;

  @override
  ConsumerState<StorePage> createState() => _StorePageState();
}

class _StorePageState extends ConsumerState<StorePage> {
  final _search = TextEditingController();

  /// The route's kind is in the filter. Until then the list is not shown, so
  /// the first frame never flashes the unfiltered list.
  bool _kindApplied = false;

  @override
  void initState() {
    super.initState();
    _queueApplyKind(open: true);
  }

  @override
  void didUpdateWidget(StorePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Same page, another `?kind=`.
    if (oldWidget.kind == widget.kind) return;
    _kindApplied = false;
    _queueApplyKind(open: false);
  }

  /// Providers cannot change while the tree builds: a fresh filter whose
  /// search is the `#tag` of the route's kind is set right after the frame.
  void _queueApplyKind({required bool open}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final query = storeSearchForKind(widget.kind);
      _search.text = query;
      ref.read(storeFilterProvider.notifier).set(StoreFilter(query: query));
      setState(() => _kindApplied = true);
      if (open) unawaited(ref.read(storeOpsProvider).onOpen());
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final view = ref.watch(storeViewProvider);
    final repos = ref.watch(repoViewsProvider).value ?? const <RepoView>[];
    final bannerRepos = ref.watch(pluginStoreBannerReposProvider);
    final filter = ref.watch(storeFilterProvider);
    final actions = ref.watch(storeActionsProvider);
    watchPluginRestore(ref);
    // "Xoá bộ lọc" and a route preset change the query without typing.
    ref.listen(storeFilterProvider, (_, next) {
      if (next.query != _search.text) _search.text = next.query;
    });
    final data = view.value;
    final bare = data?.isBare ?? false;
    final hasError = _kindApplied && view.hasError;
    final loading = !_kindApplied || (!view.hasError && data == null);
    final noMatch = _kindApplied && data != null && !bare && data.noMatch;
    final showList = _kindApplied && data != null && !bare && !data.noMatch;
    return StoreFrame(
      title: l10n.pluginsStoreTitle,
      parentPath: SettingsPaths.root,
      searchController: _search,
      searchHint: l10n.pluginsSearchHint,
      searchClearTooltip: l10n.pluginsSearchClear,
      showSearch: !bare,
      onSearchChanged: (text) => ref
          .read(storeFilterProvider.notifier)
          .set(ref.read(storeFilterProvider).copyWith(query: text)),
      filterTooltip: l10n.pluginsFilterTooltip,
      filterDiffers: filter.differsFromDefault,
      filterDiffersLabel: l10n.pluginsFilterDiffersLabel,
      filterBuilder: (_, raised) => StoreFilterBody(raised: raised),
      menuTooltip: l10n.pluginsMenuTooltip,
      onOpenMenu:
          (context, {required viaKeyboard, required triggerRefreshAll}) {
            unawaited(
              showStoreMenu(
                context,
                actions: actions,
                repoCount: repos.length,
                viaKeyboard: viaKeyboard,
                onRefreshAll: triggerRefreshAll,
              ),
            );
          },
      bannerBuilder: bannerRepos.any((r) => r.errorKind != null)
          ? (_, {required triggerRefreshAll, required triggerRefreshRepo}) =>
                StoreRepoBanner(
                  repos: bannerRepos,
                  onRetryAll: triggerRefreshAll,
                  onRetryRepo: triggerRefreshRepo,
                )
          : null,
      repoCount: repos.length,
      onRefreshAll: repos.isEmpty
          ? null
          : () => ref.read(storeOpsProvider).refreshAll(),
      onRefreshRepo: (id) => ref.read(storeOpsProvider).refresh(id),
      refreshingMessage: l10n.pluginsRefreshingRepos,
      refreshedMessage: l10n.pluginsRefreshedRepos,
      refreshOfflineMessage: l10n.pluginsRefreshOffline,
      refreshFailedMessage: l10n.pluginsRefreshFailed,
      loading: loading,
      errorMessage: hasError ? l10n.pluginsLoadFailed : null,
      emptyCard: _kindApplied && bare
          ? NoRepositoryCard(actions: actions)
          : null,
      noMatch: noMatch,
      noMatchMessage: l10n.pluginsNoMatch,
      clearFiltersLabel: l10n.pluginsClearFilters,
      onClearFilters: filter.isEmpty
          ? null
          : () => ref.read(storeFilterProvider.notifier).clear(),
      sections: showList
          ? storeSections(l10n, data, actions)
          : const <KStoreSection>[],
      footer: showList
          ? StoreFooter(newerAppCount: data.needsNewerAppCount)
          : null,
    );
  }
}
