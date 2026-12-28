import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../playback/domain/small_player.dart';
import '../../playback/state/now_playing_panel.dart';
import '../../playback/state/playback_providers.dart';
import '../../playback/state/small_player_providers.dart';
import '../../playback/ui/current_track_cover.dart';
import '../../playback/ui/mini_player_body.dart';
import '../../playback/ui/small_player_swap_state.dart';
import '../../screens/settings/state/app_color_tint.dart';
import '../state/mobile_sidebar_state.dart';

const _pillRadius = BorderRadius.all(Radius.circular(KPillGeometry.height / 2));

/// Draws the change between the card and the floating pill: the block and the
/// cover fly from the one left to where the other really stands. It works in
/// global coordinates: lay it over the whole app, above both. Anything else
/// that happens drops the flight.
class SmallPlayerSwapFlight extends ConsumerStatefulWidget {
  const SmallPlayerSwapFlight({super.key, required this.pages});

  /// Tells that the page, or what lies over it, changed.
  final Listenable pages;

  @override
  ConsumerState<SmallPlayerSwapFlight> createState() => _FlightState();
}

class _FlightState extends ConsumerState<SmallPlayerSwapFlight>
    with SingleTickerProviderStateMixin {
  late final _time = AnimationController(
    vsync: this,
    duration: KMotion.playerSwap,
  );
  late final _progress = CurvedAnimation(
    parent: _time,
    curve: KMotion.emphasized,
  );
  Size? _size;

  @override
  void initState() {
    super.initState();
    widget.pages.addListener(_drop);
    ref.listenManual(smallPlayerSwapProvider, (_, flight) {
      if (flight == null) {
        _time.stop();
      } else {
        // Never completes when stopped or started again.
        _time.forward(from: 0).then((_) => _end());
      }
    });
  }

  @override
  void didUpdateWidget(SmallPlayerSwapFlight oldWidget) {
    super.didUpdateWidget(oldWidget);
    oldWidget.pages.removeListener(_drop);
    widget.pages.addListener(_drop);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final size = MediaQuery.sizeOf(context);
    if (_size != null && _size != size) _drop();
    _size = size;
  }

  @override
  void dispose() {
    widget.pages.removeListener(_drop);
    _progress.dispose();
    _time.dispose();
    super.dispose();
  }

  void _end() {
    if (mounted) ref.read(smallPlayerSwapProvider.notifier).end();
  }

  /// After the frame: the news may come while the tree builds.
  void _drop() {
    final flight = ref.read(smallPlayerSwapProvider);
    if (flight == null) return;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (mounted && ref.read(smallPlayerSwapProvider) == flight) _end();
      })
      ..ensureVisualUpdate();
  }

  @override
  Widget build(BuildContext context) {
    ref
      ..listen(hasCurrentTrackProvider, (_, has) {
        if (!has) _drop();
      })
      ..listen(nowPlayingPanelProvider.select((s) => s.open), (_, open) {
        if (open) _drop();
      })
      ..listen(mobileSidebarOpenProvider, (_, open) {
        if (open) _drop();
      })
      ..listen(smallPlayerProvider, (_, style) {
        if (style != ref.read(smallPlayerSwapProvider)?.to) _drop();
      });
    final flight = ref.watch(smallPlayerSwapProvider);
    if (flight == null) return const SizedBox.shrink();
    final swap = ref.read(smallPlayerSwapProvider.notifier);
    final card = flight.to == SmallPlayer.card;
    final tint = watchNowPlayingTint(ref, Theme.of(context).colorScheme);
    return IgnorePointer(
      child: ExcludeSemantics(
        child: KSharedFlight(
          progress: _progress,
          layers: [
            KFlightLayer(
              from: () => flight.frame,
              to: () => swap.rectsOf(flight.to)?.frame,
              builder: (context, rect, t) => KFloatingBlock(
                tint: tint,
                borderRadius: BorderRadius.lerp(
                  card ? _pillRadius : KRadius.floating,
                  card ? KRadius.floating : _pillRadius,
                  t,
                )!,
                child: const SizedBox.expand(),
              ),
            ),
            currentCoverFlight(
              from: () => flight.cover,
              to: () => swap.rectsOf(flight.to)?.cover,
              fromRadius: card ? _pillRadius : MiniPlayerBody.coverRadius,
              toRadius: card ? MiniPlayerBody.coverRadius : _pillRadius,
              // The card stands upright, and so does a pill that just came.
              fromTurn: () => flight.turn,
            ),
          ],
        ),
      ),
    );
  }
}
