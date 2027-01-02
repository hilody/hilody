import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../../ai/state/chat_return.dart';
import '../../ai/state/chat_view/page_suggestions.dart';
import '../../ai/ui/play_context_label_sync.dart';
import '../../extension/state/extension_providers.dart';
import '../../library/domain/library_tabs.dart';
import '../../library/state/library_tabs_providers.dart';
import '../../library/ui/library_browse_registration.dart';
import '../../library/ui/library_locations.dart';
import '../../library/ui/saved_queues/live_queue_row.dart';
import '../../platform/domain/system_accent.dart';
import '../../platform/state/app_wallpaper_seed.dart';
import '../../platform/state/system_accent_provider.dart';
import '../../playback/state/app_cover_seed.dart';
import '../../playback/state/now_playing_panel.dart';
import '../../playback/state/playback_providers.dart';
import '../../playback/state/player_ready.dart';
import '../../playback/state/playing_cover_colors.dart';
import '../../screens/now_playing/now_playing_path.dart';
import '../../screens/plugins/web/web_page_host.dart';
import '../state/chat_place.dart';
import '../state/minimised_items.dart';
import '../state/nav_history.dart';
import '../state/right_panel.dart';
import '../state/scan_recheck.dart';
import 'chat_host_shell.dart';
import 'chat_place_sync.dart';
import 'desktop_shell.dart';
import 'mobile_shell.dart';
import 'match_notice_listener.dart';
import 'playback_notice_listener.dart';

final _log = Logger('AppShell');

