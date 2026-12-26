import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../foundation/format/duration_clock.dart';
import '../../../plugins/domain/package/lyrics_spec.dart';
import '../../domain/lyrics.dart';
import '../../domain/lyrics_display_prefs.dart';
import '../lyric_sweep.dart' show lyricUnsungOnCover;
import '../lyrics_text_styles.dart';
import 'chat_row.dart' show lyricGapSeconds;
import 'code_font.dart' show lyricsFace;
import 'lyric_rows.dart';
import 'lyrics_skin_paint.dart';

/// Finds the station and rail drawing of a row (tests read its painter).
const Key routeStationKey = ValueKey('route-station');

/// Width of the time column and of the track's column, and the space between
/// the columns.
const double _timeColumn = 40;
const double _trackColumn = 28;
const double _columnGap = 6;

/// Space under a station, and the least height of a music-only stretch.
const double _rowGap = 22;
const double _centeredRowGap = 30;
const double _stretchHeight = 100;
const double _deckStretchHeight = 56;

/// Top of a centred name: the track stops above it.
const double _centeredName = 32;

/// From this text scale on the times give their room to the names.
const double _bigText = 1.6;

/// Size of a station that is not sung, its box unchanged.
const double _restScale = 0.8;

/// Distance from the top of a row to the middle of its station: the middle of
/// the first row of words.
double routeStation(
  TextScaler scaler, {
  required double size,
  required bool ruby,
  required bool centered,
}) => centered ? 8 : scaler.scale(size) * (ruby ? .95 : .65);

/// Height a row has besides its words: the space under it, and the time above
/// a centred name.
double routeRowExtra(TextScaler scaler, {required bool centered}) => centered
    ? math.max(_centeredName, scaler.scale(16)) + _centeredRowGap
    : _rowGap;

/// The time column grows with the text of the times, 12 high.
double _timeWidth(TextScaler scaler) => scaler.scale(12) * _timeColumn / 12;

/// From the left edge of a row of [width] to the middle of the track.
double routeTrackX(
  TextScaler scaler, {
  required double width,
  required bool centered,
}) {
  if (centered) return width / 2;
  final time = scaler.scale(10) >= 10 * _bigText ? 0.0 : _timeWidth(scaler);
  return time + _columnGap + _trackColumn / 2;
}

/// The stretches of a row of [height] where the track is drawn, as tops and
/// bottoms; they run on to the [next] station, that far down the row below. A
/// centred track stops at the name.
List<(double, double)> routeRail({
  required double height,
  required double station,
  required double next,
  required bool centered,
  required bool gap,
}) => centered
    ? [(station, station + 20), (height - (gap ? 36 : 22), height + next)]
    : [(station, height + next)];

/// The row of the route style around the words of a lyric line: the time, the
/// station on the track and the line as its name. The train and the part of
/// the track being run are drawn over the list, not here.
class RouteRow extends StatefulWidget {
  const RouteRow({
    super.key,
    required this.data,
    required this.line,
    required this.phase,
    required this.dim,
    required this.align,
    required this.size,
    required this.ruby,
    required this.nextRuby,
    required this.duration,
    required this.onTap,
    required this.words,
    this.skin,
    this.deck,
  });

  /// Set on the Now Playing deck: rows stand closer, a stretch is lower, and
  /// nothing is said of a stanza sung again.
  final ({bool low, bool rtl})? deck;

  /// The skin whose colour the track takes.
  final LyricsSpec? skin;
  final LyricRow data;
  final LyricLine line;
  final LyricPhase phase;
  final LyricsDim dim;
  final LyricsAlign align;

  /// Font size of a line.
  final double size;

  /// Readings stand above the words.
  final bool ruby;

  /// The same for the next row shown, whose station the track runs to.
  final bool nextRuby;
  final Duration duration;
  final VoidCallback onTap;

  /// The words, built under the station's theme.
  final WidgetBuilder words;

  @override
  State<RouteRow> createState() => _RouteRowState();
}

class _RouteRowState extends State<RouteRow> {
  /// A mouse is over the row.
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final RouteRow(
      :data,
      :line,
      :phase,
      :dim,
      :align,
      :size,
      :ruby,
      :nextRuby,
      :duration,
      :onTap,
      :words,
    ) = widget;
    if (data.hidden) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final scaler = MediaQuery.textScalerOf(context);
    final gap = line.isGap;
    final centered = align == LyricsAlign.center;
    final big = scaler.scale(10) >= 10 * _bigText;
    final current = phase == LyricPhase.current;
    final station = routeStation(
      scaler,
      size: size,
      ruby: ruby,
      centered: centered,
    );
    final next = routeStation(
      scaler,
      size: size,
      ruby: nextRuby,
      centered: centered,
    );
    final deck = widget.deck;
    final again = data.again;
    final rowGap = deck == null
        ? _rowGap
        : deck.low
        ? 10.0
        : 14.0;

