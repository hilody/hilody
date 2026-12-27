import 'dart:ui' show lerpDouble;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../../ai/state/chat_return.dart';
import '../../ai/ui/chat_return.dart';
import '../../extension/state/extension_providers.dart';
import '../../extension/state/registry_entries.dart';
import '../../library/state/browse/selection_providers.dart';
import '../../library/ui/selection/selection_bar.dart';
import '../../playback/state/now_playing_panel.dart';
import '../../playback/domain/small_player.dart';
import '../../playback/state/playback_providers.dart';
import '../../playback/state/small_player_providers.dart';
import '../../playback/ui/mini_player.dart';
import '../../playback/ui/mini_player_vertical.dart';
import '../../screens/plugins/plugin_paths.dart';
import '../../screens/plugins/web/web_page_host.dart';
import '../../screens/search/state/search_focus.dart';
import '../state/card_slot.dart';
import '../state/mobile_sidebar_state.dart';
import 'back_swipe_gate.dart';
import 'chat_host_shell.dart';
import 'dock_fold.dart';
import 'stable_back_listener.dart';
import 'dock_geometry.dart' show dockGap, dockHasBar, dockStripHeight;
import 'leave_branch.dart';
import 'mobile_dock.dart';
import 'mobile_player_panel.dart';
import 'mobile_player_panel_layers.dart'
    show panelBottomBarSlideKey, panelPageBehindScaleKey;
import 'mobile_push_layout.dart';
import 'mobile_sidebar.dart';
import 'nav_groups.dart';

/// Id of the nav item the mobile header's Search button opens.
const String searchNavId = 'search';

/// Phone and tablet layout: the page runs to the bottom edge behind a floating
/// dock (selection panel, mini player, icon-only bar), with a push sidebar
/// behind the content.
class MobileShell extends ConsumerStatefulWidget {
  const MobileShell({
    super.key,
    required this.navigationShell,
    required this.items,
    this.sidebarItems = const [],
    this.selectionBar = const LibrarySelectionBar(docked: true),
    this.onOpenNowPlaying,
    this.onOpenQueue,
  });

  final StatefulNavigationShell navigationShell;

  /// Shell branches in branch order: the tabs plus non-tab branches such as
  /// Settings (pushed pages are not branches).
  final List<NavItem> items;

  /// Every nav item in nav order; the sidebar lists those with `sidebar`.
  final List<NavItem> sidebarItems;

  /// Slot at the top of the dock (above the mini player). The library's
  /// selection bar; replaceable so the shell can be tested with a stand-in.
  final Widget selectionBar;

  /// Mini player: tap. Null opens the player panel.
  final VoidCallback? onOpenNowPlaying;

  /// Mini player: long press. Null opens the queue.
  final VoidCallback? onOpenQueue;

  @override
  ConsumerState<MobileShell> createState() => _MobileShellState();
}