/// Frame around every page. The single place that picks Desktop or Mobile.
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  NavHistory? _history;
  ProviderSubscription<PlayingCoverColors>? _coverColors;
  ProviderSubscription<SystemAccentState>? _systemAccent;
  ProviderSubscription<List<MinimisedItem>>? _minimised;
  late final _chatPlace = ChatPlaceSync(ref);
  final _notices = GlobalKey<PlaybackNoticeListenerState>();

  /// A hand-over of the chat between the right panel and the `/chat` page.
  bool _handingOverChat = false;

  /// Layout of the previous build, to tell a window that just turned narrow
  /// from one that started narrow.
  bool? _wasMobile;

  @override
  void initState() {
    super.initState();
    // Create the player once the shell is up (both shells), so the saved
    // session and the system media controls start at launch, not on the first
    // tap on a mini player. After the first frame: building a provider with
    // side effects is not allowed while widgets build, so the shells and the
    // cover colour sync wait for the player phase and `playerCreatedProvider`
    // before this callback. The current-track and playing providers are not
    // gated that way yet.
    // The notice listener starts in the same callback, so no notice is lost
    // in between.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final player = ref.read(playerControllerProvider);
      unawaited(ref.read(playerPhaseProvider.notifier).attach(player));
      // Keeps the stored theme seed in step with the playing cover. Started
      // here, not in build: it reads the player.
      _coverColors = ref.listenManual(
        playingCoverColorsProvider,
        (_, colors) => syncAppCoverSeed(ref, colors),
        fireImmediately: true,
      );
      // Same for the wallpaper seed: it opens a platform channel or D-Bus.
      _systemAccent = ref.listenManual(
        systemAccentProvider,
        (_, accent) => syncAppWallpaperSeed(ref, accent),
        fireImmediately: true,
      );
      _notices.currentState?.start();
    });
  }

  GoRouter? _router;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final router = GoRouter.of(context);
    if (_history == null) {
      _history = NavHistory(router);
      // Keeps the list computed while a page covers the shell and its widgets
      // sleep.
      _minimised = ref.listenManual(minimisedItemsProvider, _announceNeedsUser);
      ref.listenManual(offlineTabShownProvider, (_, shown) {
        _history!.gone = shown ? null : _offlineLocation;
        if (!shown) _leaveGoneTab();
      }, fireImmediately: true);
    }
    if (!identical(router, _router)) {
      _router?.routerDelegate.removeListener(_onRoute);
      _router = router..routerDelegate.addListener(_onRoute);
      _syncChatPageLocation();
    }
  }

  /// Says once that the chat waiting in the button needs the user. One that
  /// already waited as the user left is not news.
  void _announceNeedsUser(
    List<MinimisedItem>? before,
    List<MinimisedItem> items,
  ) {
    MinimisedStatus? waiting(List<MinimisedItem>? list) => list
        ?.where((i) => i.kind == MinimisedKind.chat && i.minimised)
        .firstOrNull
        ?.status;
    final was = waiting(before);
    if (!mounted ||
        was == null ||
        was == MinimisedStatus.needsUser ||
        waiting(items) != MinimisedStatus.needsUser) {
      return;
    }
    unawaited(
      SemanticsService.sendAnnouncement(
        View.of(context),
        AppLocalizations.of(context).appMinimisedNeedsUserAnnounce,
        Directionality.of(context),
      ).catchError((Object e) {
        _log.fine('announce failed: ${e.runtimeType}');
      }),
    );
  }

  static final _offlineLocation = LibraryLocations.list(LibraryTab.offline);

  /// Moves off the Offline list when its tab is gone, only while it is the top
  /// page of the whole app: under another page, the chat included, it waits for
  /// the route change that uncovers it. Checked after the frame.
  void _leaveGoneTab() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final router = _router;
      if (!mounted || router == null || !_onOfflineList(router)) return;
      if (ref.read(offlineTabShownProvider)) return;
      router.go(
        LibraryLocations.list(ref.read(visibleLibraryTabsProvider).first),
      );
    });
  }

  bool _onOfflineList(GoRouter router) =>
      router.routerDelegate.currentConfiguration.last.matchedLocation ==
      _offlineLocation;

  /// Tells the chat which page it covers (desktop: the page beside the
  /// panel, live; phone: `nowPlayingPath` while the player panel is open, else
  /// the last page before `/chat` was pushed), so it can offer that page's
  /// chip. After the current work: a route change can arrive while the tree
  /// builds.
  void _syncChatPageLocation({bool? mobile}) {
    final router = _router;
    if (router == null) return;
    final isMobile =
        mobile ?? (mounted && FormFactor.of(context) == FormFactor.mobile);
    final panelOpen = isMobile && ref.read(nowPlayingPanelProvider).open;
    final location = panelOpen ? nowPlayingPath : pageUnderChat(router);
    if (location == null) return;
    scheduleMicrotask(() {
      if (mounted) ref.read(chatPageLocationProvider.notifier).set(location);
    });
  }

  /// A page above the phone's chat page was popped while the window is wide:
  /// the chat page is on top again and the panel takes over.
  void _onRoute() {
    final router = _router;
    if (!mounted || router == null) return;
    _syncChatPageLocation();
    // After the current work, for the same reason.
    scheduleMicrotask(() {
      if (!mounted) return;
      _chatPlace.sync(
        router,
        desktop: FormFactor.of(context) == FormFactor.desktop,
      );
    });
    if (_onOfflineList(router)) _leaveGoneTab();
    if (FormFactor.of(context) == FormFactor.desktop && chatPageOnTop(router)) {
      _chatToPanel();
    }
  }

  @override
  void dispose() {
    _router?.routerDelegate.removeListener(_onRoute);
    _coverColors?.close();
    _systemAccent?.close();
    _minimised?.close();
    _chatPlace.dispose();
    _history?.dispose();
    super.dispose();
  }

  void _onWebPage(WebPageItem? page) => ref
      .read(minimisedItemsProvider.notifier)
      .setWebPage(
        page == null
            ? null
            : (
                kind: MinimisedKind.web,
                id: page.installId,
                name: page.name,
                detail: page.detail,
                status: page.dead ? MinimisedStatus.gone : MinimisedStatus.idle,
                minimised: page.minimised,
              ),
      );

  /// The window turned narrow with the chat in the right panel: the page
  /// takes over (panel closed, `/chat` pushed). Once per change, after the
  /// frame.
  void _chatToPage() {
    if (_handingOverChat) return;
    _handingOverChat = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _handingOverChat = false;
      if (!mounted || FormFactor.of(context) != FormFactor.mobile) return;
      if (ref.read(rightPanelProvider) != RightPanelKind.chat) return;
      ref.read(rightPanelProvider.notifier).close();
      openChatPage(GoRouter.of(context));
    });
  }

  /// The window is wide while `/chat` is the top page: the panel takes over
  /// (page popped, chat shown in the panel).
  void _chatToPanel() {
    if (_handingOverChat) return;
    _handingOverChat = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _handingOverChat = false;
      if (!mounted || FormFactor.of(context) != FormFactor.desktop) return;
      final router = GoRouter.of(context);
      if (!chatPageOnTop(router)) return;
      if (router.canPop()) {
        router.pop();
      } else {
        router.go('/');
      }
      ref.read(rightPanelProvider.notifier).show(RightPanelKind.chat);
    });
  }

  /// Keeps one chat: a window that turned narrow moves the panel's chat to
  /// the page, one that turned wide moves the page's chat to the panel. A
  /// window that starts narrow with the panel saved open on the chat just
  /// closes the panel: the phone does not open the chat by itself.
  void _syncChatPlace(bool mobile) {
    final wasMobile = _wasMobile;
    _wasMobile = mobile;
    final panelOnChat = ref.read(rightPanelProvider) == RightPanelKind.chat;
    if (mobile) {
      if (!panelOnChat) return;
      if (wasMobile == false) {
        _chatToPage();
      } else {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) ref.read(rightPanelProvider.notifier).close();
        });
      }
    } else {
      // No phone chat to come back to on the desktop shell, and a minimised
      // one is dropped. A chat page still up is left to the route change.
      final gone = switch (ref.read(chatPlaceProvider)) {
        ChatPlace.leaving || ChatPlace.minimised => true,
        ChatPlace.away || ChatPlace.open => false,
      };
      if (gone || ref.read(chatReturnProvider) != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          ref.read(chatReturnProvider.notifier).clear();
          if (gone) ref.read(chatPlaceProvider.notifier).putAway();
        });
      }
      if (chatPageOnTop(GoRouter.of(context))) _chatToPanel();
    }
  }

  @override
  Widget build(BuildContext context) {
    final registry = ref.watch(extensionRegistryProvider);
    ref.watch(scanRecheckProvider);
    final mobile = FormFactor.of(context) == FormFactor.mobile;
    final formFactorChanged = _wasMobile != null && _wasMobile != mobile;
    _syncChatPlace(mobile);
    if (formFactorChanged) _syncChatPageLocation(mobile: mobile);
    ref.listen(nowPlayingPanelProvider.select((s) => s.open), (_, _) {
      _syncChatPageLocation(mobile: mobile);
    });
    // The Offline list is in the sidebar only while its tab exists.
    final offline = ref.watch(offlineTabShownProvider);
    final navItems = [
      for (final i in registry.navItems)
        if (offline || i.id != libraryNavId(LibraryTab.offline)) i,
    ];
    return AiPlayContextLabelSync(
      child: PlaybackNoticeListener(
        key: _notices,
        autoStart: false,
        child: MatchNoticeListener(
          child: LiveQueueScope(
            // The desktop shell has a side panel; the phone's player panel
            // opens its queue stage.
            open: () => mobile
                ? ref.read(nowPlayingPanelProvider.notifier).openQueue()
                : ref
                      .read(rightPanelProvider.notifier)
                      .show(RightPanelKind.queue),
            // Above the shell switch: the web page outlives a change of layout.
            child: WebPageHost(
              // Only the phone layout has a dock to hold the minimised page.
              canMinimise: mobile,
              onChanged: _onWebPage,
              child: switch (FormFactor.of(context)) {
                FormFactor.desktop => DesktopShell(
                  navigationShell: widget.navigationShell,
                  items: navItems,
                  history: _history!,
                ),
                FormFactor.mobile => MobileShell(
                  navigationShell: widget.navigationShell,
                  items: registry.branchNavItems,
                  sidebarItems: navItems,
                ),
              },
            ),
          ),
        ),
      ),
    );
  }
}
