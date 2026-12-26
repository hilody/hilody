import 'dart:async';

import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../../plugins/domain/install/repo_results.dart';
import '../plugins/common/plugin_labels.dart';
import '../settings/ui/settings_scaffold.dart';

/// Shared page frame for catalog stores (Kho plugin, Cửa hàng skin, and
/// future stores):
/// - header with back arrow, title, Lọc icon button (with a `primary` dot
///   when [filterDiffers]), and ⋮ menu button;
/// - pinned search field with ✕ (omitted when [showSearch] is false);
/// - mobile pull-to-refresh at the top of the list (the same refresh flow as
///   ⋮ › Làm mới tất cả and banner Thử lại: shows [refreshingMessage] while
///   running, then a SnackBar from the per-repo results when done);
/// - optional repository error [bannerBuilder];
/// - loading / error / [emptyCard] / [noMatch] / [sections] (rows or responsive
///   card grid, hiding empty sections) + [footer].
class StoreFrame extends StatefulWidget {
  const StoreFrame({
    super.key,
    required this.title,
    required this.parentPath,
    required this.searchController,
    required this.searchHint,
    required this.searchClearTooltip,
    required this.onSearchChanged,
    required this.filterTooltip,
    required this.filterDiffers,
    required this.filterDiffersLabel,
    required this.filterBuilder,
    required this.menuTooltip,
    required this.onOpenMenu,
    this.showSearch = true,
    this.maxWidth = KLayout.settings,
    this.bannerBuilder,
    this.repoCount = 0,
    this.onRefreshAll,
    this.onRefreshRepo,
    this.refreshingMessage,
    this.refreshedMessage,
    this.refreshOfflineMessage,
    this.refreshFailedMessage,
    this.loading = false,
    this.loadingSliver,
    this.errorMessage,
    this.emptyCard,
    this.noMatch = false,
    this.noMatchMessage,
    this.clearFiltersLabel,
    this.onClearFilters,
    this.sections = const [],
    this.footer,
  });

  final String title;
  final String? parentPath;
  final TextEditingController searchController;
  final String searchHint;
  final String searchClearTooltip;
  final ValueChanged<String> onSearchChanged;

  /// False hides the pinned search field (a bare store with no repository and
  /// nothing installed).
  final bool showSearch;

  final String filterTooltip;
  final bool filterDiffers;
  final String filterDiffersLabel;

  /// Builds the body of the Lọc sheet (`raised: false` on mobile) or anchored
  /// panel (`raised: true` on desktop).
  final Widget Function(BuildContext context, bool raised) filterBuilder;

  final String menuTooltip;

  /// Opens the ⋮ menu. Passes [triggerRefreshAll] so "Làm mới tất cả" runs the
  /// exact same refresh flow (refreshing row + SnackBar) as pull-to-refresh.
  final void Function(
    BuildContext context, {
    required bool viaKeyboard,
    required VoidCallback triggerRefreshAll,
  })
  onOpenMenu;

  final double maxWidth;

  /// Builds the repository error or offline notice placed above the list.
  /// Passes [triggerRefreshAll] and [triggerRefreshRepo] so Retry uses the
  /// frame's refresh flow (refreshing row + SnackBar).
  final Widget Function(
    BuildContext context, {
    required VoidCallback triggerRefreshAll,
    required void Function(int repoId) triggerRefreshRepo,
  })?
  bannerBuilder;

  /// Repository count passed to [refreshingMessage] when refreshing all.
  final int repoCount;

  /// Refreshes all repositories and returns per-repo results. Null disables
  /// mobile pull-to-refresh (when there are no repositories).
  final Future<List<RepoRefreshResult>> Function()? onRefreshAll;

  /// Refreshes a single repository (used by a single-repository banner Retry).
  final Future<RepoRefreshResult?> Function(int repoId)? onRefreshRepo;

  /// Live-region row shown while a refresh is running ("Đang làm mới N
  /// repository…"), given the count of repositories being refreshed.
  final String Function(int count)? refreshingMessage;

  /// SnackBar shown after a refresh when at least one repository succeeded
  /// ("Đã làm mới N repository.").
  final String Function(int count)? refreshedMessage;

  /// SnackBar shown when every refreshed repository failed due to a network or
  /// timeout error ("Không làm mới được: không có kết nối mạng").
  final String? refreshOfflineMessage;

  /// SnackBar shown when every refreshed repository failed for another reason
  /// ("Không làm mới được repository nào.").
  final String? refreshFailedMessage;

  final bool loading;

  /// Optional custom sliver shown while [loading] is true (for example, the
  /// skin store's placeholder card grid). Defaults to a centred spinner.
  final Widget? loadingSliver;
  final String? errorMessage;
  final Widget? emptyCard;
  final bool noMatch;
  final String? noMatchMessage;
  final String? clearFiltersLabel;
  final VoidCallback? onClearFilters;
  final List<KStoreSection> sections;
  final Widget? footer;

  @override
  State<StoreFrame> createState() => _StoreFrameState();
}

class _StoreFrameState extends State<StoreFrame> {
  final _filterKey = GlobalKey();
  int? _refreshingCount;
  Future<void>? _refreshFuture;

