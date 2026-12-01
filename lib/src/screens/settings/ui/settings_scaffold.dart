import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/router_top_location.dart';
import '../../../platform/state/settings_save_status_provider.dart';
import '../../first_run/ui/folder_sheet_states.dart';

/// Frame of every Settings page: [KPage] column, header, the save-failure
/// banner, then [children] separated by block spacing. A page with a
/// [parentPath] shows a back arrow that leads there when there is no history.
class SettingsScaffold extends ConsumerStatefulWidget {
  /// The gap between the blocks of a settings page; a page that groups blocks
  /// in one child spaces them with this.
  static const double blockGap = KSpace.x5;

  const SettingsScaffold({
    super.key,
    required this.title,
    required this.children,
    this.parentPath,
    this.pinnedBelowHeader,
    this.headerBuilder,
    this.actions = const [],
    this.spaced = true,
    this.maxWidth = KLayout.settings,
    this.buildAll = false,
    this.revealable = false,
    this.revealReady = true,
  }) : assert(
         !revealable || buildAll,
         'a lazy list cannot reveal a section it has not built',
       );

  final String title;
  final List<Widget> children;

  /// Where the header back arrow goes when the page was opened directly.
  /// Null on the root, which has no arrow of its own.
  final String? parentPath;

  /// Stays fixed under the header while [children] scroll (a search field).
  /// Null keeps the whole page in one scroll view, header included.
  final Widget? pinnedBelowHeader;

  /// Draws the header instead of the standard one (a title that changes while
  /// the page scrolls). It gets the back action (null on a root page) and the
  /// header stays fixed while [children] scroll, like with
  /// [pinnedBelowHeader]. [title] and [actions] are not used then.
  final Widget Function(BuildContext context, VoidCallback? onBack)?
  headerBuilder;

  /// Buttons at the end of the header (a filter and a ⋮ menu).
  final List<Widget> actions;

  /// True puts block spacing between [children]. A long list that is its own
  /// list items (one per row) sets false and draws its own gaps.
  final bool spaced;

  /// Content width cap on wide windows; only a page with a card grid asks
  /// for [KLayout.settingsWide].
  final double maxWidth;

  /// Keeps every child built (see [KPage.buildAll]). Only for pages with a
  /// few dozen children that must scroll to any of them.
  final bool buildAll;

  /// The page opens at a section when its location has `?section=<id>`: the
  /// [KRevealTarget] with that id scrolls into view and pulses. The query
  /// stays in the location. Needs [buildAll].
  final bool revealable;

  /// False while the content the sections depend on is still loading: the
  /// reveal waits for it, at most [kRevealWait].
  final bool revealReady;

  @override
  ConsumerState<SettingsScaffold> createState() => _SettingsScaffoldState();

  static void _back(BuildContext context, String parent) {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(parent);
    }
  }
}

class _SettingsScaffoldState extends ConsumerState<SettingsScaffold> {
  final _reveals = KRevealController();

  /// The location whose section was already handled by this page instance:
  /// the same location never reveals twice; a location without a section
  /// clears it, so a later link reveals again.
  String? _handled;

  /// Section waiting for its reveal.
  String? _pending;

  /// The settle time has passed.
  bool _settled = false;

  /// The wait for the content ran out.
  bool _capped = false;

  /// Counts the links: a newer one makes the older, still waiting one stop.
  int _generation = 0;

  /// The settle time, then the cap on the wait; one at a time.
  Timer? _timer;

  /// A reveal is scrolling: the cap timer or a late "ready" must not start a
  /// second one (a second scroll, pulse and focus request).
  bool _revealing = false;

