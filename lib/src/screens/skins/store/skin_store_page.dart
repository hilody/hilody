import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../foundation/async/download_progress.dart';
import '../../../plugins/domain/skins/skin_parts.dart';
import '../../../plugins/domain/skins/skin_store_models.dart';
import '../../../plugins/state/skins/skin_ops.dart';
import '../../../plugins/state/skins/skin_services_provider.dart';
import '../../../plugins/state/skins/skin_store_filter.dart';
import '../../../plugins/state/skins/skin_views_provider.dart';
import '../../../plugins/state/store_ops.dart';
import '../../../plugins/state/store_view_models.dart';
import '../../../plugins/state/update_downloads_provider.dart';
import '../../plugins/updates/update_failures.dart';
import '../../settings/settings_routes.dart';
import '../../store_frame/store_frame.dart';
import '../../store_frame/store_repo_banner.dart';
import '../parts/skin_part_screen.dart';
import 'skin_store_actions.dart';
import 'skin_store_card.dart';
import 'skin_store_empty.dart';
import 'skin_store_filter_body.dart';
import 'skin_store_menu.dart';

/// Cửa hàng skin: built on [StoreFrame] with 2-column (mobile) / 4-column
/// (desktop) preview cards grouped into Cập nhật / Đã cài / Chưa cài.
class SkinStorePage extends ConsumerStatefulWidget {
  const SkinStorePage({super.key, this.part});

  /// The part the store was opened for; the seek bar without one the app can
  /// draw.
  final String? part;

  @override
  ConsumerState<SkinStorePage> createState() => _SkinStorePageState();
}

class _SkinStorePageState extends ConsumerState<SkinStorePage> {
  final _search = TextEditingController();

  late final SkinKindFilter _home =
      SkinKindFilter.values
          .where((k) => k.part == widget.part && isDrawableSkinPart(k.part))
          .firstOrNull ??
      SkinKindFilter.seekbar;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _search.text = '';
      ref
          .read(skinStoreFilterProvider.notifier)
          .set(SkinStoreFilter(home: _home));
      unawaited(ref.read(skinOpsProvider).onOpen());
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
    final viewAsync = ref.watch(skinStoreViewProvider);
    final filter = ref.watch(skinStoreFilterProvider);
    final bannerRepos = ref.watch(skinStoreBannerReposProvider);
    final actions = ref.watch(skinStoreActionsProvider);
    final activity =
        ref.watch(skinActivityProvider).value ?? const SkinActivitySnapshot();

    ref.listen(skinStoreFilterProvider, (_, next) {
      if (next.query != _search.text) _search.text = next.query;
    });

    final data = viewAsync.value;
    final loading = !viewAsync.hasError && data == null;
    final bare = data?.isBare ?? false;
    final noMatch = data != null && data.noMatch;
    final showSections = data != null && !bare && !noMatch;
    final totalRepos = data?.totalRepoCount ?? 0;

    final footerExtent = skinStoreCardFooterExtent(context);

