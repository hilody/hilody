import 'package:material_ui/material_ui.dart';

import '../layout/form_factor.dart';
import '../layout/k_page_bleed.dart';
import '../theme/k_page_transitions.dart';
import '../tokens/k_motion.dart';

/// Page of a detail or sub-page route (library detail, Settings sub-pages).
///
/// Mobile slides in from the right on one smooth curve (the platform default
/// eases fast-to-slow and leaves the page below as a trailing image). Desktop
/// replaces the content area, where a slide feels heavy, so it fades in
/// quickly and out a little later. With animations off (the OS setting or the
/// app's motion setting, which installs an instant page transitions theme)
/// the durations are zero and nothing animates. The state is read when the
/// page pushes and when it pops, so toggling motion while a page is open
/// takes effect on its Back.
///
/// The page paints its own opaque `colorScheme.surface` ground, so a child that
/// draws nothing (a Settings page) never lets the page below show through. The
/// ground also covers the [KPageBleed] around the page, except for a page that
/// uses the iOS swipe transition (see [edgeSwipeBack]), which stays inside its
/// box.
///
/// With [edgeSwipeBack] the page keeps the platform's own transition on iOS
/// (the theme's page transition: slide with the left-edge swipe back, the page
/// below moving along) and still paints the opaque ground. Everywhere else the
/// flag changes nothing.
///
/// Use with go_router: `pageBuilder: (_, s) => KDetailPage(key: s.pageKey,
/// child: ...)`.
class KDetailPage extends Page<void> {
  const KDetailPage({
    required LocalKey super.key,
    required this.child,
    this.edgeSwipeBack = false,
  });

  /// Key of the surface box the page paints under its child.
  static const Key groundKey = ValueKey('k-detail-page-ground');

  final Widget child;

  /// On iOS, pop with a swipe from the left edge and use the theme's iOS
  /// transition. Default false: the page slides in without that gesture, as
  /// every other sub-page does.
  final bool edgeSwipeBack;

  @override
  Route<void> createRoute(BuildContext context) => _KDetailRoute(this);
}

/// The delegate of a Material page, taken from a throwaway route on first use.
final DelegatedTransitionBuilder? _materialDelegated = MaterialPageRoute<void>(
  builder: (_) => const SizedBox(),
).delegatedTransition;

class _KDetailRoute extends PageRoute<void> {
  _KDetailRoute(KDetailPage page) : super(settings: page);

  KDetailPage get _page => settings as KDetailPage;

  /// Animations off right now, read from the navigator's context (above the
  /// route, so it follows the live media query and theme).
  bool get _instant {
    final context = navigator?.context;
    if (context == null) return false;
    final theme = Theme.of(context);
    final builder = theme.pageTransitionsTheme.builders[theme.platform];
    return MediaQuery.disableAnimationsOf(context) ||
        (builder is KPageTransitionsBuilder && builder.instant);
  }

  /// The theme's iOS page transition when this page asked for the edge swipe
  /// and runs on iOS with motion on; null means the page's own transition.
  PageTransitionsBuilder? get _swipeBuilder {
    if (!_isSwipePage || _instant) return null;
    final theme = Theme.of(navigator!.context);
    return theme.pageTransitionsTheme.builders[TargetPlatform.iOS];
  }

  /// A page that asked for the edge swipe and runs on iOS, whether or not
  /// motion is on right now.
  bool get _isSwipePage {
    if (!_page.edgeSwipeBack) return false;
    final context = navigator?.context;
    return context != null && Theme.of(context).platform == TargetPlatform.iOS;
  }

  @override
  Duration get transitionDuration => _instant
      ? Duration.zero
      : _swipeBuilder?.transitionDuration ?? KMotion.pageIn;

  @override
  Duration get reverseTransitionDuration => _instant
      ? Duration.zero
      : _swipeBuilder?.reverseTransitionDuration ?? KMotion.pageOut;

  /// The page below gets the delegate a Material page hands it. Routes that
  /// share this delegate let the page below run its own transition, which
  /// follows the finger linearly during the swipe; the Cupertino delegate
  /// switches curve when the pop starts and makes the page below jump on
  /// release.
  @override
  DelegatedTransitionBuilder? get delegatedTransition =>
      _swipeBuilder == null ? null : _materialDelegated;

  /// A plain page takes the default of [PageRoute]: any non-dialog page route
  /// above it, but it only moves if it brings a delegated transition (its own
  /// transition ignores the secondary animation). A swipe page moves for a
  /// non-dialog route that has a delegated transition, so it stays still under
  /// a plain [KDetailPage] (which has none) and moves under another swipe page.
  @override
  bool canTransitionTo(TransitionRoute<dynamic> nextRoute) {
    if (_swipeBuilder == null) return super.canTransitionTo(nextRoute);
    final notDialog = nextRoute is! PageRoute || !nextRoute.fullscreenDialog;
    return notDialog &&
        nextRoute is ModalRoute &&
        nextRoute.delegatedTransition != null;
  }

  /// The controller reads the durations once at install: bring them up to
  /// date before each push and pop.
  void _syncDurations() {
    controller
      ?..duration = transitionDuration
      ..reverseDuration = reverseTransitionDuration;
  }

  @override
  TickerFuture didPush() {
    _syncDurations();
    return super.didPush();
  }

  @override
  bool didPop(void result) {
    _syncDurations();
    return super.didPop(result);
  }

  @override
  bool get opaque => true;

  @override
  bool get barrierDismissible => false;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  bool get maintainState => true;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    // The iOS swipe transition is clipped to the page box and starts one page
    // width away, so a ground reaching into the strips would show early and
    // vanish late: that page keeps the shell's surface in the strips. Decided
    // by platform, not by motion, so toggling motion while the page is open
    // cannot leave a stale ground.
    final bleed = _isSwipePage ? EdgeInsets.zero : KPageBleed.of(context);
    return Semantics(
      scopesRoute: true,
      explicitChildNodes: true,
      // Opaque ground that slides with the page: pages paint over translucent
      // surfaces and the page below would show through while this one moves.
      child: Stack(
        fit: StackFit.passthrough,
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: -bleed.left,
            top: -bleed.top,
            right: -bleed.right,
            bottom: -bleed.bottom,
            child: ColoredBox(
              key: KDetailPage.groundKey,
              color: Theme.of(context).colorScheme.surface,
            ),
          ),
          _page.child,
        ],
      ),
    );
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (_instant) return child;
    final swipe = _swipeBuilder;
    if (swipe != null) {
      return swipe.buildTransitions<void>(
        this,
        context,
        animation,
        secondaryAnimation,
        child,
      );
    }
    if (FormFactor.of(context) == FormFactor.desktop) {
      return FadeTransition(
        opacity: CurvedAnimation(
          parent: animation,
          curve: const Interval(0, 0.55, curve: Curves.easeOut),
          reverseCurve: const Interval(0.5, 1, curve: Curves.easeIn),
        ),
        child: child,
      );
    }
    // One whole screen, not one page: the ground also covers the strips beside
    // the page and would otherwise start (and end) partly in view.
    final sides = KPageBleed.of(context).horizontal;
    final screen = MediaQuery.sizeOf(context).width;
    final from = sides > 0 && screen > sides ? screen / (screen - sides) : 1.0;
    return SlideTransition(
      position: Tween(begin: Offset(from, 0), end: Offset.zero).animate(
        CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        ),
      ),
      child: child,
    );
  }
}