    final time = big
        ? null
        : Text(
            formatClock(line.time),
            maxLines: 1,
            softWrap: false,
            textAlign: centered ? TextAlign.left : TextAlign.right,
            style: theme.textTheme.labelMedium?.copyWith(
              color: scheme.onSurfaceVariant,
              fontSize: 12,
              height: 16 / 12,
              fontWeight: FontWeight.w500,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          );

    final name = Theme(
      // Other lines than the sung one are fainter than it, by the setting.
      data: theme.copyWith(
        extensions: [
          ...theme.extensions.values,
          // Under the mouse a name is as full as it gets.
          LyricsDimFloor(switch (dim) {
            _ when _hover && !current => 1,
            LyricsDim.light => .7,
            LyricsDim.strong => .58,
            LyricsDim.off => 1,
          }),
        ],
      ),
      child: KGroundAccent(
        // A name not sung yet has to read too.
        unsung: lyricUnsungOnCover,
        builder: (context, accent) {
          final inner = Theme.of(context);
          // There for every line, so the words keep their state when they
          // become the sung ones.
          return Theme(
            data: inner.copyWith(
              colorScheme: inner.colorScheme.copyWith(
                onSurface: current ? accent : scheme.onSurface,
              ),
            ),
            child: Builder(
              builder: gap
                  ? (context) => _Stretch(
                      start: line.time,
                      end: data.gapEnd!,
                      phase: phase,
                      size: size,
                      station: centered ? null : station,
                      deck: deck != null,
                    )
                  : words,
            ),
          );
        },
      ),
    );

    final scaled = TweenAnimationBuilder<double>(
      tween: Tween(end: current || gap ? 1 : _restScale),
      duration: duration,
      curve: KMotion.lyricStepCurve,
      builder: (context, scale, child) => Transform.scale(
        scale: scale,
        alignment: centered ? Alignment.topCenter : Alignment.topLeft,
        // Centred, the name itself starts at its top.
        origin: Offset(0, centered ? 0 : station),
        child: child,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: centered
            ? CrossAxisAlignment.stretch
            : CrossAxisAlignment.start,
        children: [
          name,
          if (again != null && deck == null)
            ExcludeSemantics(
              child: Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Center(
                  widthFactor: centered ? null : 1,
                  heightFactor: 1,
                  child: DecoratedBox(
                    decoration: ShapeDecoration(
                      color: scheme.tertiaryContainer,
                      shape: const StadiumBorder(),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 2,
                      ),
                      child: Text(
                        l10n.lyricsRouteAgain(again),
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: scheme.onTertiaryContainer,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );

    final Widget body = centered
        ? Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: math.max(_centeredName, scaler.scale(16)),
                child: time == null
                    ? null
                    : ExcludeSemantics(
                        child: Row(
                          textDirection: TextDirection.ltr,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Spacer(),
                            const SizedBox(width: 52),
                            Expanded(child: time),
                          ],
                        ),
                      ),
              ),
              scaled,
            ],
          )
        : Row(
            textDirection: TextDirection.ltr,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (time != null)
                ExcludeSemantics(
                  child: SizedBox(
                    width: _timeWidth(scaler),
                    child: Padding(
                      padding: EdgeInsets.only(top: math.max(0, station - 8)),
                      child: time,
                    ),
                  ),
                ),
              const SizedBox(width: _columnGap * 2 + _trackColumn + 6),
              Expanded(
                child: Align(
                  alignment: Alignment.topLeft,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 620),
                    child: scaled,
                  ),
                ),
              ),
            ],
          );