  /// The router location of this page, or null when the page is not a
  /// go_router page (tests, catalogue): then there is no query to read.
  Uri? get _sectionUri => ModalRoute.of(context)?.settings is Page
      ? GoRouterState.of(context).uri
      : null;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!widget.revealable) return;
    final uri = _sectionUri;
    final section = uri?.queryParameters['section'];
    if (uri == null || section == null || section.isEmpty) {
      _handled = null;
      _drop();
      return;
    }
    final location = uri.toString();
    if (_handled == location) return;
    _handled = location;
    _start(section);
  }

  @override
  void didUpdateWidget(SettingsScaffold old) {
    super.didUpdateWidget(old);
    if (widget.revealReady && !old.revealReady) {
      // The sections that just became ready are built by this frame.
      final generation = _generation;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && generation == _generation) _tryReveal();
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _drop() {
    _timer?.cancel();
    _pending = null;
    _revealing = false;
    _generation++;
  }

  /// Waits for the first frame (the page may still be sliding in) and the
  /// settle time, then reveals; a page whose content is not ready waits at
  /// most [kRevealWait] more.
  void _start(String section) {
    _drop();
    final generation = _generation;
    _pending = section;
    _settled = false;
    _capped = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || generation != _generation) return;
      _timer = Timer(KMotion.focusSettle, () {
        if (!mounted || generation != _generation) return;
        _settled = true;
        _timer = Timer(kRevealWait, () {
          if (!mounted || generation != _generation) return;
          _capped = true;
          _tryReveal();
        });
        _tryReveal();
      });
    });
  }

  void _tryReveal() {
    final id = _pending;
    if (id == null || !_settled || _revealing || !mounted) return;
    if (!widget.revealReady && !_capped) return;
    // The user moved on (another tab, Back): no reveal on a hidden page.
    final here = _handled;
    if (here == null || routerTopLocation(context)?.toString() != here) {
      // Another route covers this page: when it pops, the route change
      // restarts the reveal, so the same link may reveal then. A tab switch
      // keeps the route current: keep `_handled`, or a later theme or size
      // change would start the dropped reveal with nobody asking.
      if (ModalRoute.of(context)?.isCurrent == false) _handled = null;
      _drop();
      return;
    }
    final generation = _generation;
    _revealing = true;
    unawaited(
      _reveals.reveal(id).then((found) {
        if (!mounted || generation != _generation) return;
        _revealing = false;
        // An id not built yet waits for the cap; after it, it is a no-op.
        if (found || _capped) _drop();
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final page = _page(context);
    if (!widget.revealable) return page;
    return KRevealScope(controller: _reveals, child: page);
  }

  Widget _page(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final failing = ref.watch(settingsSaveFailingProvider).value ?? false;
    final parent = widget.parentPath;
    final pinned = widget.pinnedBelowHeader;
    if (pinned != null || widget.headerBuilder != null) {
      return _pinnedLayout(context, l10n, failing, pinned);
    }
    return KPage(
      maxWidth: widget.maxWidth,
      buildAll: widget.buildAll,
      children: [
        PageHeader(
          title: widget.title,
          onBack: parent == null
              ? null
              : () => SettingsScaffold._back(context, parent),
          backTooltip: parent == null ? null : l10n.tooltipBack,
          actions: widget.actions,
        ),
        if (failing) ...[
          FolderSheetBanner(
            icon: KIcons.permissionMissing,
            isError: true,
            child: Text(l10n.settingsSaveFailed),
          ),
          const KGap(SettingsScaffold.blockGap),
        ],
        for (var i = 0; i < widget.children.length; i++) ...[
          if (widget.spaced && i > 0) const KGap(SettingsScaffold.blockGap),
          widget.children[i],
        ],
      ],
    );
  }

  Widget _pinnedLayout(
    BuildContext context,
    AppLocalizations l10n,
    bool failing,
    Widget? pinned,
  ) {
    final parent = widget.parentPath;
    final desktop = FormFactor.of(context) == FormFactor.desktop;
    final gutter = desktop ? KLayout.gutterDesktop : KLayout.gutterMobile;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: widget.maxWidth),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Material(
              color: Theme.of(context).colorScheme.surface,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: gutter),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.headerBuilder != null)
                      widget.headerBuilder!(
                        context,
                        parent == null
                            ? null
                            : () => SettingsScaffold._back(context, parent),
                      )
                    else
                      PageHeader(
                        title: widget.title,
                        onBack: parent == null
                            ? null
                            : () => SettingsScaffold._back(context, parent),
                        backTooltip: parent == null ? null : l10n.tooltipBack,
                        actions: widget.actions,
                      ),
                    ?pinned,
                    const KGap(KSpace.x2),
                  ],
                ),
              ),
            ),
            Expanded(
              child: KPage(
                maxWidth: widget.maxWidth,
                buildAll: widget.buildAll,
                children: [
                  if (failing) ...[
                    FolderSheetBanner(
                      icon: KIcons.permissionMissing,
                      isError: true,
                      child: Text(l10n.settingsSaveFailed),
                    ),
                    const KGap(SettingsScaffold.blockGap),
                  ],
                  for (var i = 0; i < widget.children.length; i++) ...[
                    if (widget.spaced && i > 0)
                      const KGap(SettingsScaffold.blockGap),
                    widget.children[i],
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One card of rows without a title, as the root page groups them.
class SettingsBlock extends StatelessWidget {
  const SettingsBlock({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      shape: KShape.of(KRadius.lg),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }
}
