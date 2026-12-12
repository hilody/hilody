import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../domain/lyrics_status.dart';
import '../domain/translation/translation_size.dart';
import '../state/playing_lyrics_providers.dart';
import '../state/translation/translation_settings.dart';
import 'now_playing_lyric_state.dart';
import 'now_playing_lyric_tap.dart';
import 'now_playing_sung_line.dart';

/// Smallest height of the row that says a state (a [KStatusLine] at 100 %).
const double _stateRow = 32;

/// The lyrics of the playing song as one centred block under the cover: the
/// line being sung with its translation, or one row that says why there is
/// none and what can be done. The whole block is one button; a tap does what
/// the row offers, else it opens the lyrics screen ([onOpenLyrics]).
///
/// Its height depends only on the text scale and on the translation size, so
/// a new line, a late translation or a change of state moves nothing.
class NowPlayingLyricLine extends ConsumerStatefulWidget {
  const NowPlayingLyricLine({super.key, required this.onOpenLyrics});

  final VoidCallback onOpenLyrics;

  /// Height of the block: a line, a romanised row and a translation, 60 at
  /// 100 % text and 120 at 200 %.
  static double heightFor(BuildContext context, TranslationSize size) {
    final line = SungLineRow.line.heightIn(context);
    return max(
      line +
          SungLineRow.small.heightIn(context) +
          SungLineRow.translation(size).heightIn(context),
      // Below 100 % text the state row under a first line stops shrinking.
      line + _stateRow,
    );
  }

  @override
  ConsumerState<NowPlayingLyricLine> createState() =>
      _NowPlayingLyricLineState();
}

class _NowPlayingLyricLineState extends ConsumerState<NowPlayingLyricLine> {
  final _tap = LyricTap();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final playing = ref.watch(playingLyricsProvider);
    final size = ref.watch(translationSizeProvider);
    final state = NowPlayingLyricState.of(l10n, playing);
    final height = NowPlayingLyricLine.heightFor(context, size);
    if (state.target == LyricTapTarget.none) return SizedBox(height: height);
    void tap() => unawaited(
      _tap.run(context, ref, shown: playing, openLyrics: widget.onOpenLyrics),
    );
    final lyrics = playing.lyrics;
    return Semantics(
      container: true,
      button: true,
      enabled: true,
      // The sung line is left out: it would be read again at every change.
      label: lyrics is LyricsShown
          ? l10n.playbackLyricsCard
          : lyricStateLabel(l10n, state),
      onTapHint: state.action ?? l10n.lyricsCardOpenHint,
      excludeSemantics: true,
      onTap: tap,
      child: KPressable(
        onTap: tap,
        radius: KRadius.sm,
        focusRing: true,
        child: SizedBox(
          height: height,
          width: double.infinity,
          child: ClipRect(
            child: switch (lyrics) {
              LyricsShown(:final lyrics) when lyrics.synced => SungLine(
                trackId: playing.trackId!,
                lyrics: lyrics,
                translationSize: size,
              ),
              LyricsShown(:final lyrics) => Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SungLineRow.line.text(
                    context,
                    lyrics.lines
                            .where((line) => line.text.isNotEmpty)
                            .firstOrNull
                            ?.text ??
                        '',
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                  LyricStateRow(state, centered: true, underFirstLine: true),
                ],
              ),
              _ when state.text.isEmpty => null,
              _ => LyricStateRow(state, centered: true),
            },
          ),
        ),
      ),
    );
  }
}