    return Padding(
      // The list leaves the same room on both sides; names want more on the
      // right.
      padding: EdgeInsets.only(right: centered ? 0 : KSpace.x2),
      child: RepaintBoundary(
        child: Semantics(
          button: true,
          selected: current,
          label: gap ? l10n.lyricsGapLabel : null,
          onTapHint: l10n.lyricsSeekHint(formatClock(line.time)),
          child: InkWell(
            onTap: onTap,
            onHover: (over) => setState(() => _hover = over),
            borderRadius: KRadius.md,
            child: lyricsSkinTrack(
              widget.skin,
              (context, track) => CustomPaint(
                key: routeStationKey,
                painter: RouteStationPainter(
                  station: station,
                  next: next,
                  centered: centered,
                  gap: gap,
                  hub: again != null,
                  last: data.last,
                  reached: phase != LyricPhase.upcoming,
                  passed: phase == LyricPhase.past,
                  scheme: track,
                  trackX: (width) =>
                      routeTrackX(scaler, width: width, centered: centered),
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: !gap
                        ? 0
                        : deck == null
                        ? _stretchHeight
                        : _deckStretchHeight,
                  ),
                  child: Padding(
                    padding: EdgeInsets.only(
                      bottom: switch ((gap, centered)) {
                        // The track goes on 36 above the end of the row.
                        (true, true) => 40,
                        (true, false) => 0,
                        (false, true) => _centeredRowGap,
                        (false, false) => rowGap,
                      },
                    ),
                    child: body,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The seconds of a music-only stretch, under no name. Once passed only its
/// station is left.
class _Stretch extends ConsumerWidget {
  const _Stretch({
    required this.start,
    required this.end,
    required this.phase,
    required this.size,
    required this.station,
    required this.deck,
  });

  /// On the Now Playing deck.
  final bool deck;

  final Duration start;
  final Duration end;
  final LyricPhase phase;
  final double size;

  /// The seconds stand beside the station, this far down; null centres them
  /// under it.
  final double? station;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (phase == LyricPhase.past) return const SizedBox.shrink();
    final current = phase == LyricPhase.current;
    final (total: _, :left) = lyricGapSeconds(
      ref,
      start: start,
      end: end,
      running: current,
    );
    final theme = Theme.of(context);
    final ink = theme.colorScheme.onSurface;
    var style = theme.textTheme.bodyMedium!.copyWith(
      color: current
          ? ink
          : ink.withValues(alpha: theme.extension<LyricsDimFloor>()!.alpha),
      fontSize: size * (current ? .68 : .56),
      height: 1.3,
      fontWeight: FontWeight.w500,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final label = AppLocalizations.of(context).lyricsChatGapLeft(left);
    // Read at a glance there: at least 14, as large as a skin's face looks.
    if (deck) {
      style = lyricsFace(
        style.copyWith(fontSize: math.max(14, style.fontSize!)),
        label,
      );
    }
    final half =
        MediaQuery.textScalerOf(context).scale(style.fontSize!) *
        style.height! /
        2;
    return ExcludeSemantics(
      child: Padding(
        padding: EdgeInsets.only(top: math.max(0, (station ?? 0) - half)),
        child: Text(
          label,
          textAlign: station == null ? TextAlign.center : null,
          style: style,
        ),
      ),
    );
  }
}

/// The track from one station to the next, then the station. A passed row has
/// its track in the primary colour; the one being run stays plain here.
class RouteStationPainter extends CustomPainter {
  const RouteStationPainter({
    required this.station,
    required this.next,
    required this.centered,
    required this.gap,
    required this.hub,
    required this.last,
    required this.reached,
    required this.passed,
    required this.scheme,
    required this.trackX,
  });

  final double station;

  /// [station] of the next row.
  final double next;
  final bool centered;
  final bool gap;

  /// First line of a stanza sung again.
  final bool hub;
  final bool last;
  final bool reached;
  final bool passed;
  final ColorScheme scheme;
  final double Function(double width) trackX;

  @override
  void paint(Canvas canvas, Size size) {
    final x = trackX(size.width);
    if (!last) {
      final rail = Paint()
        ..color = passed
            ? scheme.primary
            : scheme.onSurface.withValues(alpha: .24);
      final spans = routeRail(
        height: size.height,
        station: station,
        next: next,
        centered: centered,
        gap: gap,
      );
      for (final (top, bottom) in spans) {
        paintRouteRail(canvas, x, top, bottom, rail, dashed: gap);
      }
    }
    final at = Offset(x, station);
    final ring = Paint()
      ..color = reached ? scheme.primary : scheme.onSurfaceVariant;
    final inside = Paint()..color = scheme.surface;
    if (hub) {
      canvas
        ..drawCircle(at, 10, ring)
        ..drawCircle(at, 7, inside)
        ..drawCircle(at, 4, Paint()..color = scheme.tertiary);
    } else {
      final radius = gap ? 5.0 : 8.0;
      canvas
        ..drawCircle(at, radius, ring)
        ..drawCircle(at, radius - (gap ? 3 : 4), inside);
    }
  }

  @override
  bool shouldRepaint(RouteStationPainter old) =>
      old.station != station ||
      old.next != next ||
      old.centered != centered ||
      old.gap != gap ||
      old.hub != hub ||
      old.last != last ||
      old.reached != reached ||
      old.passed != passed ||
      old.scheme != scheme;
}

/// The rail, 6 wide around [x]; [dashed] over a music-only stretch, the
/// dashes counted from [top] unless [from] says where they started.
void paintRouteRail(
  Canvas canvas,
  double x,
  double top,
  double bottom,
  Paint paint, {
  required bool dashed,
  double? from,
}) {
  if (!dashed) {
    canvas.drawRect(Rect.fromLTRB(x - 3, top, x + 3, bottom), paint);
    return;
  }
  for (var y = from ?? top; y < bottom; y += 14) {
    final end = math.min(y + 8, bottom);
    if (end > top) {
      canvas.drawRect(
        Rect.fromLTRB(x - 3, math.max(y, top), x + 3, end),
        paint,
      );
    }
  }
}
