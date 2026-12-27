import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable, clampDouble;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:super_sliver_list/super_sliver_list.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../foundation/format/duration_clock.dart';
import '../../../playback/state/playback_position_provider.dart';
import '../../../plugins/domain/package/lyrics_spec.dart';
import '../../domain/lyric_stanzas.dart';
import '../../domain/lyrics.dart';
import '../../domain/lyrics_display_prefs.dart';
import '../../state/lyrics_scene_provider.dart';
import '../lyric_clock.dart';
import '../lyric_sweep.dart' show lyricSweepRange;
import '../lyrics_text_styles.dart' show LyricsDimFloor;
import 'chat_row.dart' show ChatGapContent;
import 'list_look.dart' show lyricsLineInset;
import 'lyric_rows.dart';
import 'lyrics_skin_paint.dart';
import 'lyrics_row_geometry.dart';
import 'lyrics_style_look.dart';
import 'route_train.dart' show routeShare;
import 'scene_layer.dart';

/// Opacity of the unsung part of the sung line, and of the other lines at each
/// dim level: what still reads with a tenth of any picture behind it.
const double sceneUnsung = 0.8;
double sceneDimAlpha(LyricsDim dim) => switch (dim) {
  LyricsDim.light => 0.7,
  LyricsDim.strong => 0.68,
  LyricsDim.off => 1,
};

/// The most a picture under the words can change the ground.
const List<Color> sceneVeils = [
  Color.fromRGBO(255, 255, 255, lyricsSceneUnder),
  Color.fromRGBO(0, 0, 0, lyricsSceneUnder),
];

/// The least the edge of the light moves before the pictures are drawn again:
/// every frame costs the whole screen.
const double _lightStep = 2;

/// How long after the clock's last move the light is drawn where it ends.
const Duration _lightSettle = Duration(milliseconds: 100);

/// How long the last line is sung when nothing says when it ends.
const Duration _lastLine = Duration(seconds: 5);

/// Where each line stops being sung. The last one stops with its last word,
/// else with the song, [length] long, else a while after it starts.
List<Duration> sceneLineEnds(List<LyricLine> lines, Duration? length) {
  if (lines.isEmpty) return const [];
  final last = lines.last;
  final end =
      lyricSweepRange(last.words)?.to ??
      (length != null && length > last.time ? length : last.time + _lastLine);
  return [for (final at in lyricLineEnds(lines)) at ?? end];
}

/// A scrolling scene: the list without fills, with two tiled pictures behind it
/// that move with the lines and are lit as far as the song is sung.
class SceneLyricsLook extends LyricsStyleLook {
  SceneLyricsLook(this.lines, this.skin);

  final List<LyricLine> lines;
  final LyricsSpec skin;
  late final List<Duration> _ends = sceneLineEnds(lines, null);
  late final List<LyricRow> _rows = lyricRows(lines);
  SceneDrift? _drift;

  /// Space left of the words, as the area last asked for it.
  double _left = 0;
  double _width = double.infinity;

  @override
  LyricsAlign aligned(LyricsAlign set) => lyricsSkinAlign(skin.align, set);

  @override
  double listPadding(double side, {required bool centered}) {
    _left = side;
    return super.listPadding(side, centered: centered);
  }

  @override
  double? listEnd(TextScaler scaler) => lyricsSceneFull(_width, _left, scaler)
      ? null
      : lyricsSceneRoom - lyricsLineInset;

  @override
  Widget frame(LyricsStage stage, Widget Function(double height) list) =>
      KAreaBuilder(
        builder: (context, area) {
          _width = area.width;
          // Above the rows: what a line reads for the rows added under the
          // sung one is the theme over it.
          final theme = Theme.of(context);
          final alpha = sceneDimAlpha(stage.dim);
          return Theme(
            data: theme.copyWith(
              extensions: [
                ...theme.extensions.values,
                LyricsDimFloor(alpha, added: alpha),
              ],
            ),
            child: list(stage.height),
          );
        },
      );

  @override
  void songLasts(Duration? length) {
    _ends.setAll(0, sceneLineEnds(lines, length));
    _drift?.moved();
  }

  @override
  List<Color> get veils => sceneVeils;

  @override
  double unsung(double place, ColorScheme scheme) => sceneUnsung;

  // The sung line is recoloured; the rows added under it are not.
  @override
  bool get tintsSungName => true;

  // The light runs by the lines' own times, word times or not.
  @override
  bool get clocksEveryLine => true;

