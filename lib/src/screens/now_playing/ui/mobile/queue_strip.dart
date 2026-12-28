import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../media/domain/cover_files.dart';
import '../../../../media/domain/track_art.dart';
import '../../../../playback/state/playback_position_provider.dart';
import '../../../../playback/state/playback_providers.dart';
import '../../../../playback/state/track_info_providers.dart';
import '../../../../playback/ui/bubble_progress_ring.dart';
import '../../../../playback/ui/flight_source.dart';
import '../../../../playback/ui/play_mark_for.dart';
import '../../../../playback/ui/play_pause_button.dart';
import '../../../../playback/ui/track_cover.dart';
import '../../../../playback/ui/transport_buttons.dart';
import 'now_playing_text_styles.dart';

const _stripCoverRadius = BorderRadius.all(Radius.circular(8));
const _nowPlayingCoverRadius = BorderRadius.all(Radius.circular(20));

/// Default [FlightLook] of the Now Playing page.
FlightLook nowPlayingFlightLook(
  TextTheme text, {
  bool bleed = false,
  Color? shade,
  double shadeHeight = 0,
  ArcGeometry? arc,
  double? album,
  double? label,
  double? decodeSize,
  Axis fadeAxis = Axis.vertical,
  double Function()? turn,
  bool Function()? paused,
}) => FlightLook(
  title: coverTitleStyle(text)?.copyWith(height: nowPlayingTitleLineHeight),
  artist: coverArtistStyle(text)?.copyWith(height: nowPlayingArtistLineHeight),
  coverRadius: label != null
      ? BorderRadius.circular(label / 2)
      : bleed || arc != null
      ? BorderRadius.zero
      : album != null
      ? KDiscCover.albumRadius
      : _nowPlayingCoverRadius,
  coverDecodeSize: label ?? album ?? decodeSize,
  coverTurn: turn,
  coverPaused: paused,
  coverOnRecord: label != null || album != null,
  coverArc: arc,
  coverFade: !bleed
      ? 0
      : fadeAxis == Axis.vertical
      ? NowPlayingBleed.fade
      : NowPlayingBleed.sideFade,
  coverFadeAxis: fadeAxis,
  coverShade: shade,
  coverShadeHeight: shadeHeight,
  prominentNext: true,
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
    final fade = _fadeAt(t);
    final round = from?.coverArc ?? to?.coverArc;
    final bleed =
        round != null || (from?.coverFade ?? 0) > 0 || (to?.coverFade ?? 0) > 0;
    final fullDecode =
        decodeSize ??
        from?.coverDecodeSize ??
        to?.coverDecodeSize ??
        NowPlayingCoverBox.fullDecodeSizeOf(context, bleed: bleed);
    final cover = Stack(
      fit: StackFit.passthrough,
      children: [
        TrackCover(
          art: art,
          size: CoverSize.thumb,
          dimension: rect.width,
          decodeSize: KMediaCard.coverSize,
          radius: round == null ? radius : BorderRadius.zero,
        ),
        TrackCover(
          art: art,
          size: CoverSize.full,
          dimension: rect.width,
          decodeSize: fullDecode,
          radius: round == null ? radius : BorderRadius.zero,
          blankUntilImage: true,
        ),
      ],
    );
    final turn = from?.coverTurn == null && to?.coverTurn == null
        ? null
        : coverTurnBetween(
            from?.coverTurn,
            to?.coverTurn,
            _isPill(from) || _isPill(to)
                ? pillTurnShare(t, pillFirst: _isPill(from))
                : t,
          );
    // The turntable draws its label around the picture; any other turned
    // cover (the floating pill's) only turns, whatever shape it takes.
    if (from?.coverPaused != null || to?.coverPaused != null) {
      return _label(cover, turn!);
    }
    final shaped = _shaped(context, cover, radius, round, fade);
    return turn == null ? shaped : Transform.rotate(angle: turn, child: shaped);
  }

  static bool _isPill(FlightLook? look) =>
      look?.coverTurn != null && look?.coverPaused == null;

  /// The cover in the shape the flight has at [t].
  Widget _shaped(
    BuildContext context,
    Widget cover,
    BorderRadius radius,
    ArcGeometry? round,
    ({double depth, double strength}) fade,
  ) {
    if (round != null) return _round(context, cover, round, radius);
    if (fade.depth == 0 || fade.strength == 0) return cover;
    final stops = NowPlayingBleed.fadeStops(fade.depth);
    // Over what flies behind it: the ground is not at hand out here.
    final look = (to?.coverFade ?? 0) > 0 ? to : from;
    final across = look?.coverFadeAxis == Axis.horizontal;
    final faded = ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (bounds) => LinearGradient(
        begin: across ? Alignment.centerLeft : Alignment.topCenter,
        end: across ? Alignment.centerRight : Alignment.bottomCenter,
        colors: [
          Colors.black,
          for (final s in stops)
            Colors.black.withValues(alpha: 1 - fade.strength * s.coverage),
        ],
        stops: [0, for (final s in stops) s.stop],
      ).createShader(bounds),
      child: cover,
    );
    // The page draws its shade over its picture: the cover flying over the
    // page draws the same one, coming and going with the fade.
    final shade = look?.coverShade;
    if (shade == null) return faded;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        faded,
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: math.min(look!.coverShadeHeight, rect.height),
          child: KStatusScrim(color: shade, strength: fade.strength),
        ),
      ],
    );
  }

  /// The cover turning from the round edge into the other look's shape: the
  /// rim and the status shade go over the first stretch of the way and come
  /// back over the last.
  Widget _round(
    BuildContext context,
    Widget cover,
    ArcGeometry arc,
    BorderRadius radius,
  ) {
    final leaving = from?.coverArc != null;
    final p = (leaving ? t : 1 - t).clamp(0.0, 1.0);
    final strength = (1 - p / arcRimSpan).clamp(0.0, 1.0);
    final look = leaving ? from! : to!;
    final shade = look.coverShade;
    return ClipPath(
      clipper: _FlightClip(arc, p, radius),
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          cover,
          if (strength > 0)
            Positioned.fill(
              child: CustomPaint(painter: _FlightRim(arc, strength)),
            ),
          if (shade != null && strength > 0)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: math.min(look.coverShadeHeight, rect.height),
              child: KStatusScrim(color: shade, strength: strength),
            ),
        ],
      ),
    );
  }

  /// The turntable's label: it leaves its record over the first 30 % of the
  /// way and is back on it over the last.
  Widget _label(Widget cover, double turn) {
    final leaving = from?.coverPaused != null;
    final look = leaving ? from! : to!;
    return KRecordLabel(
      labelShare: turntableLabelShare,
      holeShare: turntableHoleShare,
      paused: look.coverPaused!(),
      strength: (1 - (leaving ? t : 1 - t) / recordFadeShare).clamp(0.0, 1.0),
      angle: turn,
      child: cover,
    );
  }

  /// The faded share of the cover and how far that fade has come in: it
  /// builds over the last 30 % towards a look that has it.
  ({double depth, double strength}) _fadeAt(double t) {
    const span = 0.3;
    final start = from?.coverFade ?? 0, end = to?.coverFade ?? 0;
    if (end > 0) {
      return (depth: end, strength: ((t - 1 + span) / span).clamp(0.0, 1.0));
    }
    return (depth: start, strength: (1 - t / span).clamp(0.0, 1.0));
  }
}

