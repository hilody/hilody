import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart' hide RepeatMode;

import '../../../../lyrics/state/lyrics_cover_side_provider.dart';
import '../../../../media/domain/cover_files.dart';
import '../../../../media/domain/track_art.dart';
import '../../../../playback/state/playback_providers.dart';
import '../../../../playback/state/track_info_providers.dart';
import '../../../../playback/ui/flight_source.dart';
import '../../../../playback/ui/playback_tonearm.dart';
import '../../../../playback/ui/track_cover.dart';
import 'cover_swiper.dart';
import 'now_playing_cover_sides.dart';
import 'swipe_cross_fade.dart';
import 'swipe_neighbours.dart';

/// The ground is the cover blurred this much.
const double _groundBlur = 20;

/// The stage goes early on the panel's way from the page and comes back late.
const double _fadeStart = 1 - recordFadeShare, _fadeEnd = 1 + recordFadeShare;

/// The stage of the turntable: the blurred cover, the slab, the record (swipe
/// to change track), the fade into the page and, on top, the arm that seeks.
/// The record's label is the piece that flies between player surfaces.
class NowPlayingTurntableStage extends ConsumerStatefulWidget {
  const NowPlayingTurntableStage({
    super.key,
    required this.geometry,
    required this.flight,
    required this.swipe,
    required this.onSkip,
    this.twoSided = false,
    this.onOpenLyrics,
    this.panelProgress,
    this.scrim,
  });

  /// The colour shading the status bar over the stage; null draws none.
  final Color? scrim;

  final TurntableGeometry geometry;
  final FlightSource flight;

  /// Owned by the page, which tells it about track changes.
  final CoverSwipe swipe;
  final VoidCallback onSkip;

  /// Whether a tap turns the stage to the lyrics.
  final bool twoSided;
  final VoidCallback? onOpenLyrics;
  final ValueListenable<double>? panelProgress;

  @override
  ConsumerState<NowPlayingTurntableStage> createState() =>
      _NowPlayingTurntableStageState();
}

