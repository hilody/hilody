import 'dart:async';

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
  NowPlayingRoute(this.router);

  final GoRouter router;

  /// The page's cover, where the flight lands.
  final FlightSource flight = FlightSource();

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
  void install() {
    super.install();
    animation!.addListener(_fly);
  }

  /// The page's own cover is unseen while the flying one stands in for it.
  void _fly() {
    final flying = animation!.value < 1;
    if (flying == _flying) return;
    _flying = flying;
    // The first tick may come while the tree builds.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_flying) {
        if (!flight.hidden.value) flight.hide();
      } else {
        flight.show();
      }
    });
  }

  @override
  void dispose() {
    animation?.removeListener(_fly);
    flight.dispose();
    super.dispose();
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
    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) {
        final value = animation.value;
        if (value >= 1 || value <= 0) return const SizedBox.shrink();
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
