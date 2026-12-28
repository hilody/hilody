import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../plugins/domain/package/lyrics_spec.dart';
import '../../domain/lyrics.dart';
import '../../domain/lyrics_display_prefs.dart';
import '../lyric_clock.dart';
import '../lyric_sweep.dart';
import 'lyric_rows.dart';
import 'lyrics_skin_paint.dart';
import 'lyrics_style_look.dart';
import 'route_row.dart';
import 'route_train.dart';

/// The top of the sung station stands this far down.
const double _anchor = 0.34;

/// Space beside the list, at most this much less than the list style has, and
/// beside a centred track.
const double _edge = 12;
const double _inset = 28;

const double _stillTrain = 28;

class _StillTrainPainter extends CustomPainter {
  const _StillTrainPainter(this.scheme);

  final ColorScheme scheme;

  @override
  void paint(Canvas canvas, Size size) =>
      paintRouteTrain(canvas, Offset.zero & size, scheme);

  @override
  bool shouldRepaint(_StillTrainPainter old) => old.scheme != scheme;
}

/// The train line: a station per line, and a train that runs between them.
class RouteLyricsLook extends LyricsStyleLook {
  RouteLyricsLook(this.lines, {this.skin});

  final List<LyricLine> lines;
  final LyricsSpec? skin;
  late final List<LyricRow> _rows = lyricRows(lines);
  late final List<Duration?> _ends = routeLegEnds(lines, _rows);
  RouteTrain? _train;

  @override
  double anchor({required bool replies}) => _anchor;

  @override
  bool get anchorsTop => true;

  @override
  bool get shapedByAlign => true;

  @override
  LyricsAlign aligned(LyricsAlign set) => lyricsSkinAlign(skin?.align, set);

  @override
  double listPadding(double side, {required bool centered}) =>
      centered ? _inset : math.max(_edge, side - _inset);

  @override
  LyricsDim wordsDim(LyricsDim set) => LyricsDim.light;

  // The sung name is in the accent colour.
  @override
  double unsung(double place, ColorScheme scheme) => lyricUnsungOnCover;

  @override
  bool get tintsSungName => true;

  @override
  bool get marksPast => true;

  /// A short stretch without words belongs to the leg of the line before it.
  @override
  int shownLine(int index) {
    var i = index;
    while (i >= 0 && i < _rows.length && _rows[i].hidden) {
      i--;
    }
    return i;
  }

  int _next(int index) => _rows.indexWhere((r) => !r.hidden, index + 1);

  @override
  bool nextRuby(int index, bool Function(int index) ruby) {
    final next = _next(index);
    return next >= 0 && ruby(next);
  }

  @override
  Widget row(BuildContext context, LyricsRowParts parts) => RouteRow(
    deck: parts.deck == null
        ? null
        : (low: parts.deck!.low, rtl: parts.deck!.rtl),
    data: _rows[parts.index],
    line: parts.line,
    phase: parts.phase,
    dim: parts.dim,
    align: parts.align,
    size: parts.size,
    ruby: parts.ruby,
    nextRuby: parts.nextRuby,
    duration: parts.duration,
    onTap: parts.onTap,
    words: parts.words,
    skin: skin,
  );

  @override
  double rowExtra(TextScaler scaler, {required bool centered}) =>
      routeRowExtra(scaler, centered: centered);

  @override
  double extent(int? index, double line, TextScaler scaler) {
    // As for a chat row: a height of its own for every row.
    if (index == null) return 0;
    final row = _rows[index];
    if (row.hidden) return 0;
    if (lines[index].isGap) return 100;
    final note = scaler.scale(12) * 1.33;
    return line + (row.again != null ? note + 10 : 0);
  }

  // The train runs by the lines' own times, word times or not.
  @override
  bool get clocksEveryLine => true;

  /// The words of the line and, for the train, on to the next line.
  @override
  LyricRange? clockRange(int index, LyricRange? words) {
    if (_rows[index].last) return words;
    final end = _ends[index];
    if (end == null) return words;
    final time = lines[index].time;
    return (
      from: words == null || time < words.from ? time : words.from,
      to: words == null || end > words.to ? end : words.to,
    );
  }

  @override
  void attach({
    required ValueListenable<int> active,
    required Listenable scroll,
    required ValueListenable<Duration>? clock,
    required ValueListenable<KLocateSide> browsing,
    required VoidCallback follow,
  }) => _train = RouteTrain(
    lines: lines,
    rows: _rows,
    ends: _ends,
    active: active,
    scroll: scroll,
    clock: clock,
  );

  @override
  Widget? over(LyricsOverParts parts) {
    final train = _train!
      ..still = parts.still
      ..pixel = 1 / MediaQuery.devicePixelRatioOf(parts.context);
    return RepaintBoundary(
      key: routeTrainKey,
      child: lyricsSkinTrack(
        skin,
        (context, scheme) => CustomPaint(
          key: train.frame,
          painter: RouteTrainPainter(
            train: train,
            built: parts.built,
            list: parts.list,
            station: (i) => routeStation(
              parts.scaler,
              size: parts.size,
              ruby: parts.ruby(i),
              centered: parts.centered,
            ),
            centered: parts.centered,
            scaler: parts.scaler,
            scheme: scheme,
          ),
        ),
      ),
    );
  }

  @override
  Widget stillRow(Widget row, {required double size}) => Stack(
    clipBehavior: Clip.none,
    children: [
      row,
      // Just under the station, on its way to the next.
      Positioned(
        left:
            routeTrackX(TextScaler.noScaling, width: 0, centered: false) -
            _stillTrain / 2,
        top:
            routeStation(
              TextScaler.noScaling,
              size: size,
              ruby: false,
              centered: false,
            ) +
            KSpace.x2,
        child: lyricsSkinTrack(
          skin,
          (context, scheme) => CustomPaint(
            size: const Size.square(_stillTrain),
            painter: _StillTrainPainter(scheme),
          ),
        ),
      ),
    ],
  );

  // A row can grow without a scroll: a translation arriving while paused.
  @override
  Widget wrap(Widget view) => NotificationListener<ScrollMetricsNotification>(
    onNotification: (_) {
      _train?.moved();
      return false;
    },
    child: view,
  );

  @override
  void dispose() => _train?.dispose();

  @override
  bool get scrollsOnDeck => true;

  // The space under a station.
  @override
  double deckTail(bool low) => low ? 10 : 14;

  // The names stay by their track.
  @override
  bool get rtlStaysLeft => true;
}
