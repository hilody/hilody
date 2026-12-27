import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../../foundation/ui/leave_root_pages.dart';
import '../../playback/state/now_playing_panel.dart';
import '../../playback/state/playback_providers.dart';
import '../../screens/now_playing/ui/mobile/chat_queue_sheet.dart';
import '../../screens/now_playing/ui/mobile/lyrics_screen_route.dart';
import '../../screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'now_playing_route.dart';

/// What [NowPlayingRoute] shows, and when it leaves by itself: the song is
/// over, the window turned desktop, the shell's panel opened or the shell went
/// to another page.
class NowPlayingRoutePage extends ConsumerStatefulWidget {
  const NowPlayingRoutePage({super.key, required this.route});

  final NowPlayingRoute route;

  @override
  ConsumerState<NowPlayingRoutePage> createState() => _PageState();
}

class _PageState extends ConsumerState<NowPlayingRoutePage> {
  final _scroll = KPullScrollController(debugLabel: 'nowPlayingRoute');

  /// Kept: a link of a page opened from here may be followed after this route
  /// is gone.
  late final NavigatorState _navigator;
  late final GoRouter _router = widget.route.router;
  String? _shellLocation;
  int _pages = 0;
  LyricsScreenRoute? _lyrics;

  @override
  void initState() {
    super.initState();
    _navigator = widget.route.navigator!;
    _shellLocation = _shellLocationNow();
    _pages = _router.routerDelegate.currentConfiguration.matches.length;
    _router.routerDelegate.addListener(_onRoute);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (FormFactor.of(context) == FormFactor.desktop) _closeSelf();
  }

  @override
  void dispose() {
    _router.routerDelegate.removeListener(_onRoute);
    final lyrics = _lyrics;
    if (lyrics != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        closeLyricsScreen(lyrics, animated: false);
      });
    }
    _scroll.dispose();
    super.dispose();
  }

  /// The page the shell shows under everything, or null without a shell.
  String? _shellLocationNow() {
    final first =
        _router.routerDelegate.currentConfiguration.matches.firstOrNull;
    if (first is! ShellRouteMatch) return null;
    var match = first.matches.last;
    while (match is ShellRouteMatch) {
      match = match.matches.last;
    }
    return match.matchedLocation;
  }

  /// A link of the page went to a shell page: it must not stay over it.
  void _onRoute() {
    // Still told while it slides out.
    if (!widget.route.isActive) return;
    if (_shellLocationNow() != _shellLocation) unawaited(_leave());
  }

  Future<bool> _leave() => leaveRootPages(_navigator);

  /// Leaves with the menus and sheets opened over this page; a page over it
  /// stays.
  void _closeSelf() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final route = widget.route;
      if (!mounted || !route.isActive) return;
      final lyrics = _lyrics;
      if (lyrics != null) closeLyricsScreen(lyrics, animated: false);
      // With a page pushed since, what is on top belongs to that page.
      if (!route.hasPageAbove &&
          _router.routerDelegate.currentConfiguration.matches.length ==
              _pages) {
        route.navigator?.popUntil(
          (r) => r == route || r is! PopupRoute || r is KPullPageRoute,
        );
      }
      route.close();
    });
  }

  void _openLyrics() {
    if (_lyrics?.isActive ?? false) return;
    _lyrics = showLyricsScreen(context);
  }

  @override
  Widget build(BuildContext context) {
    ref
      ..listen(hasCurrentTrackProvider, (_, has) {
        if (!has) _closeSelf();
      })
      // Whatever asked the shell for its panel wants it on screen.
      ..listen(nowPlayingPanelProvider.select((s) => s.open), (_, open) {
        if (!open) return;
        final navigator = widget.route.navigator;
        widget.route.close(animated: false);
        if (navigator != null) unawaited(leaveRootPages(navigator));
      });
    final route = widget.route;
    // The panel opening closes this page first (the listener above).
    assert(
      route.isClosing || !ref.read(nowPlayingPanelProvider).open,
      'two Now Playing pages at once',
    );
    KPullDrag startPull() => KPullPageRoute.startPullOf(context);
    return Semantics(
      scopesRoute: true,
      namesRoute: true,
      explicitChildNodes: true,
      label: AppLocalizations.of(context).playbackNowPlaying,
      onDismiss: route.close,
      child: KModalEscScope(
        onDismiss: route.close,
        child: KPullScope(
          onStart: startPull,
          pulling: KPullPageRoute.pullingOf(context),
          child: PrimaryScrollController(
            controller: _scroll,
            child: MobileNowPlaying(
              scrollController: _scroll,
              flight: route.flight,
              onClose: route.close,
              beforeNavigate: _leave,
              onQueue: () => unawaited(
                showChatQueueSheet(context, beforeNavigate: _leave),
              ),
              onOpenLyrics: _openLyrics,
            ),
          ),
        ),
      ),
    );
  }
}
