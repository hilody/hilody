import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../../playback/state/now_playing_panel.dart';
import '../../playback/state/playback_providers.dart';
import '../../playback/state/small_player_providers.dart';
import '../../playback/ui/flight_source.dart';
import '../../playback/ui/mini_player.dart';
import '../../playback/ui/mini_player_vertical.dart';
import '../../playback/ui/mini_seek_band.dart';
import '../../screens/now_playing/ui/mobile/lyrics_screen_route.dart';
import '../../screens/now_playing/ui/mobile/mobile_now_playing.dart';
import '../../screens/now_playing/ui/mobile/queue_stage.dart';
import '../../screens/now_playing/ui/mobile/shared_flight.dart';
import '../../screens/settings/state/app_color_tint.dart';
import 'mobile_player_panel_layers.dart';
import 'mobile_player_panel_pill.dart';

/// Hosts Now Playing inside [MobileShell] as a single panel (value 0 = mini
/// player card or floating pill, 1 = Now Playing) that follows the finger,
/// flies the four shared pieces and settles with a spring.
class MobilePlayerPanel extends ConsumerStatefulWidget {
  const MobilePlayerPanel({
    super.key,
    required this.cardKey,
    required this.verticalKey,
    required this.child,
  });

  /// Placed on the mini player's [KFloatingBlock] to read its collapsed rect.
  final GlobalKey cardKey;

  /// Placed on [MiniPlayerVertical] so landing can trigger its dip.
  final GlobalKey<MiniPlayerVerticalState> verticalKey;

  /// The shell's covered layer (`SnackBarTheme` + `Scaffold`).
  final Widget child;

  /// Nearest enclosing panel's [MobilePlayerPanelState.upListenable], or null.
  static ValueListenable<bool>? maybeUpOf(BuildContext context) =>
      context.findAncestorStateOfType<MobilePlayerPanelState>()?.upListenable;

  /// Nearest enclosing panel's continuous value listenable (0..1), or null.
  static ValueListenable<double>? maybeProgressOf(BuildContext context) =>
      context.findAncestorStateOfType<MobilePlayerPanelState>()?.progress;

  @override
  ConsumerState<MobilePlayerPanel> createState() => MobilePlayerPanelState();
}

