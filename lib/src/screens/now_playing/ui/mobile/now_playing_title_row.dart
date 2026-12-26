import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../media/domain/track_id.dart';
import '../../../../playback/ui/flight_source.dart';
import '../favorite_button.dart';
import 'cover_swipe.dart';
import 'now_playing_text_styles.dart';
import 'queue_strip.dart'
    show nowPlayingArtistLineHeight, nowPlayingTitleLineHeight;
import 'swipe_neighbours.dart';

/// Title and artist in two reserved lines, with the ♥ and ⋮ beside them. The
/// two lines follow a swipe on the cover, and the neighbour's come in the same
/// way; ♥ and ⋮ stand still.
class NowPlayingTitleRow extends StatelessWidget {
  const NowPlayingTitleRow({
    super.key,
    required this.flight,
    this.settled,
    this.panelProgress,
    this.swipe,
    this.previous,
    this.next,
    required this.title,
    required this.artist,
    required this.trackId,
    this.onTap,
    this.onMore,
    this.heart = false,
  });

  final FlightSource flight;
  final ValueListenable<bool>? settled;
  final ValueListenable<double>? panelProgress;
  final CoverSwipe? swipe;
  final SwipeNeighbour? previous;
  final SwipeNeighbour? next;
  final String title;
  final String? artist;
  final TrackId? trackId;

  /// Tap on the two-line text block (excluding ♥); null leaves it inert.
  final VoidCallback? onTap;

  /// The ⋮ button, there with or without a song. Null draws no ⋮, and no ♥
  /// without [heart]: the round cover keeps them in its column.
  final VoidCallback? onMore;

  /// Draws the ♥ even without the ⋮ (sideways, where the ⋮ is in the header).
  final bool heart;