class _MobileShellState extends ConsumerState<MobileShell>
    with SingleTickerProviderStateMixin {
  final _dockRoom = DockRoom();

  /// Runs when the dock comes back from a page without it.
  late final _arrive = AnimationController(
    vsync: this,
    duration: KMotion.dockArrive,
    value: 1,
  );
  late final _arrival = CurvedAnimation(
    parent: _arrive,
    curve: KMotion.dockArriveCurve,
  );

  /// Whether the last build was on a page below Settings, and had the strip.
  bool _onChild = false;
  bool _hadStrip = false;

  /// The strip was on the page left: it does not arrive again.
  bool _stripStays = false;

  final _panelKey = GlobalKey<MobilePlayerPanelState>();
  final _cardKey = GlobalKey();
  final _verticalKey = GlobalKey<MiniPlayerVerticalState>();
  final _pageSnapshot = SnapshotController();

  /// Location each branch last showed.
  final Map<int, String> _branchLocations = {};

  late final CardSlot _cardSlot;

  /// The card's place is on screen: not below Settings, the keyboard down and
  /// no page over the shell.
  bool _cardWouldShow() =>
      !_onChild &&
      MediaQuery.viewInsetsOf(context).bottom == 0 &&
      (ModalRoute.of(context)?.isCurrent ?? true);

  @override
  void dispose() {
    if (_cardSlot.shows == _cardWouldShow) _cardSlot.shows = null;
    _arrival.dispose();
    _arrive.dispose();
    _pageSnapshot.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _cardSlot = ref.read(cardSlotProvider)..shows = _cardWouldShow;
    if (ref.read(nowPlayingPanelProvider).open &&
        ref.read(mobileSidebarOpenProvider)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) ref.read(mobileSidebarOpenProvider.notifier).close();
      });
    }
  }

  StatefulNavigationShell get navigationShell => widget.navigationShell;
  List<NavItem> get items => widget.items;
  List<NavItem> get sidebarItems => widget.sidebarItems;
  Widget get selectionBar => widget.selectionBar;
  VoidCallback? get onOpenNowPlaying => widget.onOpenNowPlaying;
  VoidCallback? get onOpenQueue => widget.onOpenQueue;

  /// Runs [navigate] after dropping the Settings pages pushed into the tab
  /// being left (see [leaveBranch]): one rule for every exit through the nav.
  void _leaveThen(BuildContext context, VoidCallback navigate) {
    final from = navigationShell.currentIndex;
    leaveBranch(
      context,
      GoRouter.of(context),
      from < items.length ? items[from] : null,
      items,
      () {
        if (context.mounted) navigate();
      },
    );
  }

  void _goBranch(
    BuildContext context,
    int branch, {
    bool initialLocation = false,
  }) => _leaveThen(
    context,
    () => navigationShell.goBranch(branch, initialLocation: initialLocation),
  );

  void _select(
    BuildContext context,
    WidgetRef ref,
    NavItem item,
    String? current,
    String location,
  ) {
    ref.read(mobileSidebarOpenProvider.notifier).close();
    // The highlighted item at its root page only closes the sidebar; with a
    // detail over it (pushed or gone to, under the item's path, so the item
    // stays highlighted) it goes back to the root.
    if (item.id == current && _atItemRoot(item, location)) return;
    final onSelect = item.onSelect;
    if (onSelect != null) {
      onSelect(context);
    } else if (item.pushed) {
      context.push(item.path);
    } else if (item.parentId != null) {
      _leaveThen(context, () => context.go(item.path));
    } else {
      final branch = items.indexOf(item);
      if (branch >= 0) _goBranch(context, branch, initialLocation: true);
    }
  }

  /// Whether the visible page is [item]'s own root: at its path and with no
  /// page pushed over it on the current branch.
  bool _atItemRoot(NavItem item, String location) {
    final atPath = item.parentId != null
        ? location == item.path
        : item.atRoot(location);
    final pushed =
        _branchNavigator(navigationShell.currentIndex)?.canPop() ?? false;
    return atPath && !pushed;
  }

  /// The navigator of the branch at [index] (null before it is built).
  NavigatorState? _branchNavigator(int index) =>
      navigationShell.route.branches[index].navigatorKey.currentState;

  /// Whether Back is the shell's to end, not the branch navigator's: in a tab
  /// other than Home, at one of its roots, or inside it with no page to pop
  /// (a detail opened with `go`).
  bool _leavesTab(int home, String location) {
    final current = navigationShell.currentIndex;
    if (home < 0 || current == home || current >= items.length) return false;
    final item = items[current];
    if (item.atRoot(location)) return true;
    return item.containsLocation(location) &&
        !(_branchNavigator(current)?.canPop() ?? false);
  }

  /// The shell ends Back for every tab, in this order (it acts only while the
  /// shell is the top route; the sidebar, a deeper listener, sees Back first):
  ///
  /// 1. The branch navigator pops first: an open filter or popover (a
  ///    `PopScope(canPop: false)`), a Folders level, a pushed page.
  /// 2. In a tab other than Home: at a root the tab goes to Home; inside the
  ///    tab (a page opened with `go`) it goes to the tab's own page (Library
  ///    redirects to its last list).
  /// 3. At Home the app exits. This is done here, not left to the system: a
  ///    hidden branch that still has a pushed page keeps go_router's Back
  ///    claim, which would swallow Back at Home.
  Future<bool> _onBack(BuildContext context, WidgetRef ref) async {
    // Covered by a route, or by the web page over the whole app.
    if (ModalRoute.of(context)?.isCurrent == false ||
        !TickerMode.valuesOf(context).enabled) {
      return false;
    }
    if (_panelKey.currentState?.handleBack() ?? false) return true;
    // Settings opened from the phone chat: Back shows the chat again, before
    // the branch navigator pops its own pages.
    if (returnToChatIfPending(ref, GoRouter.of(context))) return true;
    final home = items.indexWhere((i) => i.path == '/');
    final current = navigationShell.currentIndex;
    if (home < 0 || current >= items.length) return false;
    final location = GoRouterState.of(context).uri.path;
    final router = GoRouter.of(context);
    final item = items[current];
    final atHome = current == home;
    if (!atHome && !item.containsLocation(location)) return false;
    final popped =
        await (_branchNavigator(current)?.maybePop() ?? Future.value(false));
    if (popped || !context.mounted || navigationShell.currentIndex != current) {
      return true;
    }
    if (atHome) {
      // The engine can outlive the screen (playback), a page's view cannot.
      await WebPageHost.maybeOf(context)?.close();
      await SystemNavigator.pop();
    } else if (item.atRoot(location)) {
      navigationShell.goBranch(home, initialLocation: true);
    } else {
      router.go(item.path);
    }
    return true;
  }

  SnackBarThemeData _snackBarAboveDock(SnackBarThemeData theme) => theme
      .copyWith(insetPadding: const EdgeInsets.fromLTRB(15, 5, 15, dockGap));

  @override
  Widget build(BuildContext context) {
    ref.listen(nowPlayingPanelProvider.select((s) => s.open), (_, open) {
      if (open && ref.read(mobileSidebarOpenProvider)) {
        ref.read(mobileSidebarOpenProvider.notifier).close();
      }
    });
    final l10n = AppLocalizations.of(context);
    final hasTrack = ref.watch(hasCurrentTrackProvider);
    final barActions = ref.watch(extensionRegistryProvider).topBarActions;
    final location = GoRouterState.of(context).uri.path;
    _branchLocations[navigationShell.currentIndex] = location;
    final listed = [
      for (final i in sidebarItems)
        if (i.sidebar) i,
    ];
    final settings = sidebarItems.where((i) => i.footer).firstOrNull;
    // Settings' root is a tab like the others, the pages below it (pushed from
    // any tab; [location] follows a push) have no dock. Neither has tab-style
    // header actions.
    final inSettings = settings != null && settings.containsLocation(location);
    final settingsRoot = inSettings && location == settings.path;
    final settingsChild = inSettings && !settingsRoot;
    final current = selectedNavId(listed, location);
    final homeBranch = items.indexWhere((i) => i.path == '/');
    // Branch index of each tab; items that are not tabs have no bar entry.
    // Bar order follows `mobileOrder`; ties keep branch order (stable sort).
    final tabs =
        [
          for (var i = 0; i < items.length; i++)
            if (items[i].mobileTab) i,
        ]..sort((a, b) {
          final byOrder = items[a].mobileOrder.compareTo(items[b].mobileOrder);
          return byOrder != 0 ? byOrder : a.compareTo(b);
        });
    // The footer item (Settings) is highlighted only at its root page.
    final currentItem = navigationShell.currentIndex < items.length
        ? items[navigationShell.currentIndex]
        : null;
    final selected = settingsRoot
        ? tabs.indexWhere((i) => items[i].footer)
        : currentItem != null && currentItem.footer
        ? -1
        : tabs.indexOf(navigationShell.currentIndex);
    final searchBranch = items.indexWhere((i) => i.id == searchNavId);
    final sidebarOpen = ref.watch(mobileSidebarOpenProvider);
    // Dock blocks. A song (one condition for the dock and the card) shows the
    // mini player.
    // As a floating pill the small player is not in the dock.
    final showMini =
        hasTrack &&
        !settingsChild &&
        ref.watch(smallPlayerProvider) == SmallPlayer.card;
    final showSelection = ref.watch(hasSelectionProvider) && !inSettings;
    // From 600 wide (after the side insets) there is no bar: the mini player
    // takes the row and every destination is in the sidebar. Read from the
    // media here, before layout, so an empty dock is no dock.
    final media = MediaQuery.of(context);
    final showBar =
        !settingsChild &&
        tabs.isNotEmpty &&
        dockHasBar(media.size.width, media.padding.left, media.padding.right);
    final webPage = KMorphSheet.hasStripOf(context);
    // A plugin's page opens web pages, so it keeps the strip to shrink into.
    final hasStrip =
        webPage && (!settingsChild || PluginPaths.isPluginPage(location));
    final dockIsEmpty = !(showSelection || showMini || showBar || hasStrip);
    if (_onChild && !settingsChild) {
      _stripStays = _hadStrip;
      if (!MediaQuery.disableAnimationsOf(context)) _arrive.forward(from: 0);
    }
    _onChild = settingsChild;
    _hadStrip = hasStrip;
    // An expanded selection panel answers Back by collapsing (its own
    // listener); the shell claims Back too so predictive back reaches it.
    final panelExpanded =
        showSelection &&
        ref.watch(librarySelectionProvider.select((s) => s.expanded));
    final shellTakesBack =
        chatReturnAt(ref.watch(chatReturnProvider), location) ||
        _leavesTab(homeBranch, location);
    // With predictive back enabled Android hands Back to Flutter only when the
    // framework says it can handle it, and no navigator can pop at a branch
    // root or at a page opened with `go`. The PopScope makes the route report
    // that; the listener below answers first on a normal Back, so the action
    // never runs twice.
    return PopScope(
      // A minimised web page is closed before Back at Home leaves the app.
      canPop: !(shellTakesBack || sidebarOpen || panelExpanded || webPage),
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (sidebarOpen) {
          ref.read(mobileSidebarOpenProvider.notifier).close();
        } else if (_panelKey.currentState?.handleBack() ?? false) {
          return;
        } else if (panelExpanded) {
          ref.read(librarySelectionProvider.notifier).setExpanded(false);
        } else {
          _onBack(context, ref);
        }
      },
      child: StableBackListener(
        onBack: () => _onBack(context, ref),
        child: PageHeaderScope(
          leading: const _MenuButton(),
          trailing: [
            if (!inSettings)
              KIconButton(
                icon: KIcons.ai,
                tooltip: l10n.appAiChat,
                onPressed: () => openChatPage(GoRouter.of(context)),
              ),
            if (!inSettings)
              for (final a in barActions) a.builder(context),
          ],
          // The header's Search button: opens the Search branch as it was left
          // (no reset), its field taking the focus again. Not on that branch
          // itself, not in Settings.
          rootTrailing: [
            if (searchBranch >= 0 &&
                !inSettings &&
                navigationShell.currentIndex != searchBranch)
              KIconButton(
                icon: items[searchBranch].icon,
                tooltip: items[searchBranch].label(context),
                onPressed: () => _leaveThen(context, () {
                  navigationShell.goBranch(searchBranch);
                  ref.read(searchFocusProvider.notifier).bump();
                }),
              ),
          ],
          child: MobilePushLayout(
            sidebar: MobileSidebar(
              key: ValueKey(
                ref.read(mobileSidebarOpenProvider.notifier).openings,
              ),
              items: listed,
              selectedId: current,
              onSelect: (item) =>
                  _select(context, ref, item, current, location),
            ),
            content: MobilePlayerPanel(
              key: _panelKey,
              cardKey: _cardKey,
              verticalKey: _verticalKey,
              child: DockFold(
                // Only over the bar, with the keyboard down, no screen reader
                // and no web page over the app.
                enabled:
                    showBar &&
                    !media.accessibleNavigation &&
                    media.viewInsets.bottom == 0 &&
                    !KMorphSheet.isUpOf(context),
                distance:
                    KLayout.bottomBar +
                    dockGap +
                    (hasStrip ? dockStripHeight + dockGap : 0),
                page: (location, hasStrip),
                onFold: () => ref
                    .read(librarySelectionProvider.notifier)
                    .setExpanded(false),
                child: SnackBarTheme(
                  // A SnackBar sits exactly one dock gap above the dock; only this
                  // shell's scaffold, so pages above it keep Material's margin.
                  // Only the SnackBar data is captured by the sheets and dialogs
                  // opened from a page, so they keep following the app theme.
                  data: _snackBarAboveDock(SnackBarTheme.of(context)),
                  child: Scaffold(
                    extendBody: true,
                    // Pages stay clear of the status bar and the cutout; their
                    // ground may paint behind both.
                    body: DockBodyPadding(
                      room: _dockRoom,
                      systemBottom: media.padding.bottom,
                      child: Builder(
                        builder: (panelCtx) {
                          final body = RepaintBoundary(
                            child: ClipRect(
                              child: KPageBleed(
                                insets: MediaQuery.paddingOf(context)
                                    .copyWith(bottom: 0),
                                child: KBackSwipeHost(
                                  canSwipe: () => mobileAllowsSwipeBack(
                                    ref,
                                    GoRouter.of(context),
                                    panelMounted: !inSettings,
                                  ),
                                  child: SafeArea(
                                    bottom: false,
                                    child: DockFoldScrolls(
                                      child: navigationShell,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                          final progress = MobilePlayerPanel.maybeProgressOf(
                            panelCtx,
                          );
                          if (progress == null) return body;
                          return AnimatedBuilder(
                            animation: progress,
                            child: SnapshotWidget(
                              controller: _pageSnapshot,
                              mode: SnapshotMode.permissive,
                              child: body,
                            ),
                            builder: (context, child) {
                              final reduced = MediaQuery.disableAnimationsOf(
                                context,
                              );
                              final value = progress.value;
                              // Disabling at each stop releases the raster so the
                              // next move starts with the current page.
                              _pageSnapshot.allowSnapshotting =
                                  !reduced &&
                                  value > 0 &&
                                  value < 2 &&
                                  value != 1;
                              final t = value.clamp(0.0, 1.0);
                              final scale = reduced
                                  ? 1.0
                                  : lerpDouble(
                                      1.0,
                                      KPanelFeel.pageBehindMinScale,
                                      t,
                                    )!;
                              return Transform.scale(
                                key: panelPageBehindScaleKey,
                                scale: scale,
                                alignment: Alignment.center,
                                child: child,
                              );
                            },
                          );
                        },
                      ),
                    ),
                    // Null below Settings, and wide with no song, selection or bar: an
                    // empty dock would take the system inset away from the page.
                    bottomNavigationBar: dockIsEmpty
                        ? null
                        // The floating pill stands above the dock.
                        : KFloatingFloor(
                            child: DockSlot(
                              room: _dockRoom,
                              child: DockFoldTouches(
                                child: MobileDock(
                                  arrival: _arrival,
                                  stripStays: _stripStays,
                                  hidden:
                                      MediaQuery.viewInsetsOf(context).bottom >
                                      0,
                                  topInset: MediaQuery.paddingOf(context).top,
                                  miniPlayerHeight: MiniPlayer.height,
                                  selection: inSettings ? null : selectionBar,
                                  selectionShown: showSelection,
                                  strip: hasStrip ? const KMorphStrip() : null,
                                  miniPlayer: showMini
                                      ? Builder(
                                          builder: (panelCtx) => MiniPlayer(
                                            flight: panelCtx
                                                .findAncestorStateOfType<
                                                  MobilePlayerPanelState
                                                >()!
                                                .miniFlight,
                                            onOpen:
                                                onOpenNowPlaying ??
                                                () => _panelKey.currentState
                                                    ?.goTo(1),
                                            onOpenQueue:
                                                onOpenQueue ??
                                                () => _panelKey.currentState
                                                    ?.goTo(2),
                                            onPullUp: () =>
                                                _panelKey.currentState
                                                    ?.startDrag() ??
                                                KPullDrag.dead,
                                            cardKey: _cardKey,
                                            verticalKey: _verticalKey,
                                            hidden: MobilePlayerPanel.maybeUpOf(
                                              panelCtx,
                                            ),
                                          ),
                                        )
                                      : null,
                                  bottomBar: showBar
                                      ? Builder(
                                          builder: (panelCtx) {
                                            final bar = KBottomBar(
                                              selectedIndex: selected < 0
                                                  ? null
                                                  : selected,
                                              onSelected: (tab) {
                                                final item = items[tabs[tab]];
                                                // The footer item (Settings) opens its root
                                                // like it does from the sidebar.
                                                if (item.footer) {
                                                  _select(
                                                    context,
                                                    ref,
                                                    item,
                                                    current,
                                                    location,
                                                  );
                                                } else {
                                                  _goBranch(
                                                    context,
                                                    tabs[tab],
                                                    initialLocation:
                                                        tab == selected ||
                                                        leftOnChildItem(
                                                          listed,
                                                          item,
                                                          _branchLocations[tabs[tab]],
                                                        ),
                                                  );
                                                }
                                              },
                                              items: [
                                                for (final branch in tabs)
                                                  KBottomBarItem(
                                                    icon: items[branch].icon,
                                                    selectedIcon: items[branch]
                                                        .selectedIcon,
                                                    label: items[branch].label(
                                                      context,
                                                    ),
                                                  ),
                                              ],
                                            );
                                            final progress =
                                                MobilePlayerPanel.maybeProgressOf(
                                                  panelCtx,
                                                );
                                            if (progress == null) return bar;
                                            return AnimatedBuilder(
                                              animation: progress,
                                              child: bar,
                                              builder: (context, child) {
                                                final reduced =
                                                    MediaQuery.disableAnimationsOf(
                                                      context,
                                                    );
                                                final t = progress.value.clamp(
                                                  0.0,
                                                  1.0,
                                                );
                                                final dy = reduced
                                                    ? 0.0
                                                    : t *
                                                          (KLayout.bottomBar +
                                                              dockGap +
                                                              media
                                                                  .padding
                                                                  .bottom +
                                                              KSpace.x6);
                                                return Transform.translate(
                                                  key: panelBottomBarSlideKey,
                                                  offset: Offset(0, dy),
                                                  child: child,
                                                );
                                              },
                                            );
                                          },
                                        )
                                      : null,
                                ),
                              ),
                            ),
                          ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The header's menu button. Each root header builds its own and several are
/// alive at once, so it keeps its own focus node and tells the sidebar which
/// button opened it.
class _MenuButton extends ConsumerStatefulWidget {
  const _MenuButton();

  @override
  ConsumerState<_MenuButton> createState() => _MenuButtonState();
}

class _MenuButtonState extends ConsumerState<_MenuButton> {
  final _node = FocusNode(debugLabel: 'menu button');

  @override
  void dispose() {
    _node.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return KIconButton(
      icon: KIcons.sidebarToggle,
      tooltip: AppLocalizations.of(context).playbackSidebarOpen,
      focusNode: _node,
      onPressed: () =>
          ref.read(mobileSidebarOpenProvider.notifier).open(from: _node),
    );
  }
}
