import 'dart:math' as math;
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

/// Default [FlightLook] of the Now Playing page.
FlightLook nowPlayingFlightLook(TextTheme text) => FlightLook(
  title: coverTitleStyle(text)?.copyWith(height: nowPlayingTitleLineHeight),
  artist: coverArtistStyle(text)?.copyWith(height: nowPlayingArtistLineHeight),
  coverRadius: _nowPlayingCoverRadius,
  prominentNext: true,
  artistIcon: true,
  playFilled: true,
  playIconSize: KIconSize.xl,
  nextIconSize: KIconSize.lg,
);

const _stripMaxTextScale = 1.5;

/// Default [FlightLook] of the queue strip.
FlightLook stripFlightLook(TextTheme text) => FlightLook(
  title: stripTitleStyle(text),
  artist: stripArtistStyle(text),
  coverRadius: _stripCoverRadius,
  prominentNext: false,
  artistIcon: false,
  playFilled: true,
  maxTextScale: _stripMaxTextScale,
  playIconSize: KIconSize.lg,
  nextIconSize: KIconSize.md,
);

/// The flying cover: scales smoothly between [from] and [to] while keeping a
/// constant decode size for both the thumbnail below and the sharp full cover
/// above, so no frame blanks or re-decodes while resizing.
class StripCover extends ConsumerWidget {
  const StripCover({
    super.key,
    required this.rect,
    required this.t,
    this.from,
    this.to,
    this.decodeSize,
  });

  final Rect rect;
  final double t;

  /// Look at t = 0; null defaults to the Now Playing cover.
  final FlightLook? from;

  /// Look at t = 1; null defaults to the queue strip cover.
  final FlightLook? to;

  /// Fixed logical decode size for the full-resolution cover; defaults to the
  /// full Now Playing cover size for the window width.
  final double? decodeSize;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = ref.watch(nowPlayingProvider.select((n) => n.value?.trackId));
    final info = id == null ? null : ref.watch(trackInfoProvider(id)).value;
    final art = TrackArt.ofOrNone(info);
    final radius =
        BorderRadius.lerp(
          from?.coverRadius ?? _nowPlayingCoverRadius,
          to?.coverRadius ?? _stripCoverRadius,
          t.clamp(0.0, 1.0),
        ) ??
        _stripCoverRadius;
    final fullDecode =
        decodeSize ?? NowPlayingCoverBox.fullDecodeSizeOf(context);
    return Stack(
      fit: StackFit.passthrough,
      children: [
        TrackCover(
          art: art,
          size: CoverSize.thumb,
          dimension: rect.width,
          decodeSize: KMediaCard.coverSize,
          radius: radius,
        ),
        TrackCover(
          art: art,
          size: CoverSize.full,
          dimension: rect.width,
          decodeSize: fullDecode,
          radius: radius,
          blankUntilImage: true,
        ),
      ],
    );
  }
}

/// Line heights of the title and artist on Now Playing and in the strip. The
/// flying text is laid out in the rect of the Now Playing title block, so the
/// two must agree or the flight overflows that rect by a few pixels.
const double nowPlayingTitleLineHeight = 1.2;
const double nowPlayingArtistLineHeight = 1.3;

/// Interpolates between [from] and [to] at [t] (0 = from, 1 = to), preserving
/// explicit line height when only one end specifies it.
TextStyle? _lerpStyle(TextStyle? from, TextStyle? to, double t) {
  final f = from?.copyWith(height: from.height ?? to?.height);
  final dest = to?.copyWith(height: to.height ?? from?.height);
  return TextStyle.lerp(f, dest, t);
}

/// Title and artist flying between [from] and [to].
class StripText extends ConsumerWidget {
  const StripText({
    super.key,
    required this.t,
    this.from,
    this.to,
    this.scaleWithTransform = false,
  });

  final double t;

  /// Look at t = 0; null defaults to Now Playing text.
  final FlightLook? from;

  /// Look at t = 1; null defaults to queue strip text.
  final FlightLook? to;

