import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../media/domain/track_id.dart';
import '../../../../playback/ui/flight_source.dart';
import '../favorite_button.dart';
import 'now_playing_text_styles.dart';
import 'queue_strip.dart'
    show nowPlayingArtistLineHeight, nowPlayingTitleLineHeight;

/// Title, artist and album in three reserved lines, with the ♥ beside them.
class NowPlayingTitleRow extends StatelessWidget {
  const NowPlayingTitleRow({
    super.key,
    required this.flight,
    this.settled,
    this.panelProgress,
    required this.title,
    required this.artist,
    required this.album,
    required this.trackId,
    this.onTap,
  });

  final FlightSource flight;
  final ValueListenable<bool>? settled;
  final ValueListenable<double>? panelProgress;
  final String title;
  final String? artist;
  final String? album;
  final TrackId? trackId;

  /// Tap on the three-line text block (excluding ♥); null leaves it inert.
  final VoidCallback? onTap;

  /// Height of the three reserved lines at the current text scale.
  static double heightFor(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scaler = MediaQuery.textScalerOf(context);
    return _lineExtent(
          scaler,
          coverTitleStyle(text)?.copyWith(height: nowPlayingTitleLineHeight),
        ) +
        _lineExtent(
          scaler,
          coverArtistStyle(text)?.copyWith(height: nowPlayingArtistLineHeight),
        ) +
        _lineExtent(scaler, coverAlbumStyle(text));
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
    final albumStyle = coverAlbumStyle(text)
        ?.copyWith(color: scheme.onSurfaceVariant);
    // Always three lines high at the current text scale: a song without an
    // artist or an album keeps its empty line, and the ♥ never sets the
    // height, so the seek bar below never moves between songs.
    final titleExtent = _lineExtent(scaler, titleStyle);
    final artistExtent = _lineExtent(scaler, artistStyle);
    final albumExtent = _lineExtent(scaler, albumStyle);
    final a = (artist?.isNotEmpty ?? false) ? artist : null;
    final al = (album?.isNotEmpty ?? false) ? album : null;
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
                  // artist slot and the album stay outside.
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
                            icon: KIcons.artists,
                          ),
                      ],
                    ),
                  ),
                  if (a == null) SizedBox(height: artistExtent),
                  if (al == null)
                    SizedBox(height: albumExtent)
                  else
                    _OneLine(
                      text: al,
                      style: albumStyle,
                      height: albumExtent,
                      active: active,
                      icon: KIcons.album,
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
    final labelParts = [
      if (title.isNotEmpty) title,
      if (a != null && a.isNotEmpty) a,
      if (al != null && al.isNotEmpty) al,
    ];
    return SizedBox(
      height: titleExtent + artistExtent + albumExtent,
      child: Row(
        children: [
          Expanded(
            child: KPressDim(
              onPressed: onTap,
              radius: KRadius.xs,
              semanticLabel: labelParts.join(', '),
              semanticHint: AppLocalizations.of(context).playbackOpenSongInfo,
              child: textBlock,
            ),
          ),
          if (trackId != null)
            // Centred vertically on the three-line block; never sets the height.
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
        ],
      ),
    );
  }

  /// Height of one line of [style] (its explicit line height) under [scaler].
  static double _lineExtent(TextScaler scaler, TextStyle? style) =>
      scaler.scale(style?.fontSize ?? _fallbackFontSize) * (style?.height ?? 1);

  static const double _fallbackFontSize = 14;
}

/// One line of text in a box of exactly [height]; a long text scrolls while
/// [active]. An optional leading [icon] stays still while the text scrolls and
/// is ignored by screen readers.
class _OneLine extends StatelessWidget {
  const _OneLine({
    required this.text,
    required this.style,
    required this.height,
    required this.active,
    this.icon,
  });

  final String text;
  final TextStyle? style;
  final double height;
  final bool active;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final label = Align(
      alignment: AlignmentDirectional.centerStart,
      child: KMarqueeText(text, style: style, active: active),
    );
    return SizedBox(
      height: height,
      child: icon == null
          ? label
          : Row(
              children: [
                ExcludeSemantics(
                  child: Icon(icon, size: KIconSize.xs, color: style?.color),
                ),
                const SizedBox(width: KSpace.x1),
                Expanded(child: label),
              ],
            ),
    );
  }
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
