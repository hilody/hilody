import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../domain/small_player.dart';
import '../state/playback_providers.dart';
import '../state/small_player_providers.dart';
import 'bubble_preview.dart';
import 'bubble_progress_ring.dart';
import 'current_track_cover.dart';
import 'flight_source.dart';
import 'play_mark_for.dart';
import 'play_pause_button.dart';
import 'small_player_swap_state.dart';
import 'stop_and_clear.dart';
import 'transport_buttons.dart';

/// The small player as a floating pill: cover, the skip buttons the user
/// chose, play with the progress around it, and ✕. It must be laid out over
/// the whole area of the floating floor scope that gives [floor].
class BubblePlayer extends ConsumerStatefulWidget {
  const BubblePlayer({
    super.key,
    required this.onOpen,
    required this.floor,
    required this.hidden,
    required this.cardShows,
    this.instant = false,
    this.tint,
  });

  /// The cover's colours on the pill.
  final KFloatingTint? tint;

  /// [hidden] changes without a fade.
  final bool instant;

  /// Whether the dock's card would be on screen if it were the style now.
  final bool Function() cardShows;

  /// A tap on the cover.
  final VoidCallback onOpen;
  final ValueListenable<double?> floor;
  final bool hidden;

  @override
  ConsumerState<BubblePlayer> createState() => _BubblePlayerState();
}

class _BubblePlayerState extends ConsumerState<BubblePlayer> {
  bool _stopping = false;
  final _tucked = ValueNotifier(false);

  @override
  void dispose() {
    _tucked.dispose();
    super.dispose();
  }

  Future<void> _stop() async {
    if (_stopping) return;
    _stopping = true;
    await stopAndClear(context, ref.read(playerControllerProvider));
    _stopping = false;
  }

  /// A hold walks through the button sets, then gives the card its turn where
  /// the card can show.
  void _hold() {
    final buttons = ref.read(bubbleButtonsProvider);
    if (buttons == BubbleButtons.both && widget.cardShows()) {
      ref
          .read(smallPlayerSwapProvider.notifier)
          .start(
            SmallPlayer.card,
            animate: !MediaQuery.disableAnimationsOf(context),
          );
    }
    ref
        .read(bubbleButtonsProvider.notifier)
        .set(
          BubbleButtons.values[(buttons.index + 1) %
              BubbleButtons.values.length],
        );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final place = ref.watch(bubblePlaceProvider);
    final buttons = ref.watch(bubbleButtonsProvider);
    final hideAfter = ref.watch(bubbleHideAfterProvider);
    final int fade =
        ref.watch(bubbleFadeTryProvider) ?? ref.watch(bubbleFadeProvider);
    final flying = ref.watch(smallPlayerSwapProvider.select((f) => f != null));
    final flight = ref.watch(pillFlightProvider);
    flight.look = FlightLook(
      coverRadius: const BorderRadius.all(
        Radius.circular(KPillGeometry.cover / 2),
      ),
      playIconSize: KIconSize.md,
      plainPlay: true,
      prominentNext: false,
      nextIconSize: KIconSize.md,
      coverTurn: () => coverTurnAt(flight.key(FlightPiece.cover)),
    );
    final turns = ref.watch(bubbleTurnProvider);
    const picture = CurrentTrackCover(
      dimension: KPillGeometry.cover,
      circle: true,
    );
    final cover = KeyedSubtree(
      key: ref.watch(smallPlayerAnchorsProvider).pillCover,
      child: KeyedSubtree(
        key: flight.key(FlightPiece.cover),
        child: turns ? const _TurningCover(picture) : picture,
      ),
    );
    final pill = KFloatingPill(
      controller: ref.watch(bubblePillProvider),
      floor: widget.floor,
      hidden: widget.hidden,
      instant: widget.instant,
      tint: widget.tint,
      side: KPillSide.values.byName(place.side.name),
      height: place.height,
      hideAfter: hideAfter == 0 ? null : Duration(seconds: hideAfter),
      hiddenOpacity: 1 - fade / 100,
      onPlaced: (side, height) => ref
          .read(bubblePlaceProvider.notifier)
          .set(BubblePlace(BubbleSide.values.byName(side.name), height)),
      onCoverTap: widget.onOpen,
      onCoverHold: _hold,
      semanticLabel: l10n.playbackPlayer,
      coverLabel: l10n.playbackOpenNowPlaying,
      coverHoldLabel: l10n.playbackBubbleChangeStyle,
      tuckedLabel: l10n.playbackBubbleShow,
      onTucked: (tucked) => _tucked.value = tucked,
      cover: turns
          ? _Turner(
              away: widget.hidden || flying,
              flight: flight,
              tucked: _tucked,
              child: cover,
            )
          : cover,
      actions: [
        if (buttons == BubbleButtons.both) const PreviousButton(),
        // The flying disc is as large as the ring; the plain button is only as
        // tall as its icon.
        KeyedSubtree(
          key: flight.key(FlightPiece.play),
          child: const BubbleProgressRing(
            // The ring shows the loading; a disc would pop up inside it.
            child: PlayPauseButton(showLoading: false),
          ),
        ),
        if (buttons != BubbleButtons.none)
          KeyedSubtree(
            key: flight.key(FlightPiece.next),
            child: const NextButton(),
          ),
        KIconButton(
          icon: KIcons.close,
          tooltip: l10n.playbackStopAndClear,
          onPressed: _stop,
        ),
      ],
    );
    return Opacity(opacity: flying ? 0 : 1, child: pill);
  }
}

/// Turns the pill's cover while a song plays, and tells flights its angle.
class _Turner extends ConsumerWidget {
  const _Turner({
    required this.away,
    required this.flight,
    required this.tucked,
    required this.child,
  });

  /// The pill is not seen, or something else draws it.
  final bool away;
  final FlightSource flight;
  final ValueListenable<bool> tucked;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final turning = ref.watch(coverTurningProvider);
    final whenTucked = ref.watch(bubbleTurnTuckedProvider);
    return ListenableBuilder(
      listenable: Listenable.merge([flight.hidden, tucked]),
      child: child,
      builder: (context, child) => KRecordTurner(
        turning: turning,
        seen: !away && !flight.hidden.value && (whenTucked || !tucked.value),
        child: child!,
      ),
    );
  }
}

/// The [picture] as it turns. Only the transform changes from frame to frame:
/// the picture keeps its own layer.
class _TurningCover extends StatelessWidget {
  const _TurningCover(this.picture);

  final Widget picture;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: ValueListenableBuilder(
      valueListenable: KRecordTurner.of(context).angle,
      child: RepaintBoundary(child: picture),
      builder: (context, angle, cover) =>
          Transform.rotate(angle: angle, child: cover),
    ),
  );
}