  /// Height of the two reserved lines at the current text scale, never under
  /// the ⋮ button's touch target.
  static double heightFor(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scaler = MediaQuery.textScalerOf(context);
    return math.max(
      kMinInteractiveDimension,
      _lineExtent(
            scaler,
            coverTitleStyle(text)?.copyWith(height: nowPlayingTitleLineHeight),
          ) +
          _lineExtent(
            scaler,
            coverArtistStyle(text)
                ?.copyWith(height: nowPlayingArtistLineHeight),
          ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final scaler = MediaQuery.textScalerOf(context);
    final titleStyle = coverTitleStyle(text)
        ?.copyWith(height: nowPlayingTitleLineHeight);
    final artistStyle = coverArtistStyle(text)?.copyWith(
      height: nowPlayingArtistLineHeight,
      color: scheme.onSurfaceVariant,
    );
    // Always two lines high at the current text scale: a song without an
    // artist keeps its empty line, and the ♥ never sets the
    // height, so the seek bar below never moves between songs.
    final titleExtent = _lineExtent(scaler, titleStyle);
    final artistExtent = _lineExtent(scaler, artistStyle);
    final a = (artist?.isNotEmpty ?? false) ? artist : null;
    final textBlock = SizedBox(
      width: double.infinity,
      child: Align(
        alignment: AlignmentDirectional.topStart,
        child: _RouteSettled(
          settled: settled,
          builder: (context, isSettled) => ValueListenableBuilder<bool>(
            valueListenable: flight.hidden,
            builder: (context, hidden, _) {
              final active = isSettled && !hidden;
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // The flight's text piece covers only the lines drawn
                  // (the title, plus the artist when there is one): the
                  // flying text centres what it draws in this rect, so
                  // it starts and ends exactly on the title. The empty
                  // artist slot stays outside.
                  FlightPieceHost(
                    source: flight,
                    piece: FlightPiece.text,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _OneLine(
                          text: title,
                          style: titleStyle,
                          height: titleExtent,
                          active: active,
                        ),
                        if (a != null)
                          _OneLine(
                            text: a,
                            style: artistStyle,
                            height: artistExtent,
                            active: active,
                          ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
    final swipe = this.swipe;
    Widget lines(SwipeNeighbour song) {
      Widget line(String text, TextStyle? style, double height) =>
          _OneLine(text: text, style: style, height: height, active: false);
      final artist = song.info?.artist;
      return ExcludeSemantics(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            line(song.info?.title ?? '', titleStyle, titleExtent),
            if (artist != null && artist.isNotEmpty)
              line(artist, artistStyle, artistExtent),
          ],
        ),
      );
    }

    final riding = swipe == null
        ? textBlock
        : ClipRect(
            clipper: const _PastStartMargin(),
            child: Stack(
              fit: StackFit.passthrough,
              children: [
                _Ride(swipe: swipe, place: 0, child: textBlock),
                if (previous case final song?)
                  Positioned.fill(
                    child: _Ride(swipe: swipe, place: -1, child: lines(song)),
                  ),
                if (next case final song?)
                  Positioned.fill(
                    child: _Ride(swipe: swipe, place: 1, child: lines(song)),
                  ),
              ],
            ),
          );
    final labelParts = [if (title.isNotEmpty) title, ?a];
    return SizedBox(
      height: heightFor(context),
      child: Row(
        children: [
          Expanded(
            child: KPressDim(
              onPressed: onTap,
              radius: KRadius.xs,
              semanticLabel: labelParts.join(', '),
              semanticHint: AppLocalizations.of(context).playbackOpenSongInfo,
              child: riding,
            ),
          ),
          if (trackId != null && (heart || onMore != null))
            // Centred vertically on the two-line block; never sets the height.
            KPanelFade(
              progress: panelProgress,
              fadeInStart: KPanelFeel.detailFadeInStart,
              child: Align(
                child: FavoriteButton(
                  trackId: trackId!,
                  iconSize: KIconSize.lg,
                ),
              ),
            ),
          if (onMore case final onMore?)
            KPanelFade(
              progress: panelProgress,
              fadeInStart: KPanelFeel.detailFadeInStart,
              child: Align(
                child: KIconButton(
                  // reuse-ok: more-button: large player icon, which KMoreButton does not have
                  icon: KIcons.moreVert,
                  size: KIconSize.lg,
                  padding: const EdgeInsets.all(
                    (kMinInteractiveDimension - KIconSize.lg) / 2,
                  ),
                  tooltip: AppLocalizations.of(context).playbackMore,
                  color: scheme.onSurface,
                  onPressed: onMore,
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Height of one line of [style] (its explicit line height) under [scaler].
  static double _lineExtent(TextScaler scaler, TextStyle? style) =>
      scaler.scale(style?.fontSize ?? _fallbackFontSize) * (style?.height ?? 1);

  static const double _fallbackFontSize = 14;
}

/// Lets a line leave through the page's margin at its start, and still stops
/// it before the ♥.
class _PastStartMargin extends CustomClipper<Rect> {
  const _PastStartMargin();

  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(-KSpace.x6, 0, size.width, size.height);

  @override
  bool shouldReclip(_PastStartMargin oldClipper) => false;
}

/// The lines of the song [place] pages from the current one, moved 75 % of
/// their own width a page and faded out before they meet the next. Reduced
/// motion keeps them still and only fades.
class _Ride extends StatelessWidget {
  const _Ride({required this.swipe, required this.place, required this.child});

  final CoverSwipe swipe;
  final int place;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return ListenableBuilder(
      listenable: swipe,
      builder: (context, child) {
        final at = swipe.distance + place;
        final opacity = (1 - at.abs() * 1.5).clamp(0.0, 1.0);
        return Offstage(
          offstage: place != 0 && opacity == 0,
          child: FractionalTranslation(
            translation: Offset(still ? 0 : at * 0.75, 0),
            child: Opacity(opacity: opacity, child: child),
          ),
        );
      },
      child: child,
    );
  }
}

/// One line of text in a box of exactly [height]; a long text scrolls while
/// [active].
class _OneLine extends StatelessWidget {
  const _OneLine({
    required this.text,
    required this.style,
    required this.height,
    required this.active,
  });

  final String text;
  final TextStyle? style;
  final double height;
  final bool active;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    child: Align(
      alignment: AlignmentDirectional.centerStart,
      child: KMarqueeText(text, style: style, active: active),
    ),
  );
}

/// Tells its builder whether the enclosing route has finished its transition
/// (a missing route or animation counts as finished).
class _RouteSettled extends StatefulWidget {
  const _RouteSettled({this.settled, required this.builder});

  final ValueListenable<bool>? settled;
  final Widget Function(BuildContext context, bool settled) builder;

  @override
  State<_RouteSettled> createState() => _RouteSettledState();
}

class _RouteSettledState extends State<_RouteSettled> {
  Animation<double>? _animation;

  bool get _settled =>
      widget.settled?.value ??
      (_animation == null || _animation!.status == AnimationStatus.completed);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.settled != null) return;
    final next = ModalRoute.of(context)?.animation;
    if (next != _animation) {
      _animation?.removeStatusListener(_onStatus);
      _animation = next?..addStatusListener(_onStatus);
    }
  }

  void _onStatus(AnimationStatus _) {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _animation?.removeStatusListener(_onStatus);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final external = widget.settled;
    if (external != null) {
      return ValueListenableBuilder<bool>(
        valueListenable: external,
        builder: (context, settled, _) => widget.builder(context, settled),
      );
    }
    return widget.builder(context, _settled);
  }
}