  /// When true, lays out text once at its destination (Now Playing) font size
  /// and scales down toward the start look via a [Transform.scale] so glyphs
  /// do not jitter across frames.
  final bool scaleWithTransform;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = ref.watch(nowPlayingProvider.select((n) => n.value?.trackId));
    final info = id == null ? null : ref.watch(trackInfoProvider(id)).value;
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final progress = t.clamp(0.0, 1.0);

    final fromTitle =
        from?.title ??
        coverTitleStyle(text)?.copyWith(height: nowPlayingTitleLineHeight);
    final toTitle = to?.title ?? stripTitleStyle(text);
    final fromArtist =
        from?.artist ??
        coverArtistStyle(text)?.copyWith(height: nowPlayingArtistLineHeight);
    final toArtist = to?.artist ?? stripArtistStyle(text);

    final iconPresence = lerpDouble(
      (from?.artistIcon ?? true) ? 1 : 0,
      (to?.artistIcon ?? false) ? 1 : 0,
      progress,
    )!;

    final media = MediaQuery.of(context);
    final rawScale = media.textScaler.scale(1);
    final fromScale = from?.maxTextScale != null
        ? math.min(rawScale, from!.maxTextScale!)
        : rawScale;
    final toCap = to == null ? _stripMaxTextScale : to!.maxTextScale;
    final toScale = toCap != null ? math.min(rawScale, toCap) : rawScale;

