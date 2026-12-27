import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../../media/domain/cover_files.dart';
import '../../media/domain/track_art.dart';
import '../domain/small_player.dart';
import '../state/playback_providers.dart';
import '../state/small_player_providers.dart';
import '../state/track_info_providers.dart';
import 'bubble_progress_ring.dart';
import 'play_pause_button.dart';
import 'stop_and_clear.dart';
import 'track_cover.dart';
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
  });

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
      ref.read(smallPlayerProvider.notifier).set(SmallPlayer.card);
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
    final fade = ref.watch(bubbleFadeProvider);
    return KFloatingPill(
      floor: widget.floor,
      hidden: widget.hidden,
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
      cover: const _Cover(),
      actions: [
        if (buttons == BubbleButtons.both) const PreviousButton(),
        const BubbleProgressRing(child: PlayPauseButton()),
        if (buttons != BubbleButtons.none) const NextButton(),
        KIconButton(
          icon: KIcons.close,
          tooltip: l10n.playbackStopAndClear,
          onPressed: _stop,
        ),
      ],
    );
  }
}

class _Cover extends ConsumerWidget {
  const _Cover();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = ref.watch(nowPlayingProvider.select((n) => n.value?.trackId));
    final info = id == null ? null : ref.watch(trackInfoProvider(id)).value;
    return TrackCover(
      art: TrackArt.ofOrNone(info),
      size: CoverSize.thumb,
      dimension: KPillGeometry.cover,
      circle: true,
    );
  }
}
