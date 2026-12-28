import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../playback/domain/small_player.dart';
import '../../playback/ui/current_track_cover.dart';
import '../../playback/ui/flight_source.dart';
import '../../playback/ui/small_player_swap_state.dart';
import 'now_playing_route_page.dart';

/// Now Playing as a page of its own, over pages that cover the shell and its
/// panel. It slides up and is pulled down like any pull page, and the cover
/// flies between it and the floating player.
class NowPlayingRoute extends KPullPageRoute<void> {
  NowPlayingRoute(this.router, this.coverAway);

  final GoRouter router;

  /// Told while the cover flies: the floating player is not drawn then.
  final ValueNotifier<bool> coverAway;

  /// The page's cover, where the flight lands. Nothing else of the page
  /// flies.
  final FlightSource flight = FlightSource(flies: const {FlightPiece.cover});

  bool _closing = false;
  bool _flying = false;

  bool get isClosing => _closing;

  /// Every way out ends here: closing twice does nothing, and a route with
  /// something over it is taken out instead of popping that.
  void close({bool animated = true}) {
    final navigator = this.navigator;
    if (navigator == null || !isActive || _closing) return;
    _closing = true;
    if (animated && isCurrent) {
      navigator.pop();
    } else {
      navigator.removeRoute(this);
    }
  }

  @override
  bool didPop(void result) {
    _closing = true;
    return super.didPop(result);
  }

  @override
  TickerFuture didPush() {
    final context = navigator!.context;
    if (MediaQuery.disableAnimationsOf(context)) {
      // Nothing flies, and the floating player learns of this page only after
      // the frame: unseen until then.
      final away = coverAway..value = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => away.value = false);
    }
    return super.didPush();
  }

  @override
  void install() {
    super.install();
    animation!.addListener(_fly);
  }

  /// While the cover flies, the page's own cover and the floating player are
  /// unseen: exactly one cover is drawn. Never with reduced motion.
  void _fly() {
    final context = navigator?.context;
    final flying =
        context != null &&
        !MediaQuery.disableAnimationsOf(context) &&
        !animation!.isDismissed &&
        animation!.value < 1;
    if (flying == _flying) return;
    _flying = flying;
    // In the same frame as the step that moved the page, unless the tree is
    // building.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _showFlight());
    } else {
      _showFlight();
    }
  }

  void _showFlight() {
    if (!_flying) {
      flight.show();
    } else if (!flight.hidden.value) {
      flight.hide();
    }
    coverAway.value = _flying;
  }

  @override
  void dispose() {
    animation?.removeListener(_fly);
    if (_flying) {
      // Thrown away mid-flight: the floating player must not stay unseen.
      final away = coverAway;
      WidgetsBinding.instance.addPostFrameCallback((_) => away.value = false);
    }
    flight.dispose();
    super.dispose();
  }

  /// The route right above this one; null on top.
  Route<dynamic>? _next;

  /// Whether what was opened over this route is a page of its own, whose menus
  /// and sheets do not go with this one.
  bool get hasPageAbove {
    final next = _next;
    return next != null && (next is! PopupRoute || next is KPullPageRoute);
  }

  @override
  void didChangeNext(Route<dynamic>? nextRoute) {
    super.didChangeNext(nextRoute);
    _next = nextRoute;
  }

  @override
  void didPopNext(Route<dynamic> nextRoute) {
    super.didPopNext(nextRoute);
    _next = null;
  }

  @override
  Widget buildContent(BuildContext context) => NowPlayingRoutePage(route: this);

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final page = super.buildTransitions(
      context,
      animation,
      secondaryAnimation,
      child,
    );
    final still = MediaQuery.disableAnimationsOf(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        FadeTransition(
          opacity: still
              ? kAlwaysCompleteAnimation
              : animation.drive(CurveTween(curve: const Interval(0, 0.5))),
          child: page,
        ),
        if (!still)
          Positioned.fill(
            child: IgnorePointer(
              child: ExcludeSemantics(child: _CoverFlight(route: this)),
            ),
          ),
      ],
    );
  }
}

/// The cover between the floating player and the page, while the page moves.
class _CoverFlight extends ConsumerWidget {
  const _CoverFlight({required this.route});

  final NowPlayingRoute route;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final animation = route.animation!;
    final players = ref.read(smallPlayerSwapProvider.notifier);
    return ListenableBuilder(
      listenable: Listenable.merge([animation, route.flight.hidden]),
      builder: (context, _) {
        // Drawn exactly while the page's cover is not.
        if (!route.flight.hidden.value) return const SizedBox.shrink();
        return KSharedFlight(
          progress: animation,
          layers: [
            currentCoverFlight(
              from: () => players.rectsOf(SmallPlayer.bubble)?.cover,
              // Where the page's cover is once the page has arrived.
              to: () => route.flight
                  .rectOf(FlightPiece.cover)
                  ?.shift(
                    Offset(
                      0,
                      (animation.value - 1) * MediaQuery.sizeOf(context).height,
                    ),
                  ),
              fromRadius: const BorderRadius.all(
                Radius.circular(KPillGeometry.height / 2),
              ),
              toRadius: route.flight.look?.coverRadius ?? BorderRadius.zero,
            ),
          ],
        );
      },
    );
  }
}