    if (scaleWithTransform) {
      final fromPx = (fromTitle?.fontSize ?? 16) * fromScale;
      final toPx = (toTitle?.fontSize ?? 22) * toScale;
      final startRatio = toPx > 0 ? (fromPx / toPx).clamp(0.5, 2.0) : 1.0;
      final scale = lerpDouble(startRatio, 1.0, progress)!;
      final content = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            info?.title ?? '',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: toTitle,
          ),
          if (info?.artist != null && info!.artist!.isNotEmpty)
            _StripArtistLine(
              artist: info.artist!,
              style: toArtist?.copyWith(color: scheme.onSurfaceVariant),
              iconColor: scheme.onSurfaceVariant,
              iconPresence: iconPresence,
            ),
        ],
      );
      return MediaQuery(
        data: media.copyWith(textScaler: TextScaler.linear(toScale)),
        child: ClipRect(
          child: OverflowBox(
            minHeight: 0,
            maxHeight: double.infinity,
            alignment: AlignmentDirectional.centerStart,
            child: Transform.scale(
              scale: scale,
              alignment: AlignmentDirectional.centerStart,
              child: content,
            ),
          ),
        ),
      );
    }

    final effectiveScale = lerpDouble(fromScale, toScale, progress)!;

    return MediaQuery(
      data: media.copyWith(textScaler: TextScaler.linear(effectiveScale)),
      child: ClipRect(
        child: OverflowBox(
          minHeight: 0,
          maxHeight: double.infinity,
          alignment: AlignmentDirectional.centerStart,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                info?.title ?? '',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _lerpStyle(fromTitle, toTitle, progress),
              ),
              if (info?.artist != null && info!.artist!.isNotEmpty)
                _StripArtistLine(
                  artist: info.artist!,
                  style: _lerpStyle(
                    fromArtist,
                    toArtist,
                    progress,
                  )?.copyWith(color: scheme.onSurfaceVariant),
                  iconColor: scheme.onSurfaceVariant,
                  iconPresence: iconPresence,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Horizontal indent of the artist text on Now Playing: icon + gap.
const double _artistIconIndent = KIconSize.xs + KSpace.x1;

/// Artist line of [StripText]. When either end draws a leading icon, the text
/// slides smoothly between indented and flush as the icon fades.
class _StripArtistLine extends StatelessWidget {
  const _StripArtistLine({
    required this.artist,
    required this.style,
    required this.iconColor,
    required this.iconPresence,
  });

  final String artist;
  final TextStyle? style;
  final Color iconColor;
  final double iconPresence;

  @override
  Widget build(BuildContext context) {
    final text = Text(
      artist,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
    if (iconPresence <= 0) return text;
    final p = iconPresence.clamp(0.0, 1.0);
    return Stack(
      alignment: AlignmentDirectional.centerStart,
      children: [
        Opacity(
          opacity: p,
          child: ExcludeSemantics(
            child: Icon(KIcons.artists, size: KIconSize.xs, color: iconColor),
          ),
        ),
        Padding(
          padding: EdgeInsetsDirectional.only(start: _artistIconIndent * p),
          child: text,
        ),
      ],
    );
  }
}

/// Play/pause flying between [from] and [to]; fades the filled disc in or out
/// when one end is plain and the other is filled.
class StripPlay extends StatelessWidget {
  const StripPlay({
    super.key,
    required this.rect,
    required this.t,
    this.from,
    this.to,
    this.scaleWithTransform = false,
  });

  final Rect rect;
  final double t;
  final FlightLook? from;
  final FlightLook? to;
  final bool scaleWithTransform;

  @override
  Widget build(BuildContext context) {
    final progress = t.clamp(0.0, 1.0);
    final fromFilled = from?.playFilled ?? true;
    final toFilled = to?.playFilled ?? true;
    final fromIcon = from?.playIconSize ?? KIconSize.xl;
    final toIcon = to?.playIconSize ?? KIconSize.lg;
    final iconSize = scaleWithTransform
        ? toIcon
        : lerpDouble(fromIcon, toIcon, progress);
    final iconScale = scaleWithTransform && toIcon > 0
        ? lerpDouble(fromIcon / toIcon, 1.0, progress)!
        : 1.0;
    final fillAlpha = lerpDouble(
      fromFilled ? 1 : 0,
      toFilled ? 1 : 0,
      progress,
    )!;
    Widget wrapScale(Widget child) => scaleWithTransform
        ? Transform.scale(scale: iconScale, child: child)
        : child;
    if (fillAlpha >= 1) {
      return wrapScale(
        PlayPauseButton(filled: true, iconSize: iconSize, size: rect.width),
      );
    }
    if (fillAlpha <= 0) {
      return Center(
        child: wrapScale(PlayPauseButton(filled: false, iconSize: iconSize)),
      );
    }
    return wrapScale(
      Stack(
        alignment: Alignment.center,
        children: [
          Opacity(
            opacity: fillAlpha,
            child: PlayPauseButton(
              filled: true,
              iconSize: iconSize,
              size: rect.width,
            ),
          ),
          Opacity(
            opacity: 1 - fillAlpha,
            child: PlayPauseButton(filled: false, iconSize: iconSize),
          ),
        ],
      ),
    );
  }
}

/// Next flying between [from] and [to]: blends both icon size and colour.
class StripNext extends StatelessWidget {
  const StripNext({
    super.key,
    required this.t,
    this.from,
    this.to,
    this.scaleWithTransform = false,
  });

  final double t;
  final FlightLook? from;
  final FlightLook? to;
  final bool scaleWithTransform;

  @override
  Widget build(BuildContext context) {
    final progress = t.clamp(0.0, 1.0);
    final fromProminent = from?.prominentNext ?? true;
    final toProminent = to?.prominentNext ?? false;
    final fromIcon = from?.nextIconSize ?? KIconSize.lg;
    final toIcon = to?.nextIconSize ?? KIconSize.md;
    final iconSize = scaleWithTransform
        ? toIcon
        : lerpDouble(fromIcon, toIcon, progress);
    final iconScale = scaleWithTransform && toIcon > 0
        ? lerpDouble(fromIcon / toIcon, 1.0, progress)!
        : 1.0;
    Widget next = NextButton(iconSize: iconSize);
    if (scaleWithTransform) {
      next = Transform.scale(scale: iconScale, child: next);
    }
    if (!fromProminent && !toProminent) return next;
    final scheme = Theme.of(context).colorScheme;
    final prominence = lerpDouble(
      fromProminent ? 1 : 0,
      toProminent ? 1 : 0,
      progress,
    )!;
    return KIconButtonColors(
      rest: Color.lerp(scheme.onSurfaceVariant, scheme.onSurface, prominence),
      child: next,
    );
  }
}
