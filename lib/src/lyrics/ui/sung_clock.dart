import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/lyrics.dart';
import '../state/playing_lyrics_providers.dart';
import 'lyric_clock.dart';
import 'lyric_sweep.dart';

/// The clock of a place that shows only the sung [line] of [lyrics].
///
/// [builder] gets the position to sweep it with; null without word times in
/// [lyrics] and with animations off. The clock runs only while [visible] and
/// tickers are on.
class SungClock extends ConsumerWidget {
  const SungClock({
    super.key,
    required this.lyrics,
    required this.line,
    this.visible = true,
    this.span,
    this.runsStill = false,
    required this.builder,
  });

  /// Runs with animations off too.
  final bool runsStill;

  /// Also runs the clock over this stretch, words or not.
  final LyricRange? span;

  final Lyrics lyrics;
  final LyricLine? line;
  final bool visible;
  final Widget Function(BuildContext, ValueListenable<Duration>?) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (span == null && lyrics.lines.every((line) => line.words.isEmpty)) {
      return builder(context, null);
    }
    final entryId = ref.watch(playingLyricsProvider.select((p) => p.entryId));
    return _Clock(
      // Another song or text starts a clock of its own.
      key: ValueKey((entryId, lyrics)),
      entryId: entryId,
      words: line?.words ?? const [],
      visible: visible,
      span: span,
      runsStill: runsStill,
      builder: builder,
    );
  }
}

class _Clock extends ConsumerStatefulWidget {
  const _Clock({
    super.key,
    required this.entryId,
    required this.words,
    required this.visible,
    required this.span,
    required this.runsStill,
    required this.builder,
  });

  final LyricRange? span;
  final bool runsStill;
  final int? entryId;
  final List<LyricWord> words;
  final bool visible;
  final Widget Function(BuildContext, ValueListenable<Duration>?) builder;

  @override
  ConsumerState<_Clock> createState() => _ClockState();
}

class _ClockState extends ConsumerState<_Clock> {
  late final LyricClock _clock;

  @override
  void initState() {
    super.initState();
    _clock = LyricClock(ref, entryId: widget.entryId);
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  LyricRange? _range() {
    final words = lyricSweepRange(widget.words);
    final span = widget.span;
    if (words == null) return span;
    if (span == null) return words;
    return (
      from: span.from < words.from ? span.from : words.from,
      to: span.to > words.to ? span.to : words.to,
    );
  }

  @override
  Widget build(BuildContext context) {
    final still =
        !widget.runsStill && MediaQuery.disableAnimationsOf(context);
    final runs = widget.visible && TickerMode.valuesOf(context).enabled;
    _clock.watch(still || !runs ? null : _range());
    return widget.builder(context, still ? null : _clock);
  }
}