class MobilePlayerPanelState extends ConsumerState<MobilePlayerPanel>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animation = AnimationController.unbounded(
    vsync: this,
  );
  late final KPullController _pull = KPullController(
    animation: _animation,
    dpPerStep: _dpPerStep,
  );
  final ValueNotifier<bool> _up = ValueNotifier(false);
  final ValueNotifier<bool> _settled = ValueNotifier(true);

  /// What the page asks of the status bar's icons over its picture.
  final ValueNotifier<Brightness?> _statusInk = ValueNotifier(null);
  final GlobalKey _stackKey = GlobalKey();
  final GlobalKey _pageKey = GlobalKey();
  final FocusScopeNode _panelFocusScope = FocusScopeNode(
    debugLabel: 'MobilePlayerPanel',
  );

  int _stage = 0;
  bool _settling = false;
  bool _hidingFlight = false;
  bool _wasTickersEnabled = true;
  bool _wasCurrentRoute = true;
  bool _active = true;
  bool _resizeScheduled = false;
  bool _behindCovered = false;
  bool _wasSettledOpen = false;
  bool _tookFocus = false;
  FocusNode? _previousFocus;
  Size _lastSize = Size.zero;

  final FlightSource miniFlight = FlightSource();
  late final PanelPill _pill;
  KPullScrollController? _pageScroll;
  FlightSource? _pageFlight;
  Widget? _page;
  Widget? _queue;
  FlightSource? _queueFlight;
  LyricsScreenRoute? _lyricsRoute;
  bool _showQueue = false;
  bool _queueMounted = false;
  bool _queueBuilt = false;
  bool _pageBuilt = false;
  int _settleToken = 0;
  bool _queueFromMini = false;
  double _topInset = 0;
  GoRouter? _router;
  String? _lastShellLocation;

  bool get up => _up.value;
  ValueListenable<bool> get upListenable => _up;
  ValueListenable<bool> get settled => _settled;
  ValueListenable<double> get progress => _animation;
  double get value => _animation.value;
  int get stage => _stage;

  @override
  void initState() {
    super.initState();
    _pill = PanelPill(ref);
    _animation.addListener(_onTick);
    final open = ref.read(nowPlayingPanelProvider).open;
    final hasTrack = ref.read(hasCurrentTrackProvider);
    if (open && hasTrack) {
      _stage = ref.read(nowPlayingPanelProvider).queue ? 2 : 1;
      _animation.value = _stage.toDouble();
      _syncState(rebuild: false);
    } else if (open && !hasTrack) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) ref.read(nowPlayingPanelProvider.notifier).close();
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final router = GoRouter.maybeOf(context);
    if (!identical(router, _router)) {
      _router?.routerDelegate.removeListener(_onRouteChange);
      _router = router;
      if (router != null) {
        _lastShellLocation = _shellLocationOf(router);
        router.routerDelegate.addListener(_onRouteChange);
      }
    }
  }

  /// Current matched location when it belongs to the shell, or null for routes
  /// pushed above the shell (such as `/chat`).
  String? _shellLocationOf(GoRouter router) {
    final config = router.routerDelegate.currentConfiguration;
    if (config.isEmpty) return null;
    final location = config.last.matchedLocation;
    final inShell = router.configuration
        .findMatch(Uri.parse(location))
        .matches
        .any((m) => m is ShellRouteMatch);
    return inShell ? location : null;
  }

  void _onRouteChange() {
    final router = _router;
    if (!mounted || router == null) return;
    final location = _shellLocationOf(router);
    if (location == null || location == _lastShellLocation) return;
    _lastShellLocation = location;
    if (!up) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && up) goTo(0);
    });
  }

  @override
  void activate() {
    super.activate();
    _active = true;
    // deactivate dropped a pending queue settle; start it again so the
    // panel never stays unsettled with nothing moving.
    if (_settling && !_pull.dragging && !_animation.isAnimating) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _settling && !_animation.isAnimating) goTo(_stage);
      });
    }
  }

  @override
  void deactivate() {
    _settleToken++;
    _active = false;
    super.deactivate();
  }

  @override
  void dispose() {
    _router?.routerDelegate.removeListener(_onRouteChange);
    _animation.removeListener(_onTick);
    _setFlightHidden(false);
    _pill.setAway(false);
    _pull.dispose();
    miniFlight.dispose();
    _animation.dispose();
    _pageScroll?.dispose();
    _pageFlight?.dispose();
    _panelFocusScope.dispose();
    _up.dispose();
    _settled.dispose();
    _statusInk.dispose();
    final lyrics = _lyricsRoute;
    _lyricsRoute = null;
    if (lyrics != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        closeLyricsScreen(lyrics, animated: false);
      });
    }
    super.dispose();
  }

  void _onTick() {
    _syncState();
  }

  void _syncState({bool rebuild = true}) {
    final nowUp = _pull.dragging || _settling || _animation.value > 0;
    final nowSettled = !_pull.dragging && !_settling && !_animation.isAnimating;
    var changed = false;

    if (nowUp != _up.value) {
      _pageBuilt = false;
      _page = null;
      _queue = null;
      _queueFlight = null;
      if (nowUp) {
        _previousFocus ??= FocusManager.instance.primaryFocus;
        _pageScroll = KPullScrollController(debugLabel: 'nowPlayingPanel');
        _pageFlight = FlightSource();
      } else {
        _setFlightHidden(false);
        _pageScroll?.dispose();
        _pageScroll = null;
        _pageFlight?.dispose();
        _pageFlight = null;
        final previous = _previousFocus;
        final restore = _tookFocus;
        _previousFocus = null;
        _tookFocus = false;
        if (restore && previous != null && previous.context != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && !_up.value && previous.context != null) {
              previous.requestFocus();
            }
          });
        }
      }
      _up.value = nowUp;
      changed = true;
    }

    if (nowSettled != _settled.value) {
      _settled.value = nowSettled;
      changed = true;
      // The page is excluded from focus while it moves. Release focus here, in
      // the frame the drag starts, so the focus change does not reach the
      // page's focusables a frame later in the middle of the drag.
      if (!nowSettled && _panelFocusScope.hasFocus) _panelFocusScope.unfocus();
      // What it may close onto is where the pill shows next.
      if (!nowSettled) _pill.ready();
    }

    final nowSettledOpen = _stage > 0 && nowSettled;
    final behindCovered = nowSettledOpen || value >= 1;
    if (_behindCovered != behindCovered) {
      _behindCovered = behindCovered;
      changed = true;
    }
    if (nowSettledOpen != _wasSettledOpen) {
      _wasSettledOpen = nowSettledOpen;
      if (nowSettledOpen) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || _stage == 0 || !_settled.value) return;
          if (ModalRoute.of(context)?.isCurrent == false) return;
          _tookFocus = true;
          _panelFocusScope.requestFocus();
        });
      }
    }

    // A hold already settles from 0 to 2. Keep the same four pieces in
    // flight across 1 instead of exchanging them at the full page size.
    final queueFromMini =
        _stage == 2 && !nowSettled && (_queueFromMini || value == 0);
    if (queueFromMini != _queueFromMini) {
      changed = true;
      _queueFromMini = queueFromMini;
    }
    final showQueue =
        value > 1 || (_stage == 2 && (_settling || _pull.dragging));
    if (showQueue != _showQueue) {
      changed = true;
      _showQueue = showQueue;
    }
    final mountQueue =
        value > 1 ||
        (showQueue && _pageBuilt) ||
        (_queueMounted && !nowSettled);
    if (mountQueue != _queueMounted) {
      _queueMounted = mountQueue;
      _queueBuilt = false;
      changed = true;
    }
    _setFlightHidden(nowUp && (!nowSettled || showQueue));
    _syncPill();

    if (changed && rebuild && mounted) {
      setState(() {});
    }
  }

  /// The pill is unseen from the first frame of the panel to the last, except
  /// under a page over the shell.
  void _syncPill() => _pill.setAway(
    _pill.chosen && _up.value && _wasCurrentRoute && _wasTickersEnabled,
  );

  void _setFlightHidden(bool hide) {
    if (hide == _hidingFlight) return;
    _hidingFlight = hide;
    if (hide) {
      miniFlight.hide();
      _pageFlight?.hide();
    } else {
      miniFlight.show();
      _pageFlight?.show();
    }
  }

  Rect? _collapsedRect() {
    final cardCtx = widget.cardKey.currentContext;
    final stackCtx = _stackKey.currentContext;
    if (cardCtx == null ||
        !cardCtx.mounted ||
        stackCtx == null ||
        !stackCtx.mounted) {
      return null;
    }
    try {
      final stackObj = stackCtx.findRenderObject();
      final cardObj = cardCtx.findRenderObject();
      if (stackObj is! RenderBox ||
          !stackObj.attached ||
          cardObj is! RenderBox ||
          !cardObj.attached ||
          !cardObj.hasSize) {
        return null;
      }
      return cardObj.localToGlobal(Offset.zero, ancestor: stackObj) &
          cardObj.size;
    } on Object {
      return null;
    }
  }

  /// Collapsed, the panel is the pill, else the card, else nothing at the
  /// bottom edge.
  KPanelGeometry _geometry() {
    final pill = _pill.rectIn(_stackKey.currentContext?.findRenderObject());
    if (pill != null) {
      return KPanelGeometry(
        window: _lastSize,
        topInset: _topInset,
        collapsed: pill,
        radiusOpen: 0,
        radiusCollapsed: KPillGeometry.height / 2,
        edgeStart: 0,
        collapsedTravel: _lastSize.height,
      );
    }
    return KPanelGeometry(
      window: _lastSize,
      topInset: _topInset,
      collapsed: _collapsedRect(),
      radiusOpen: 0,
      radiusCollapsed: KRadius.floating.topLeft.x,
    );
  }

  Offset _origin() {
    final box = _stackKey.currentContext?.findRenderObject();
    return box is RenderBox && box.attached
        ? box.localToGlobal(Offset.zero)
        : Offset.zero;
  }

  double _dpPerStep(int lowerStage) {
    final dp = _geometry().dpPerStep(lowerStage);
    return dp > 0 ? dp : 1;
  }

  /// Takes Back whenever the panel is up (also during a drag or a settle).
  bool handleBack() {
    if (!up) return false;
    goTo(_stage - 1);
    return true;
  }

  /// Starts a vertical drag from the stored stage. Returns [KPullDrag.dead]
  /// during the direct mini-to-queue flight, while another drag is active,
  /// or if no track is current.
  KPullDrag startDrag() {
    if (!mounted || _queueFromMini || !ref.read(hasCurrentTrackProvider)) {
      return KPullDrag.dead;
    }
    final scroll = _pageScroll;
    final atEnd =
        scroll != null &&
        scroll.hasClients &&
        scroll.position.hasContentDimensions &&
        (scroll.position as KPullScrollPosition).atEnd;
    final drag = _pull.dragStart(
      origin: _stage,
      limit: 2,
      // A closing queue already targets Now Playing. Catching it must still
      // stop there before a fresh gesture can collapse the page.
      min: _stage == 1 && value > 1 ? 1 : null,
      max: _stage == 1 && value <= 1 && !atEnd ? 1 : null,
      onRelease: (target, v) => goTo(target, dpPerSecond: v),
      onCancel: _cancelDrag,
    );
    if (drag.alive) {
      _settleToken++;
      _settling = false;
      _syncState();
    }
    return drag;
  }

  void _cancelDrag() {
    if (!mounted || !_active) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _active && !_pull.dragging) goTo(_stage);
    });
  }

  /// Single exit for every non-finger event and release: ends any live drag,
  /// writes the stage before settling, closes host-owned routes when leaving
  /// stage 1, and settles (or jumps when animations or tickers are off).
  void goTo(int targetStage, {double dpPerSecond = 0, bool animate = true}) {
    if (!mounted || !_active) return;
    final token = ++_settleToken;
    var target = targetStage.clamp(0, 2);
    if (target > 0 && !ref.read(hasCurrentTrackProvider)) target = 0;
    // A tucked pill comes out first: it is measured after the frame.
    if (target > 0 && !up && _pill.wake()) {
      WidgetsBinding.instance
        ..addPostFrameCallback((_) {
          if (token != _settleToken) return;
          goTo(target, dpPerSecond: dpPerSecond, animate: animate);
        })
        ..ensureVisualUpdate();
      return;
    }
    _pull.interrupt();
    if (target == 0) _closeOwnedRoutes();
    _stage = target;
    final notifier = ref.read(nowPlayingPanelProvider.notifier);
    if (target == 2) {
      notifier.openQueue();
    } else if (target > 0) {
      notifier.open();
    } else {
      notifier.close();
    }

    if (!animate || !_canAnimate) {
      _snap(target);
      return;
    }

    _settling = true;
    _syncState();
    if (target == 2 && value <= 1 && !_queueBuilt) {
      unawaited(_openAfterBuild(token, dpPerSecond));
      return;
    }
    _settle(target, dpPerSecond);
  }

  bool get _canAnimate =>
      !MediaQuery.disableAnimationsOf(context) &&
      TickerMode.valuesOf(context).enabled;

  void _snap(int target) {
    _settling = false;
    _animation.value = target.toDouble();
    _syncState();
  }

  Future<void> _openAfterBuild(int token, double dpPerSecond) async {
    // A hold needs a page frame before the sheet frame. Back or a new
    // gesture can take over during either frame, even at the same value.
    bool current() =>
        mounted && _active && token == _settleToken && !_pull.dragging;

    if (!_queueMounted) {
      await WidgetsBinding.instance.endOfFrame;
      if (!current()) return;
      _syncState();
    }
    await WidgetsBinding.instance.endOfFrame;
    if (!current()) return;
    if (!_canAnimate) {
      _snap(2);
      return;
    }
    _settle(2, dpPerSecond);
  }

  void _settle(int target, double dpPerSecond) {
    unawaited(
      _pull
          .settle(
            target,
            spring: target == 2 || (target == 1 && value > 1)
                ? KPanelFeel.queue
                : null,
            dpPerSecond: dpPerSecond,
            animate: true,
          )
          .then((leftover) {
            if (!mounted || leftover == null) return;
            _settling = false;
            _syncState();
            if (target == 0 && leftover != 0) {
              widget.verticalKey.currentState?.dip(leftover);
            }
          }),
    );
  }

  Widget _movingFlight() {
    final bubble = _pill.chosen;
    final small = bubble ? _pill.flight : miniFlight;
    if (_queueFromMini) {
      return KSharedFlight(
        progress: _animation.drive(
          Animatable<double>.fromCallback((v) => v / 2),
        ),
        layers: queueFlightLayers(
          small,
          KQueueStripGeometry(width: _lastSize.width, topInset: _topInset),
        ),
      );
    }
    return AnimatedBuilder(
      animation: _animation,
      builder: (_, child) => value > 1 ? const SizedBox.shrink() : child!,
      child: KSharedFlight(
        progress: _animation,
        layers: flightLayers(
          small,
          _pageFlight!,
          fromOrigin: bubble ? _origin : null,
          ancestor: () => _stackKey.currentContext?.findRenderObject(),
          toAncestor: () => _pageKey.currentContext?.findRenderObject(),
        ),
      ),
    );
  }

  void _openLyrics() {
    if (_lyricsRoute?.isActive ?? false) return;
    _lyricsRoute = showLyricsScreen(context);
  }

  void _collapse() => goTo(0);
  void _closeQueue() => goTo(1);

  Widget _buildPage() => RepaintBoundary(
    key: _pageKey,
    child: KPullScope(
      pullAtEnd: true,
      onStart: startDrag,
      child: PrimaryScrollController(
        controller: _pageScroll!,
        child: MobileNowPlaying(
          scrollController: _pageScroll,
          settled: _settled,
          panelProgress: _animation,
          statusInk: _statusInk,
          flight: _pageFlight!,
          onClose: _collapse,
          onQueue: _openQueue,
          onOpenLyrics: _openLyrics,
        ),
      ),
    ),
  );

  Widget _queueStage() {
    final flight = _queueFromMini ? null : _pageFlight;
    if (_queue == null || _queueFlight != flight) {
      _queueFlight = flight;
      _queue = QueueStage(
        value: _animation,
        flight: flight,
        pageLook: () => _pageFlight?.look,
        onStart: startDrag,
        onClose: _closeQueue,
      );
    }
    return _queue!;
  }

  void _openQueue() => goTo(2);

  void _closeOwnedRoutes() {
    final lyrics = _lyricsRoute;
    _lyricsRoute = null;
    if (lyrics != null) closeLyricsScreen(lyrics, animated: false);
  }

  @override
  Widget build(BuildContext context) {
    _topInset = MediaQuery.paddingOf(context).top;
    ref.listen(nowPlayingPanelProvider, (_, state) {
      final wanted = state.queue
          ? 2
          : state.open
          ? 1
          : 0;
      if (wanted != _stage) {
        goTo(wanted, animate: !ref.read(nowPlayingPanelProvider).instant);
      }
    });
    ref.listen(hasCurrentTrackProvider, (_, hasTrack) {
      if (!hasTrack && (up || _stage > 0)) goTo(0);
    });

    final tickersEnabled = TickerMode.valuesOf(context).enabled;
    if (!tickersEnabled && _wasTickersEnabled && !_settled.value) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_settled.value) goTo(_stage, animate: false);
      });
    }
    _wasTickersEnabled = tickersEnabled;

    final isCurrentRoute = ModalRoute.of(context)?.isCurrent ?? true;
    if (!isCurrentRoute && _wasCurrentRoute && !_settled.value) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_settled.value) goTo(_stage, animate: false);
      });
    }
    _wasCurrentRoute = isCurrentRoute;
    ref.watch(smallPlayerProvider);
    final bubble = _pill.chosen;
    _syncPill();

    final isUp = _up.value;
    final isSettled = _settled.value;
    final covered = _stage > 0 && isSettled;

    final panel = PopScope(
      canPop: !isUp,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = constraints.biggest;
          if (_lastSize != Size.zero &&
              _lastSize != size &&
              !isSettled &&
              !_resizeScheduled) {
            _resizeScheduled = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              _resizeScheduled = false;
              if (mounted && !_settled.value) goTo(_stage, animate: false);
            });
          }
          _lastSize = size;

          if (isUp && (!_pageBuilt || (_queueMounted && !_queueBuilt))) {
            final page = _pageFlight;
            final queue = _queueMounted;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted || page != _pageFlight) return;
              _pageBuilt = true;
              if (queue && _queueMounted) _queueBuilt = true;
            });
          }

          return Listener(
            behavior: HitTestBehavior.translucent,
            onPointerCancel: (_) {
              if (_pull.dragging) goTo(_stage);
            },
            child: Stack(
              key: _stackKey,
              fit: StackFit.expand,
              children: [
                KCoveredLayer(
                  up: isUp,
                  covered: _behindCovered,
                  child: widget.child,
                ),
                if (isUp && _pageScroll != null && _pageFlight != null)
                  Consumer(
                    child: ExcludeFocus(
                      excluding: !covered,
                      child: ExcludeSemantics(
                        excluding: !covered,
                        child: Semantics(
                          scopesRoute: covered,
                          namesRoute: covered,
                          explicitChildNodes: true,
                          label: covered
                              ? (_stage == 2
                                    ? AppLocalizations.of(context)
                                          .playbackNavQueue
                                    : AppLocalizations.of(context)
                                          .playbackNowPlaying)
                              : null,
                          onDismiss: covered ? () => goTo(_stage - 1) : null,
                          child: KModalEscScope(
                            onDismiss: () => goTo(_stage - 1),
                            child: FocusScope(
                              node: _panelFocusScope,
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  KCoveredLayer(
                                    up: _showQueue,
                                    covered: _stage == 2 && isSettled,
                                    showsAround:
                                        _geometry().window.width >
                                        KLayout.sheet,
                                    child: _page ??= _buildPage(),
                                  ),
                                  if (_queueMounted) _queueStage(),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    builder: (context, tintRef, page) => PanelSurfaceLayer(
                      animation: _animation,
                      geometry: _geometry,
                      settled: isSettled,
                      // The card's: the pill has its ring.
                      miniProgressLine: bubble
                          ? null
                          : const MiniSeekBand(
                              cardHeight: MiniPlayer.height,
                              radius: KRadius.floating,
                            ),
                      miniProgressHeight: MiniPlayer.height,
                      tint: watchNowPlayingTint(
                        tintRef,
                        Theme.of(context).colorScheme,
                      ),
                      child: page!,
                    ),
                  ),
                if (isUp && !isSettled && _pageFlight != null)
                  Positioned.fill(
                    child: ExcludeSemantics(
                      child: IgnorePointer(
                        child: _pill.chosen
                            ? PanelFlightClip(
                                animation: _animation,
                                geometry: _geometry,
                                child: _movingFlight(),
                              )
                            : _movingFlight(),
                      ),
                    ),
                  ),
                // While the page's top is under the bar, and not under the
                // queue.
                if (isUp)
                  _StatusInk(
                    ink: _statusInk,
                    animation: _animation,
                    geometry: _geometry,
                    height: _topInset,
                  ),
                if (isUp && !isSettled)
                  PanelDragLayer(
                    animation: _animation,
                    geometry: _geometry,
                    onStart: startDrag,
                  ),
              ],
            ),
          );
        },
      ),
    );
    // Also while it follows a finger or closes: the floating player makes way.
    // The pill is told at once ([_syncPill]); a cover is told after the frame.
    return KFloatingCover(active: isUp && !bubble, child: panel);
  }
}