class _NowPlayingTurntableStageState
    extends ConsumerState<NowPlayingTurntableStage> {
  final _lift = ValueNotifier<double>(0);

  /// The arm is held: the records take no swipe.
  bool _held = false;

  @override
  void initState() {
    super.initState();
    widget.swipe.addListener(_onSwipe);
  }

  @override
  void didUpdateWidget(NowPlayingTurntableStage old) {
    super.didUpdateWidget(old);
    if (old.swipe == widget.swipe) return;
    old.swipe.removeListener(_onSwipe);
    widget.swipe.addListener(_onSwipe);
  }

  @override
  void dispose() {
    widget.swipe.removeListener(_onSwipe);
    _lift.dispose();
    super.dispose();
  }

  void _onSwipe() => _lift.value = turntableSwipeLift(widget.swipe.distance);

  @override
  Widget build(BuildContext context) {
    final g = widget.geometry;
    final entryId = ref.watch(
      nowPlayingProvider.select((n) => n.value?.entryId),
    );
    final trackId = ref.watch(
      nowPlayingProvider.select((n) => n.value?.trackId),
    );
    final loaded = trackId == null
        ? null
        : ref.watch(trackInfoProvider(trackId)).value;
    final bleed = NowPlayingBleed.maybeOf(context)!;
    final stage = bleed.height;
    final lyricsUp = widget.twoSided && ref.watch(lyricsCoverSideProvider);
    // Read now: a skip can be sent after this element is gone.
    final player = ref.read(playerControllerProvider);
    final side = g.record.width * turntableLabelShare;
    final fadeTime = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : KMotion.fast;

    Widget ground(TrackArt art) {
      final size = math.max(g.width, stage);
      return OverflowBox(
        maxWidth: size,
        maxHeight: size,
        child: TrackCover(
          art: art,
          size: CoverSize.full,
          dimension: size,
          blurSigma: _groundBlur,
        ),
      );
    }

    // The record of [art]; [flies] for the playing one, whose label is the
    // flight's piece.
    Widget record(TrackArt art, {bool flies = false}) {
      Widget label = TrackCover(
        art: art,
        size: CoverSize.full,
        dimension: side,
        radius: BorderRadius.zero,
        thumbWhileLoading: true,
      );
      if (flies) {
        final picture = label;
        label = ValueListenableBuilder<bool>(
          valueListenable: widget.flight.hidden,
          child: picture,
          builder: (context, hidden, child) =>
              Opacity(opacity: hidden ? 0 : 1, child: child),
        );
      }
      return ColoredBox(
        color: Colors.transparent,
        child: AnimatedOpacity(
          opacity: lyricsUp ? 0 : 1,
          duration: fadeTime,
          child: Stack(
            fit: StackFit.expand,
            clipBehavior: Clip.none,
            children: [
              Positioned.fromRect(
                rect: g.record,
                child: KRecord(
                  labelShare: turntableLabelShare,
                  holeShare: turntableHoleShare,
                  label: label,
                ),
              ),
              // Where the label stands, for the flight: it does not turn.
              if (flies)
                Positioned.fromRect(
                  rect: Rect.fromCircle(center: g.centre, radius: side / 2),
                  child: IgnorePointer(
                    child: FlightPieceHost(
                      source: widget.flight,
                      piece: FlightPiece.cover,
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    }

    Widget page(Widget child) =>
        SizedBox(width: g.width, height: stage, child: child);

    Widget? neighbour(SwipeNeighbour? song) {
      if (song == null) return null;
      final art = TrackArt.ofOrNone(song.info);
      // As the song that stands will look once it is here.
      return page(
        lyricsUp ? CoverLyricsGround(art: art, side: g.width) : record(art),
      );
    }

    return SwipeNeighbours(
      swipe: widget.swipe,
      builder: (context, previous, next) {
        final art = TrackArt.ofOrNone(loaded);
        final front = record(art, flies: true);
        return ClipRect(
          child: KPanelFade(
            progress: widget.panelProgress,
            fadeInStart: _fadeStart,
            fadeOutEnd: _fadeEnd,
            child: Stack(
              fit: StackFit.expand,
              children: [
                SwipeCrossFade(
                  swipe: widget.swipe,
                  current: ground(art),
                  previous: previous == null
                      ? null
                      : ground(TrackArt.ofOrNone(previous.info)),
                  next: next == null
                      ? null
                      : ground(TrackArt.ofOrNone(next.info)),
                ),
                KTurntableSlab(geometry: g),
                CoverSwiper(
                  swipe: widget.swipe,
                  step: turntableStep(g),
                  locked: () => _held,
                  entryId: entryId,
                  hasPrevious: previous != null,
                  hasNext: next != null,
                  previousCover: neighbour(previous),
                  nextCover: neighbour(next),
                  onPrevious: () {
                    widget.onSkip();
                    player.previous();
                  },
                  onNext: () {
                    widget.onSkip();
                    player.next();
                  },
                  child: page(
                    widget.twoSided
                        ? NowPlayingCoverSides(
                            art: front,
                            trackArt: art,
                            side: g.width,
                            onOpenLyrics: widget.onOpenLyrics,
                          )
                        : front,
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: stage * NowPlayingBleed.fade + 0.5,
                  child: const KGroundFade(),
                ),
                IgnorePointer(
                  ignoring: lyricsUp,
                  child: ExcludeSemantics(
                    excluding: lyricsUp,
                    child: ExcludeFocus(
                      excluding: lyricsUp,
                      child: AnimatedOpacity(
                        opacity: lyricsUp ? 0 : 1,
                        duration: fadeTime,
                        child: PlaybackTonearm(
                          geometry: g,
                          lift: _lift,
                          onHeld: (held) => _held = held,
                        ),
                      ),
                    ),
                  ),
                ),
                if (widget.scrim case final color? when bleed.topInset > 0)
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    height: bleed.topInset * 2,
                    child: KStatusScrim(color: color),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
