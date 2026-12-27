import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../playback/state/playback_position_provider.dart';
import '../domain/lyrics.dart';
import 'lyric_clock.dart' show LyricRange;
import 'lyric_sweep.dart';
import 'sung_clock.dart';

/// The clock of a sung line that may roll. Word times run it by themselves; a
/// line without them runs it only once `onRolls` says rows are out of sight,
/// and then with animations off too: they have to be read.
class DeckRollClock extends ConsumerStatefulWidget {
  const DeckRollClock({
    super.key,
    required this.lyrics,
    required this.index,
    required this.words,
    required this.visible,
    this.span,
    this.runsStill = false,
    required this.builder,
  });

  /// Word times run the clock with animations off too.
  final bool runsStill;

  final Lyrics lyrics;

  /// The sung line; -1 without one.
  final int index;

  /// Its word times on the text shown.
  final List<LyricWord> words;
  final bool visible;

  /// See [SungClock.span]; only for a line with word times.
  final LyricRange? span;

  /// The range is that the line rolls over, null without a line.
  final Widget Function(
    BuildContext context,
    ValueListenable<Duration>? position,
    LyricRange? range,
    ValueChanged<bool> onRolls,
  )
  builder;

  @override
  ConsumerState<DeckRollClock> createState() => _DeckRollClockState();
}

class _DeckRollClockState extends ConsumerState<DeckRollClock> {
  /// The line with rows out of sight.
  LyricLine? _rolls;

  @override
  Widget build(BuildContext context) {
    final lines = widget.lyrics.lines;
    final line = widget.index < 0 || widget.index >= lines.length
        ? null
        : lines[widget.index];
    final length = ref.watch(
      playbackPositionProvider.select((report) => report.value?.duration),
    );
    final range = line == null
        ? null
        : lyricRollRange(lines, widget.index, widget.words, length);
    final rolls = line != null && identical(_rolls, line);
    return SungClock(
      lyrics: widget.lyrics,
      line: line,
      visible: widget.visible,
      // An empty stretch keeps the clock still, in the same tree.
      span: widget.words.isNotEmpty
          ? widget.span
          : rolls
          ? range
          : (from: Duration.zero, to: Duration.zero),
      runsStill: widget.runsStill || rolls,
      builder: (context, position) =>
          widget.builder(context, position, range, (rolls) {
            final now = rolls ? line : null;
            if (mounted && !identical(_rolls, now)) {
              setState(() => _rolls = now);
            }
          }),
    );
  }
}