class _FlightClip extends CustomClipper<Path> {
  const _FlightClip(this.arc, this.p, this.radius);

  final ArcGeometry arc;
  final double p;
  final BorderRadius radius;

  @override
  Path getClip(Size size) => arcFlightPath(arc, size, p, radius);

  @override
  bool shouldReclip(_FlightClip old) =>
      old.arc != arc || old.p != p || old.radius != radius;
}

/// The rim of the round cover, stretched with the flying box.
class _FlightRim extends CustomPainter {
  const _FlightRim(this.arc, this.strength);

  final ArcGeometry arc;
  final double strength;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / arc.width, size.height / arc.coverHeight);
    paintArcRim(canvas, arc, strength: strength);
  }

  @override
  bool shouldRepaint(_FlightRim old) =>
      old.arc != arc || old.strength != strength;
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
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Artist line of [StripText].
class _StripArtistLine extends StatelessWidget {
  const _StripArtistLine({required this.artist, required this.style});

  final String artist;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) =>
      Text(artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: style);
}

/// The disc and glyph scale together between the two play controls.
class StripPlay extends StatelessWidget {
  const StripPlay({
    super.key,
    required this.rect,
    required this.t,
    this.from,
    this.to,
  });

  final Rect rect;
  final double t;
  final FlightLook? from;
  final FlightLook? to;

  @override
  Widget build(BuildContext context) {
    final progress = t.clamp(0.0, 1.0);
    final inset = lerpDouble(
      from?.playInset ?? 0,
      to?.playInset ?? 0,
      progress,
    )!;
    final plain = from?.plainPlay ?? false;
    final button = PlayPauseButton(
      filled: true,
      fill: plain ? progress : 1,
      size: rect.width - 2 * inset,
      iconSize: lerpDouble(
        from?.playIconSize ?? KIconSize.xl,
        to?.playIconSize ?? KIconSize.lg,
        progress,
      ),
    );
    if (!plain) return Center(child: button);
    // The pill's ring leaves as the disc comes. While the song loads the
    // button draws its own.
    final scheme = Theme.of(context).colorScheme;
    return Consumer(
      child: button,
      builder: (context, ref, button) => CustomPaint(
        foregroundPainter: ref.watch(loadingVisibleProvider)
            ? null
            : KRingArcPainter(
                AlwaysStoppedAnimation((
                  start: 0,
                  sweep: ringShare(ref.read(playbackPositionProvider).value),
                  dashed: false,
                )),
                track: scheme.outlineVariant.withValues(
                  alpha: scheme.outlineVariant.a * (1 - progress),
                ),
                done: scheme.primary.withValues(
                  alpha: scheme.primary.a * (1 - progress),
                ),
              ),
        child: Center(child: button),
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
    this.appearing = false,
  });

  final double t;
  final FlightLook? from;
  final FlightLook? to;
  final bool scaleWithTransform;

  /// [from] does not show Next: its colour comes in with [t].
  final bool appearing;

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
    if (!fromProminent && !toProminent && !appearing) return next;
    final scheme = Theme.of(context).colorScheme;
    final prominence = lerpDouble(
      fromProminent ? 1 : 0,
      toProminent ? 1 : 0,
      progress,
    )!;
    final color = Color.lerp(
      scheme.onSurfaceVariant,
      scheme.onSurface,
      prominence,
    )!;
    return KIconButtonColors(
      rest: appearing ? color.withValues(alpha: color.a * progress) : color,
      child: next,
    );
  }
}
