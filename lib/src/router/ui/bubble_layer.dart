import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../playback/domain/small_player.dart';
import '../../playback/state/playback_providers.dart';
import '../../playback/state/small_player_providers.dart';
import '../../playback/ui/bubble_player.dart';
import '../../screens/first_run/state/first_run_gate.dart';
import '../../screens/settings/state/app_color_tint.dart';
import '../../shell/state/card_slot.dart';
import '../../shell/state/mobile_sidebar_state.dart';
import '../../shell/state/now_playing_cover_away.dart';
import '../../shell/ui/open_now_playing.dart';
import '../../shell/ui/small_player_swap.dart';
import '../state/router_provider.dart';
import '../state/top_routes.dart';
import 'bubble_visibility.dart';

/// Lays the floating small player over every page, above the root navigator.
/// [child] (the router) keeps its place in the tree whatever the pill does.
class BubbleLayer extends StatelessWidget {
  const BubbleLayer({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => KFloatingFloorScope(
    child: Stack(fit: StackFit.expand, children: [child, const _Bubble()]),
  );
}

class _Bubble extends ConsumerStatefulWidget {
  const _Bubble();

  @override
  ConsumerState<_Bubble> createState() => _BubbleState();
}

class _BubbleState extends ConsumerState<_Bubble> {
  late final TopRoutes _tops;
  GoRouter? _router;
  bool _underRoute = false;
  bool _scheduled = false;

  /// True while the cover flies to or from Now Playing.
  late final ValueNotifier<bool> _coverAway;

  /// The pill goes and comes with that flight without a fade.
  bool _snap = false;

  @override
  void initState() {
    super.initState();
    _coverAway = ref.read(nowPlayingCoverAwayProvider)..addListener(_onAway);
    _tops = ref.read(topRoutesProvider)..addListener(_onTop);
    ref.listenManual(routerProvider, (_, router) {
      _router?.routerDelegate.removeListener(_check);
      _router = router..routerDelegate.addListener(_check);
    }, fireImmediately: true);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Also when the size changes ([FormFactor.of] in build): a turned phone
    // makes a pull page a box without telling a navigator.
    _check();
  }

  void _onAway() {
    setState(() => _snap = true);
    if (_coverAway.value) return;
    // The landing frame is drawn without a fade, what follows with one.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_coverAway.value) setState(() => _snap = false);
    });
  }

  /// Without animations a new sheet, menu or page is whole in its first frame,
  /// and the pill must be gone in that one too.
  void _onTop() {
    if (!_underRoute &&
        SchedulerBinding.instance.schedulerPhase !=
            SchedulerPhase.persistentCallbacks &&
        MediaQuery.disableAnimationsOf(context) &&
        bubbleUnderRoute(_tops)) {
      setState(() => _underRoute = true);
    }
    _check();
  }

  /// After the frame: the tickers of a tab are switched only then, and a
  /// navigator may report while the tree builds.
  void _check() {
    if (_scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        _scheduled = false;
        if (!mounted) return;
        final under = bubbleUnderRoute(_tops);
        if (under != _underRoute) setState(() => _underRoute = under);
      })
      ..ensureVisualUpdate();
  }

  @override
  void dispose() {
    _coverAway.removeListener(_onAway);
    _tops.removeListener(_onTop);
    _router?.routerDelegate.removeListener(_check);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scope = KFloatingFloorScope.of(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        _pill(context, scope),
        SmallPlayerSwapFlight(
          pages: Listenable.merge([
            _tops,
            _router?.routerDelegate,
            scope.covered,
          ]),
        ),
      ],
    );
  }

  Widget _pill(BuildContext context, KFloatingFloorController scope) {
    final shown =
        FormFactor.of(context) == FormFactor.mobile &&
        ref.watch(smallPlayerProvider) == SmallPlayer.bubble &&
        ref.watch(hasCurrentTrackProvider);
    if (!shown) return const SizedBox.shrink();
    final hidden =
        ref.watch(mobileSidebarOpenProvider) ||
        ref.watch(firstRunRequiredProvider) ||
        _underRoute ||
        _coverAway.value;
    final tint = watchNowPlayingTint(ref, Theme.of(context).colorScheme);
    // Its own overlay, for the tooltips: there is none above the router.
    return FocusTraversalGroup(
      child: Overlay.wrap(
        child: ValueListenableBuilder(
          valueListenable: scope.covered,
          builder: (context, covered, _) => BubblePlayer(
            floor: scope.floor,
            hidden: hidden || covered,
            instant: _snap,
            tint: tint,
            onOpen: () => openNowPlaying(ref, ref.read(routerProvider)),
            cardShows: () => ref.read(cardSlotProvider).shows?.call() ?? false,
          ),
        ),
      ),
    );
  }
}
