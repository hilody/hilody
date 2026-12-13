import 'dart:async';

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

/// The lyrics of the playing song as one centred block under the cover: the
/// line being sung with its translation, or one row that says why there is
/// none and what can be done. The whole block is one button; a tap does what
/// the row offers, else it opens the lyrics screen ([onOpenLyrics]; null
/// leaves the block inert).
///
/// Its height depends only on the text scale and on the translation size, so
/// a new line, a late translation or a change of state moves nothing.
class NowPlayingLyricLine extends ConsumerStatefulWidget {
  const NowPlayingLyricLine({super.key, required this.onOpenLyrics});

  final VoidCallback? onOpenLyrics;

  /// Height of the block: two rows of the line and two of its translation, 88
  /// at 100 % text and 176 at 200 %.
  static double heightFor(BuildContext context, TranslationSize size) =>
      SungLineRow.maxRows *
      (SungLineRow.line.heightIn(context) +
          SungLineRow.translation(size).heightIn(context));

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
    final open = widget.onOpenLyrics;
    final lyrics = playing.lyrics;
    return KPressDim(
      onPressed: open == null
          ? null
          : () => unawaited(
              _tap.run(context, ref, shown: playing, openLyrics: open),
            ),
      radius: KRadius.xs,
      // The sung line is left out: it would be read again at every change.
      // (synced lyrics have no state words: the label is the title alone).
      semanticLabel: lyricStateLabel(l10n, state),
      // The action is already in the name.
      semanticHint: state.action == null ? l10n.lyricsCardOpenHint : null,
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
                  maxLines: 1,
                ),
                LyricStateRow(state, centered: true, underFirstLine: true),
              ],
            ),
            _ when state.text.isEmpty => null,
            _ => LyricStateRow(state, centered: true),
          },
        ),
      ),
    );
  }
}