    return StoreFrame(
      title: l10n.skinsStoreTitle,
      parentPath: skinPartScreen(_home.part).settingsPath,
      maxWidth: double.infinity,
      searchController: _search,
      searchHint: l10n.skinsSearchHint,
      searchClearTooltip: l10n.skinsSearchClear,
      showSearch: !bare,
      onSearchChanged: (text) => ref
          .read(skinStoreFilterProvider.notifier)
          .set(ref.read(skinStoreFilterProvider).copyWith(query: text)),
      filterTooltip: l10n.skinsFilterTooltip,
      filterDiffers: filter.differsFromDefault,
      filterDiffersLabel: l10n.skinsFilterDiffersLabel,
      filterBuilder: (_, raised) => SkinStoreFilterBody(raised: raised),
      menuTooltip: l10n.skinsMenuTooltip,
      onOpenMenu:
          (context, {required viaKeyboard, required triggerRefreshAll}) {
            unawaited(
              showSkinStoreMenu(
                context,
                onInstallFromFile: actions.onInstallFromFile == null
                    ? null
                    : () => actions.onInstallFromFile!(context),
                repoCount: totalRepos,
                onRefreshAll: triggerRefreshAll,
                viaKeyboard: viaKeyboard,
              ),
            );
          },
      bannerBuilder: _bannerBuilder(
        l10n: l10n,
        data: data,
        bannerRepos: bannerRepos,
      ),
      repoCount: totalRepos,
      onRefreshAll: totalRepos == 0
          ? null
          : () => ref.read(storeOpsProvider).refreshAll(),
      onRefreshRepo: (id) => ref.read(storeOpsProvider).refresh(id),
      refreshingMessage: l10n.pluginsRefreshingRepos,
      refreshedMessage: l10n.pluginsRefreshedRepos,
      refreshOfflineMessage: l10n.pluginsRefreshOffline,
      refreshFailedMessage: l10n.pluginsRefreshFailed,
      loading: loading,
      loadingSliver: KStoreGrid(
        itemCount: 8,
        tileAspect: skinPreviewTileAspect,
        footerExtent: footerExtent,
        itemBuilder: (_, _) => const SkinStorePlaceholderCard(),
      ),
      errorMessage: viewAsync.hasError ? l10n.skinsLoadFailed : null,
      emptyCard: bare ? const SkinNoRepositoryCard() : null,
      noMatch: noMatch,
      noMatchMessage: l10n.skinsNoMatch,
      clearFiltersLabel: l10n.pluginsClearFilters,
      onClearFilters: filter.isEmpty
          ? null
          : () => ref.read(skinStoreFilterProvider.notifier).clear(),
      sections: showSections
          ? _buildSections(
              context: context,
              l10n: l10n,
              data: data,
              kinds: filter.kinds,
              activity: activity,
              actions: actions,
              footerExtent: footerExtent,
            )
          : const <KStoreSection>[],
      footer: showSections
          ? SkinStoreFooter(newerAppCount: data.needsNewerAppCount)
          : null,
    );
  }

  Widget Function(
    BuildContext context, {
    required VoidCallback triggerRefreshAll,
    required void Function(int repoId) triggerRefreshRepo,
  })?
  _bannerBuilder({
    required AppLocalizations l10n,
    required SkinStoreView? data,
    required List<RepoView> bannerRepos,
  }) {
    if (data != null && data.isOffline) {
      return (_, {required triggerRefreshAll, required triggerRefreshRepo}) =>
          KInlineNotice(
            icon: KIcons.offlineNetwork,
            tone: KInlineNoticeTone.errorFilled,
            message: l10n.skinsOfflineBanner,
            actionLabel: l10n.pluginsRetry,
            onAction: triggerRefreshAll,
          );
    }
    if (!bannerRepos.any((r) => r.errorKind != null)) return null;
    return (_, {required triggerRefreshAll, required triggerRefreshRepo}) =>
        StoreRepoBanner(
          repos: bannerRepos,
          onRetryAll: triggerRefreshAll,
          onRetryRepo: triggerRefreshRepo,
        );
  }

  List<KStoreSection> _buildSections({
    required BuildContext context,
    required AppLocalizations l10n,
    required SkinStoreView data,
    required Set<SkinKindFilter> kinds,
    required SkinActivitySnapshot activity,
    required SkinStoreActions actions,
    required double footerExtent,
  }) {
    KStoreSection gridSection({
      required String title,
      required List<SkinStoreItem> items,
      Widget? action,
    }) => KStoreSection.grid(
      title: title,
      itemCount: items.length,
      action: action,
      gridTileAspect: skinPreviewTileAspect,
      gridFooterExtent: footerExtent,
      itemKey: (i) => ValueKey(items[i].installId),
      itemBuilder: (context, i) {
        final item = items[i];
        // The part of the type being shown, the opened one first.
        final part = [_home, ...kinds]
            .where((k) => kinds.contains(k) && item.parts.contains(k.part))
            .firstOrNull
            ?.part;
        final writing = activity.updating.contains(item.installId);
        // Each card listens to its own id, not the page to every chunk.
        return Consumer(
          builder: (context, ref, _) => SkinStoreCard(
            item: item,
            part: part ?? _home.part,
            inUse: ref.watch(
              skinInUseProvider((
                part: part ?? _home.part,
                installId: item.installId,
              )),
            ),
            progress:
                ref.watch(
                  updateProgressProvider.select(
                    (s) => s.value?[item.installId],
                  ),
                ) ??
                (writing ? const DownloadProgress.installing() : null),
            error: ref.watch(
              updateFailuresProvider.select((m) => m[item.installId]),
            ),
            onCancel: () =>
                ref.read(updateDownloadsProvider).cancel(item.installId),
            onTap: () => actions.onOpenPreview?.call(context, item, part: part),
            onAction: () => switch (item.state) {
              SkinStoreItemState.updateAvailable => actions.onUpdate?.call(
                context,
                item,
              ),
              SkinStoreItemState.installed => actions.onRemove?.call(
                context,
                item,
              ),
              SkinStoreItemState.notInstalled ||
              SkinStoreItemState.needsNewerApp => actions.onOpenPreview?.call(
                context,
                item,
                part: part,
              ),
            },
          ),
        );
      },
    );

    return [
      if (data.skinRepoCount == 0)
        const KStoreSection.rows(
          title: '',
          itemCount: 0,
          itemBuilder: _unusedItem,
          emptyReplacement: SkinNoRepositoryCard(),
        ),
      if (data.updates.isNotEmpty)
        gridSection(
          title: l10n.skinsSectionUpdates(data.updates.length),
          items: data.updates,
          action: TextButton(
            onPressed: activity.updateAll.running || actions.onUpdateAll == null
                ? null
                : () => actions.onUpdateAll!(context),
            child: Text(l10n.skinsUpdateAll(data.updates.length)),
          ),
        ),
      if (data.installed.isNotEmpty)
        gridSection(
          title: l10n.skinsSectionInstalled(data.installed.length),
          items: data.installed,
        ),
      if (data.notInstalled.isNotEmpty)
        gridSection(
          title: l10n.skinsSectionNotInstalled(data.notInstalled.length),
          items: data.notInstalled,
        ),
    ];
  }
}

Widget _unusedItem(BuildContext _, int _) => const SizedBox.shrink();