  @override
  LyricRange? clockRange(int index, LyricRange? words) {
    final end = _ends[index];
    final time = lines[index].time;
    return (
      from: words == null || time < words.from ? time : words.from,
      to: words == null || end > words.to ? end : words.to,
    );
  }

  @override
  LyricRange? get introRange =>
      lines.isEmpty || lines.first.time == Duration.zero
      ? null
      : (from: Duration.zero, to: lines.first.time);

  @override
  Widget row(BuildContext context, LyricsRowParts parts) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final current = parts.phase == LyricPhase.current;
    final alpha = sceneDimAlpha(parts.dim);
    // A stretch too short to count takes no room low on the deck.
    if (parts.deck != null && _rows[parts.index].hidden) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: KSpace.x1),
      child: RepaintBoundary(
        child: Semantics(
          button: true,
          selected: current,
          onTapHint: l10n.lyricsSeekHint(formatClock(parts.line.time)),
          child: InkWell(
            onTap: parts.onTap,
            borderRadius: KRadius.md,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: lyricsLineInset,
                vertical: KSpace.x2,
              ),
              child: Theme(
                data: theme.copyWith(
                  extensions: [
                    ...theme.extensions.values,
                    LyricsDimFloor(alpha, added: current ? null : alpha),
                  ],
                ),
                child: KGroundAccent(
                  // It colours the words of the sung line.
                  seed: lyricsSkinPrimary(skin, theme.colorScheme),
                  least: 4.5,
                  veils: sceneVeils,
                  builder: (context, accent) {
                    final inner = Theme.of(context);
                    return Theme(
                      data: inner.copyWith(
                        colorScheme: inner.colorScheme.copyWith(
                          onSurface: current
                              ? accent
                              : inner.colorScheme.onSurface,
                        ),
                      ),
                      child: Builder(
                        builder: parts.line.isGap
                            ? (context) => _stretch(context, parts)
                            : parts.words,
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// A wordless stretch counts down; one too short for that stays empty.
  Widget _stretch(BuildContext context, LyricsRowParts parts) {
    final end = _rows[parts.index].gapEnd;
    return Semantics(
      label: AppLocalizations.of(context).lyricsGapLabel,
      child: Align(
        alignment: parts.align == LyricsAlign.center
            ? Alignment.center
            : Alignment.centerLeft,
        child: end == null
            ? const SizedBox(height: KSpace.x6)
            : ChatGapContent(end: end, line: parts.line, phase: parts.phase),
      ),
    );
  }

  // Without times the pictures stand still and are lit as far as the song is.
  @override
  Widget plainFrame(double side, Widget Function(double? end) list) =>
      KAreaBuilder(
        builder: (context, area) {
          final scaler = MediaQuery.textScalerOf(context);
          final full = lyricsSceneFull(area.width, side, scaler);
          return Stack(
            children: [
              Positioned.fill(
                child: _PlainScene(skin: skin, under: _under(full)),
              ),
              Positioned.fill(child: list(full ? null : lyricsSceneRoom)),
            ],
          );
        },
      );

  @override
  bool get scrollsOnDeck => true;

  // The padding of a row, over and under its words.
  @override
  double wordsRoom(bool low) => KSpace.x2;

  @override
  double deckTail(bool low) => KSpace.x3;

  // Without times the pictures stand beside the words of the deck too.
  @override
  Widget deckPlain({
    required double width,
    required double side,
    required TextScaler scaler,
    required Widget Function(double end) page,
  }) {
    final full = lyricsSceneFull(width, side, scaler);
    return Stack(
      children: [
        Positioned.fill(
          child: _PlainScene(skin: skin, under: _under(full)),
        ),
        page(full ? side : lyricsSceneRoom),
      ],
    );
  }

  double _under(bool full) => full ? lyricsSceneWidth : lyricsSceneBeside;

  @override
  void attach({
    required ValueListenable<int> active,
    required Listenable scroll,
    required ValueListenable<Duration>? clock,
    required ValueListenable<KLocateSide> browsing,
    required VoidCallback follow,
  }) => _drift = SceneDrift(
    lines: lines,
    ends: _ends,
    active: active,
    scroll: scroll,
    clock: clock,
  );

  @override
  Widget? under(LyricsOverParts parts) {
    final drift = _drift!..still = parts.still;
    return LyricsSceneLayer(
      skin: skin,
      under: (width) => _under(lyricsSceneFull(width, _left, parts.scaler)),
      place: (box) => drift.place(box, parts.built, parts.list),
      repaint: drift,
    );
  }

  // A row can grow without a scroll: a translation arriving while paused.
  @override
  Widget wrap(Widget view) => NotificationListener<ScrollMetricsNotification>(
    onNotification: (_) {
      _drift?.moved();
      return false;
    },
    child: view,
  );

  @override
  void dispose() => _drift?.dispose();
}

class _PlainScene extends ConsumerWidget {
  const _PlainScene({required this.skin, required this.under});

  final LyricsSpec skin;
  final double under;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final share = ref.watch(
      playbackPositionProvider.select((report) {
        final at = report.value;
        final length = at?.duration?.inMicroseconds ?? 0;
        return length <= 0
            ? 0.0
            : clampDouble(at!.position.inMicroseconds / length, 0, 1);
      }),
    );
    return IgnorePointer(
      child: LyricsSceneLayer(
        skin: skin,
        under: (_) => under,
        place: (box) => (shift: 0, edge: share * box.size.height),
      ),
    );
  }
}

/// Keeps the pictures with the rows. It follows one row on the screen rather
/// than the scroll offset, which the list corrects as it measures rows while
/// nothing on the screen moves.
class SceneDrift extends ChangeNotifier {
  SceneDrift({
    required this.lines,
    required this.ends,
    required this.active,
    required this.scroll,
    required this.clock,
  }) {
    active.addListener(moved);
    scroll.addListener(moved);
    clock?.addListener(_tick);
  }

  final List<LyricLine> lines;
  final List<Duration?> ends;
  final ValueListenable<int> active;
  final Listenable scroll;
  final ValueListenable<Duration>? clock;

  /// Reduced motion: the light stands at the end of the sung line.
  bool still = false;

  /// Runs while the light is drawn short of where the clock has it.
  Timer? _settle;

  /// The row followed and where its top was.
  int? _row;
  double _rowTop = 0;
  double _shift = 0;

  /// Height the light crosses over the current line, as last drawn.
  double _span = 0;
  double _travel = 0;

  double get _share {
    if (still || clock == null) return 1;
    final i = active.value;
    if (lines.isEmpty) return 0;
    if (i >= 0) return routeShare(lines[i], ends[i], clock!.value);
    final first = lines.first.time.inMicroseconds;
    return first == 0
        ? 1
        : clampDouble(clock!.value.inMicroseconds / first, 0, 1);
  }

  LyricsScenePlace place(
    RenderBox frame,
    Map<int, BuildContext> built,
    ListController list,
  ) {
    LyricsRowPlace at(int i) =>
        lyricsRowPlace(i, built: built, list: list, frame: frame);
    if (_row case final row?) {
      if (at(row).rect case final rect?) _shift += rect.top - _rowTop;
    }
    // The row nearest the middle is the one that stays on the screen longest.
    _row = null;
    final middle = frame.size.height / 2;
    var nearest = double.infinity;
    for (final i in built.keys) {
      final rect = at(i).rect;
      if (rect == null) continue;
      final away = (rect.center.dy - middle).abs();
      if (away >= nearest) continue;
      nearest = away;
      _row = i;
      _rowTop = rect.top;
    }
    return (shift: _shift, edge: _edge(at));
  }

  double _edge(LyricsRowPlace Function(int) at) {
    final i = active.value;
    if (lines.isEmpty) return double.negativeInfinity;
    final row = at(math.max(0, i));
    final rect = row.rect;
    if (rect == null) {
      // Out of sight nothing moves: the clock has nothing to draw.
      _span = _travel = 0;
      return row.side == KLocateSide.below
          ? double.infinity
          : double.negativeInfinity;
    }
    // Before the first line the light comes down from the top to it.
    _span = i < 0 ? rect.top : rect.height;
    _travel = _share * _span;
    return (i < 0 ? 0 : rect.top) + _travel;
  }

  /// The rows may stand elsewhere.
  void moved() {
    _settle?.cancel();
    notifyListeners();
  }

  void _tick() {
    final behind = (_share * _span - _travel).abs();
    if (behind >= _lightStep) {
      moved();
    } else if (behind > 0) {
      // A pause, a seek or the end of a line leaves no further tick.
      _settle?.cancel();
      _settle = Timer(_lightSettle, moved);
    }
  }

  @override
  void dispose() {
    active.removeListener(moved);
    scroll.removeListener(moved);
    clock?.removeListener(_tick);
    _settle?.cancel();
    super.dispose();
  }
}
