import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../ai/state/store_skill_filter.dart';
import '../../../ai/state/store_skill_ops.dart';
import '../../../ai/state/store_skill_providers.dart';
import '../../../ai/ui/ai_settings_link.dart';
import '../../../plugins/state/store_ops.dart';
import '../../store_frame/store_frame.dart';
import '../../store_frame/store_repo_banner.dart';
import '../flows/skill_store_flows.dart';
import '../skill_paths.dart';
import 'skill_store_empty.dart';
import 'skill_store_filter_body.dart';
import 'skill_store_menu.dart';
import 'skill_store_row.dart';

/// Cửa hàng skill: the skills of the repositories, in Cập nhật / Đã cài / Chưa
/// cài.
class SkillStorePage extends ConsumerStatefulWidget {
  const SkillStorePage({super.key});

  @override
  ConsumerState<SkillStorePage> createState() => _SkillStorePageState();
}

class _SkillStorePageState extends ConsumerState<SkillStorePage> {
  final _search = TextEditingController();
  bool _updatingAll = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(storeSkillFilterProvider.notifier).clear();
      unawaited(ref.read(storeOpsProvider).onOpen());
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  StoreSkillOps get _ops => ref.read(storeSkillOpsProvider.notifier);

  Future<void> _updateAll() async {
    setState(() => _updatingAll = true);
    await updateAllSkills(context, _ops);
    if (mounted) setState(() => _updatingAll = false);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final viewAsync = ref.watch(storeSkillViewProvider);
    final filter = ref.watch(storeSkillFilterProvider);
    final repos = ref.watch(storeSkillReposProvider);
    ref.listen(storeSkillFilterProvider, (_, next) {
      if (next.query != _search.text) _search.text = next.query;
    });
    final data = viewAsync.value;
    final bare = data?.isBare ?? false;
    final noMatch = data?.noMatch ?? false;
    final showList = data != null && !bare && !noMatch;
    final totalRepos = data?.totalRepoCount ?? 0;
    final offline = data?.isOffline ?? false;

    return StoreFrame(
      title: l10n.aiSetStoreTitle,
      parentPath: aiSettingsSkillsLocation,
      searchController: _search,
      searchHint: l10n.aiSetStoreSearchHint,
      searchClearTooltip: l10n.pluginsSearchClear,
      onSearchChanged: (text) => ref
          .read(storeSkillFilterProvider.notifier)
          .set(ref.read(storeSkillFilterProvider).copyWith(query: text)),
      filterTooltip: l10n.pluginsFilterTooltip,
      filterDiffers: filter.differsFromDefault,
      filterDiffersLabel: l10n.pluginsFilterDiffersLabel,
      filterBuilder: (_, raised) => SkillStoreFilterBody(raised: raised),
      menuTooltip: l10n.pluginsMenuTooltip,
      onOpenMenu:
          (context, {required viaKeyboard, required triggerRefreshAll}) {
            unawaited(
              showSkillStoreMenu(
                context,
                repoCount: totalRepos,
                onRefreshAll: triggerRefreshAll,
                viaKeyboard: viaKeyboard,
              ),
            );
          },
      bannerBuilder: offline
          ? (_, {required triggerRefreshAll, required triggerRefreshRepo}) =>
                KInlineNotice(
                  icon: KIcons.offlineNetwork,
                  tone: KInlineNoticeTone.errorFilled,
                  message: l10n.aiSetStoreOffline,
                  actionLabel: l10n.pluginsRetry,
                  onAction: triggerRefreshAll,
                )
          : repos.any((r) => r.errorKind != null)
          ? (_, {required triggerRefreshAll, required triggerRefreshRepo}) =>
                StoreRepoBanner(
                  repos: repos,
                  onRetryAll: triggerRefreshAll,
                  onRetryRepo: triggerRefreshRepo,
                )
          : null,
      repoCount: totalRepos,
      onRefreshAll: totalRepos == 0
          ? null
          : () => ref.read(storeOpsProvider).refreshAll(),
      onRefreshRepo: (id) => ref.read(storeOpsProvider).refresh(id),
      refreshingMessage: l10n.pluginsRefreshingRepos,
      refreshedMessage: l10n.pluginsRefreshedRepos,
      refreshOfflineMessage: l10n.pluginsRefreshOffline,
      refreshFailedMessage: l10n.pluginsRefreshFailed,
      loading: !viewAsync.hasError && data == null,
      loadingSliver: const SliverToBoxAdapter(child: SkillStoreSkeleton()),
      errorMessage: viewAsync.hasError ? l10n.aiSetStoreListFailed : null,
      emptyCard: bare ? const SkillNoRepositoryCard() : null,
      noMatch: noMatch,
      noMatchMessage: l10n.aiSetStoreNoMatch,
      clearFiltersLabel: l10n.pluginsClearFilters,
      onClearFilters: filter.isEmpty
          ? null
          : () => ref.read(storeSkillFilterProvider.notifier).clear(),
      sections: showList ? _sections(l10n, data) : const <KStoreSection>[],
      footer:
          showList &&
              !offline &&
              (data.shownCount > 0 || data.needsNewerAppCount > 0)
          ? SkillStoreFooter(newerAppCount: data.needsNewerAppCount)
          : null,
    );
  }

  List<KStoreSection> _sections(AppLocalizations l10n, StoreSkillView data) {
    KStoreSection section(
      String title,
      List<StoreSkillItem> items, {
      Widget? action,
    }) => KStoreSection.rows(
      title: title,
      action: action,
      itemCount: items.length,
      itemKey: (i) => ValueKey(items[i].installId),
      itemBuilder: (_, i) => _row(items[i]),
    );

    return [
      if (data.skillRepoCount == 0)
        const KStoreSection.rows(
          title: '',
          itemCount: 0,
          itemBuilder: _unusedItem,
          emptyReplacement: SkillNoRepositoryCard(),
        ),
      section(
        l10n.pluginsSectionUpdates(data.updates.length),
        data.updates,
        action: TextButton(
          onPressed: _updatingAll ? null : () => unawaited(_updateAll()),
          child: Text(l10n.pluginsUpdateAll(data.updates.length)),
        ),
      ),
      section(
        l10n.pluginsSectionInstalled(data.installed.length),
        data.installed,
      ),
      section(
        l10n.pluginsSectionAvailable(data.notInstalled.length),
        data.notInstalled,
      ),
    ];
  }

  /// The flows get the page's context: a row may be scrolled away while they
  /// run.
  Widget _row(StoreSkillItem item) => SkillStoreRow(
    item: item,
    onOpen: () => unawaited(context.push(SkillPaths.page(item.installId))),
    onUpdate: () => unawaited(
      updateSkill(context, _ops, installId: item.installId, name: item.name),
    ),
    onRemove: () => unawaited(
      removeSkill(
        context,
        _ops,
        installId: item.installId,
        name: item.name,
        onConfirmed: () {},
      ),
    ),
  );
}

Widget _unusedItem(BuildContext _, int _) => const SizedBox.shrink();