/// The status bar's icons as the Now Playing picture wants them, while the
/// top edge of the page is under the upper half of the bar (the picture is what
/// shows behind the icons) and short of half way to the queue, whose ground
/// comes in behind them.
class _StatusInk extends StatelessWidget {
  const _StatusInk({
    required this.ink,
    required this.animation,
    required this.geometry,
    required this.height,
  });

  final ValueListenable<Brightness?> ink;
  final Animation<double> animation;
  final KPanelGeometry Function() geometry;
  final double height;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([ink, animation]),
    builder: (context, _) {
      final icons = ink.value;
      final at = animation.value;
      if (icons == null || at >= 1.5) return const SizedBox.shrink();
      final geom = geometry();
      final rect = geom.rectAt(at);
      // Narrow, it grows out of the pill: the page behind keeps its icons.
      if (rect.top > height / 2 || rect.width < geom.window.width / 2) {
        return const SizedBox.shrink();
      }
      return Positioned(
        top: 0,
        left: 0,
        right: 0,
        height: height,
        child: AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            systemStatusBarContrastEnforced: false,
            statusBarIconBrightness: icons,
            // iOS names the brightness of what is behind the icons.
            statusBarBrightness: icons == Brightness.dark
                ? Brightness.light
                : Brightness.dark,
          ),
          child: const SizedBox.expand(),
        ),
      );
    },
  );
}
