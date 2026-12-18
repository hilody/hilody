import 'dart:async';

import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../settings/ui/settings_scaffold.dart';

/// Shared page frame for catalog stores (Kho plugin, Cửa hàng skin, and
/// future stores):
/// - header with back arrow, title, Lọc icon button (with a `primary` dot
///   when [filterDiffers]), and ⋮ menu button;
/// - pinned search field with ✕ (omitted when [showSearch] is false);
/// - mobile pull-to-refresh at the top of the list (the same refresh flow as
///   ⋮ › Làm mới tất cả: shows [refreshingMessage] while running, then a
///   SnackBar with [refreshedMessage] when done);
/// - optional repository error [banner];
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
    this.banner,
    this.onRefreshAll,
    this.refreshingMessage,
    this.refreshedMessage,
    this.loading = false,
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

  /// Repository error or offline notice placed above the list.
  final Widget? banner;

  /// Refreshes all repositories. Null disables mobile pull-to-refresh (when
  /// there are no repositories).
  final Future<void> Function()? onRefreshAll;

  /// Live-region row shown while [onRefreshAll] is running ("Đang làm mới N
  /// repository…").
  final String? refreshingMessage;

  /// SnackBar shown after [onRefreshAll] finishes ("Đã làm mới N repository.").
  final String? refreshedMessage;

  final bool loading;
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
  bool _refreshing = false;
  Future<void>? _refreshFuture;

  Future<void> _runRefresh() {
    final existing = _refreshFuture;
    if (existing != null) return existing;
    final run = widget.onRefreshAll;
    if (run == null) return Future<void>.value();
    final future = _executeRefresh(run);
    _refreshFuture = future;
    return future;
  }

  Future<void> _executeRefresh(Future<void> Function() run) async {
    final doneMessage = widget.refreshedMessage;
    setState(() => _refreshing = true);
    var completed = false;
    try {
      await run();
      completed = true;
    } finally {
      _refreshFuture = null;
      if (mounted) setState(() => _refreshing = false);
    }
    if (completed && mounted && doneMessage != null) {
      showAppSnackBar(context, doneMessage);
    }
  }

  @override
  Widget build(BuildContext context) {
    final banner = widget.banner;
    final refreshingText = widget.refreshingMessage;
    return SettingsScaffold.slivers(
      title: widget.title,
      parentPath: widget.parentPath,
      maxWidth: widget.maxWidth,
      actions: [_filterButton(), _moreButton(context)],
      pinnedBelowHeader: widget.showSearch ? _searchField() : null,
      onRefresh: widget.onRefreshAll == null ? null : _runRefresh,
      slivers: [
        if (_refreshing && refreshingText != null)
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
      triggerRefreshAll: () => unawaited(_runRefresh()),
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
      return const [
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: KSpace.x7),
            child: Center(child: CircularProgressIndicator()),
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
