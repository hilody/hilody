import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../domain/lyrics_status.dart';
import '../domain/translation/translation_size.dart';
import '../state/playing_lyrics_providers.dart';
import '../state/translation/translation_settings.dart';
import 'now_playing_lyric_state.dart';
import 'now_playing_lyric_tap.dart';
import 'now_playing_sung_line.dart';

/// The lyrics of the playing song as one block, centred under the cover or,
/// with [NowPlayingLyricLine.underTitle], start aligned beside a bar under the
/// title: the line being sung with its translation, or a status and its
/// actions.
/// Hide has its own target. A tap elsewhere runs the primary action or
/// opens the lyrics screen. Null [onOpenLyrics] disables the primary tap.
///
/// Its height depends only on the text scale and on the translation size, so
/// a new line, a late translation or a change of state moves nothing.
class NowPlayingLyricLine extends ConsumerStatefulWidget {
  const NowPlayingLyricLine({super.key, required this.onOpenLyrics})
    : underTitle = false;

  const NowPlayingLyricLine.underTitle({super.key, required this.onOpenLyrics})
    : underTitle = true;

  final VoidCallback? onOpenLyrics;

  /// One row per part, so the block is lower.
  final bool underTitle;

  static const double _barWidth = 3;

  /// Height of the block at 100 % text, doubled at 200 %. Under the cover two
  /// rows of the line and two of its translation, 88. Under the title one row
  /// each of the line, its reading and its translation, 56.
  static double heightFor(
    BuildContext context,
    TranslationSize size, {
    bool underTitle = false,
  }) {
    if (underTitle) {
      return SungLineRow.line.heightIn(context) +
          SungLineRow.small.heightIn(context) +
          SungLineRow.titleTranslation(size).heightIn(context);
    }
    return SungLineRow.maxRows *
        (SungLineRow.line.heightIn(context) +
            SungLineRow.translation(size).heightIn(context));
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
    final underTitle = widget.underTitle;
    final height = NowPlayingLyricLine.heightFor(
      context,
      size,
      underTitle: underTitle,
    );
    if (state.target == LyricTapTarget.none) return SizedBox(height: height);
    final open = widget.onOpenLyrics;
    final lyrics = playing.lyrics;
    final primary = KPressDim(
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
          // The rows fill the box, so a tall mark of the first one needs the
          // free gap above.
          clipper: underTitle ? const _ReachAbove(KSpace.x2) : null,
          child: switch (lyrics) {
            LyricsShown(:final lyrics) when lyrics.synced => SungLine(
              trackId: playing.trackId!,
              lyrics: lyrics,
              translationSize: size,
              underTitle: underTitle,
            ),
            _ => null,
          },
        ),
      ),
    );
    final block = !state.hideable
        ? primary
        : Stack(
            alignment: underTitle
                ? AlignmentDirectional.centerStart
                : Alignment.center,
            children: [
              primary,
              if (underTitle)
                SizedBox(
                  height: height,
                  child: LyricStateRow(state, compact: true),
                )
              else
                LyricStateRow(state, centered: true),
            ],
          );
    if (!underTitle) return block;
    // The bar stands beside words only: none while lyrics load or before the
    // first line.
    final words =
        state.hideable ||
        (lyrics is LyricsShown &&
            lyrics.lyrics.synced &&
            ref.watch(playingLyricsLineProvider.select((i) => i >= 0)));
    return DecoratedBox(
      decoration: BoxDecoration(
        border: BorderDirectional(
          start: BorderSide(
            color: words
                ? Theme.of(context).colorScheme.primary
                : Colors.transparent,
            width: NowPlayingLyricLine._barWidth,
          ),
        ),
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.only(
          start: NowPlayingLyricLine._barWidth + KSpace.x3,
        ),
        child: block,
      ),
    );
  }
}

class _ReachAbove extends CustomClipper<Rect> {
  const _ReachAbove(this.reach);

  final double reach;

  @override
  Rect getClip(Size size) => Rect.fromLTRB(0, -reach, size.width, size.height);

  @override
  bool shouldReclip(_ReachAbove old) => old.reach != reach;
}