  Future<void> _onPullRefresh() {
    unawaited(_runRefreshAll());
    return Future<void>.value();
  }

  Future<void> _runRefreshAll() {
    final run = widget.onRefreshAll;
    if (run == null) return Future<void>.value();
    return _runRefresh(count: widget.repoCount, run: run);
  }

  Future<void> _runRefreshRepo(int repoId) {
    final run = widget.onRefreshRepo;
    if (run == null) return Future<void>.value();
    return _runRefresh(
      count: 1,
      run: () async {
        final result = await run(repoId);
        return result == null ? const [] : [result];
      },
    );
  }

  Future<void> _runRefresh({
    required int count,
    required Future<List<RepoRefreshResult>> Function() run,
  }) {
    final existing = _refreshFuture;
    if (existing != null) return existing;
    final future = _executeRefresh(count: count, run: run);
    _refreshFuture = future;
    return future;
  }

  Future<void> _executeRefresh({
    required int count,
    required Future<List<RepoRefreshResult>> Function() run,
  }) async {
    setState(() => _refreshingCount = count);
    final List<RepoRefreshResult> results;
    try {
      results = await run();
    } finally {
      _refreshFuture = null;
      if (mounted) setState(() => _refreshingCount = null);
    }
    if (!mounted) return;
    final message = _refreshSnackBar(results);
    if (message != null) showAppSnackBar(context, message);
  }

  String? _refreshSnackBar(List<RepoRefreshResult> results) {
    if (results.isEmpty) return null;
    final ok = results.where((r) => r.error == null).length;
    if (ok > 0) return widget.refreshedMessage?.call(ok);
    final offline = results.every((r) => isNetworkFailure(r.error?.name));
    return offline ? widget.refreshOfflineMessage : widget.refreshFailedMessage;
  }

  @override
  Widget build(BuildContext context) {
    final banner = widget.bannerBuilder?.call(
      context,
      triggerRefreshAll: () => unawaited(_runRefreshAll()),
      triggerRefreshRepo: (id) => unawaited(_runRefreshRepo(id)),
    );
    final refreshingCount = _refreshingCount;
    final refreshingText = refreshingCount == null
        ? null
        : widget.refreshingMessage?.call(refreshingCount);
    return SettingsScaffold.slivers(
      title: widget.title,
      parentPath: widget.parentPath,
      maxWidth: widget.maxWidth,
      actions: [_filterButton(), _moreButton(context)],
      pinnedBelowHeader: widget.showSearch ? _searchField() : null,
      onRefresh: widget.onRefreshAll == null ? null : _onPullRefresh,
      slivers: [
        if (refreshingText != null)
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                KStoreRefreshingRow(message: refreshingText),
                const KGap(KSpace.x3),
              ],
            ),
          ),
        if (banner != null)
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [banner, const KGap(KSpace.x5)],
            ),
          ),
        ..._bodySlivers(),
      ],
    );
  }

  Widget _filterButton() => KeyedSubtree(
    key: _filterKey,
    child: KIconButton(
      icon: KIcons.filter,
      tooltip: widget.filterTooltip,
      selected: widget.filterDiffers,
      badgeDot: widget.filterDiffers,
      badgeSemanticLabel: widget.filterDiffers
          ? widget.filterDiffersLabel
          : null,
      onPressed: () => unawaited(
        showKStoreFilter(context, _filterKey, builder: widget.filterBuilder),
      ),
    ),
  );

  Widget _moreButton(BuildContext context) => KMoreButton(
    tooltip: widget.menuTooltip,
    onPressed: ({required viaKeyboard}) => widget.onOpenMenu(
      context,
      viaKeyboard: viaKeyboard,
      triggerRefreshAll: () => unawaited(_runRefreshAll()),
    ),
  );

  Widget _searchField() => KFilterField(
    controller: widget.searchController,
    hint: widget.searchHint,
    closeTooltip: widget.searchClearTooltip,
    persistent: true,
    onClose: () {},
    onChanged: widget.onSearchChanged,
  );

  List<Widget> _bodySlivers() {
    if (widget.loading) {
      return [
        widget.loadingSliver ??
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: KSpace.x7),
                child: Center(
                  child: KSpinner(
                    size: 36,
                    strokeWidth: 4,
                    label: AppLocalizations.of(context).cloudLoading,
                  ),
                ),
              ),
            ),
      ];
    }
    if (widget.errorMessage != null) {
      return [
        SliverToBoxAdapter(
          child: KInlineNotice(
            icon: KIcons.warning,
            tone: KInlineNoticeTone.errorFilled,
            message: widget.errorMessage!,
          ),
        ),
      ];
    }
    if (widget.emptyCard != null) {
      return [SliverToBoxAdapter(child: widget.emptyCard!)];
    }
    if (widget.noMatch) {
      return [
        SliverToBoxAdapter(
          child: KStoreNoMatch(
            message: widget.noMatchMessage ?? '',
            clearLabel: widget.clearFiltersLabel ?? '',
            onClear: widget.onClearFilters,
          ),
        ),
      ];
    }
    return buildKStoreSectionSlivers(widget.sections, footer: widget.footer);
  }
}
