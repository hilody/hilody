import 'dart:ui' show lerpDouble;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../media/domain/cover_files.dart';
import '../../../../media/domain/track_art.dart';
import '../../../../playback/state/playback_providers.dart';
import '../../../../playback/state/track_info_providers.dart';
import '../../../../playback/ui/flight_source.dart';
import '../../../../playback/ui/play_pause_button.dart';
import '../../../../playback/ui/track_cover.dart';
import '../../../../playback/ui/transport_buttons.dart';
import 'now_playing_text_styles.dart';

const _stripCoverRadius = BorderRadius.all(Radius.circular(8));
const _nowPlayingCoverRadius = BorderRadius.all(Radius.circular(20));

/// The cover of the strip (and of the flight): grows from the source's size
/// to 72, its corners follow.
class StripCover extends ConsumerWidget {
  const StripCover({super.key, required this.rect, required this.t, this.look});

  final Rect rect;
  final double t;

  /// Look of the surface the flight starts from; null starts like the Now
  /// Playing cover.
  final FlightLook? look;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = ref.watch(nowPlayingProvider.select((n) => n.value?.trackId));
    final info = id == null ? null : ref.watch(trackInfoProvider(id)).value;
    return TrackCover(
      art: TrackArt.ofOrNone(info),
      size: rect.width > 120 ? CoverSize.full : CoverSize.thumb,
      dimension: rect.width,
      radius:
          BorderRadius.lerp(
            _stripCoverRadius,
            look?.coverRadius ?? _nowPlayingCoverRadius,
            1 - t,
          ) ??
          _stripCoverRadius,
    );
  }
}

/// Title and artist; the type size follows the flight.
/// Line heights of the title and artist on Now Playing and in the strip. The
/// flying text is laid out in the rect of the Now Playing title block, so the
/// two must agree or the flight overflows that rect by a few pixels.
const double nowPlayingTitleLineHeight = 1.2;
const double nowPlayingArtistLineHeight = 1.3;

/// Style between the strip's ([strip]) and the source's ([from]) at [amount]
/// (0 = strip, 1 = source), line height included.
TextStyle? _lerpFrom(TextStyle? strip, TextStyle from, double amount) =>
    TextStyle.lerp(
      strip?.copyWith(height: strip.height ?? from.height),
      from,
      amount,
    );

class StripText extends ConsumerWidget {
  const StripText({super.key, required this.t, this.look});

  final double t;

  /// Look of the surface the flight starts from; null starts like the Now
  /// Playing text.
  final FlightLook? look;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = ref.watch(nowPlayingProvider.select((n) => n.value?.trackId));
    final info = id == null ? null : ref.watch(trackInfoProvider(id)).value;
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final lookTitle = look?.title;
    final lookArtist = look?.artist;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          info?.title ?? '',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          // t = 0 is the Now Playing title, t = 1 the strip title.
          style: lookTitle != null
              ? _lerpFrom(stripTitleStyle(text), lookTitle, 1 - t)
              : TextStyle.lerp(
                  stripTitleStyle(text),
                  coverTitleStyle(text),
                  1 - t,
                )?.copyWith(height: nowPlayingTitleLineHeight),
        ),
        if (info?.artist != null && info!.artist!.isNotEmpty)
          _StripArtistLine(
            artist: info.artist!,
            style:
                (lookArtist != null
                        ? _lerpFrom(stripArtistStyle(text), lookArtist, 1 - t)
                        : TextStyle.lerp(
                            stripArtistStyle(text),
                            coverArtistStyle(text),
                            1 - t,
                          )?.copyWith(height: nowPlayingArtistLineHeight))
                    ?.copyWith(color: scheme.onSurfaceVariant),
            iconColor: scheme.onSurfaceVariant,
            t: t,
            hasIcon: look?.artistIcon ?? true,
          ),
      ],
    );
  }
}

/// Horizontal indent of the artist text on Now Playing: icon + gap.
const double _artistIconIndent = KIconSize.xs + KSpace.x1;

/// Artist line of [StripText]. When flying from Now Playing ([hasIcon]), the
/// text starts indented by [_artistIconIndent] beside [KIcons.artists] and
/// slides flush with the title as the icon fades out.
class _StripArtistLine extends StatelessWidget {
  const _StripArtistLine({
    required this.artist,
    required this.style,
    required this.iconColor,
    required this.t,
    required this.hasIcon,
  });

  final String artist;
  final TextStyle? style;
  final Color iconColor;
  final double t;
  final bool hasIcon;

  @override
  Widget build(BuildContext context) {
    final text = Text(
      artist,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
    if (!hasIcon) return text;
    final progress = t.clamp(0.0, 1.0);
    final iconOpacity = 1 - progress;
    final indent = _artistIconIndent * (1 - progress);
    return Stack(
      alignment: AlignmentDirectional.centerStart,
      children: [
        if (iconOpacity > 0)
          Opacity(
            opacity: iconOpacity,
            child: ExcludeSemantics(
              child: Icon(KIcons.artists, size: KIconSize.xs, color: iconColor),
            ),
          ),
        Padding(
          padding: EdgeInsetsDirectional.only(start: indent),
          child: text,
        ),
      ],
    );
  }
}

/// Play/pause of the strip: 56 dp with a light fill.
class StripPlay extends StatelessWidget {
  const StripPlay({super.key, required this.rect, required this.t});

  final Rect rect;
  final double t;

  @override
  Widget build(BuildContext context) => PlayPauseButton(
    filled: true,
    iconSize: lerpDouble(KIconSize.lg, KIconSize.xl, 1 - t),
    size: rect.width,
  );
}

/// Next of the strip: grows with the flight like the other pieces. A
/// [prominent] source (Now Playing) draws it in `onSurface`; the strip's own
/// is the quiet colour, so the flying one blends between the two with [t] and
/// changes in no single step at either end.
class StripNext extends StatelessWidget {
  const StripNext({super.key, required this.t, this.prominent = false});

  final double t;
  final bool prominent;

  @override
  Widget build(BuildContext context) {
    final next = NextButton(
      iconSize: lerpDouble(KIconSize.md, KIconSize.lg, 1 - t),
    );
    if (!prominent) return next;
    final scheme = Theme.of(context).colorScheme;
    return KIconButtonColors(
      rest: Color.lerp(scheme.onSurfaceVariant, scheme.onSurface, 1 - t),
      child: next,
    );
  }
}
