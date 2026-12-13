import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../domain/lyrics_status.dart';
import '../state/lyrics_settings.dart';
import '../state/playing_lyrics_providers.dart';
import 'lyrics_labels.dart';
import 'online/online_source_of.dart';
import 'online/plugin_avatar.dart';
import 'lyrics_card_lines.dart';
import 'lyrics_text_styles.dart';
import 'now_playing_lyric_state.dart';
import 'now_playing_lyric_tap.dart';

/// Widest the source (icon and name) may grow in the header; the title
/// keeps the rest, so the open icon always ends at the right edge.
const double _sourceMaxWidth = 160;

/// The lyrics card of the mobile Now Playing page: title, the source and an
/// open icon on top, then three lines that follow the song (the one before
/// and after dimmed, the current one strong), or a status with a separate
/// Hide button. Tapping elsewhere runs the action or opens the lyrics.
class LyricsCard extends ConsumerStatefulWidget {
  const LyricsCard({super.key, required this.onOpen});

  final VoidCallback? onOpen;

  @override
  ConsumerState<LyricsCard> createState() => _LyricsCardState();
}

class _LyricsCardState extends ConsumerState<LyricsCard> {
  final _tap = LyricTap();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final playing = ref.watch(playingLyricsProvider);
    final lyrics = playing.lyrics;
    final state = NowPlayingLyricState.of(l10n, playing);
    // The source is named only for lyrics that show: a state has none.
    final shown = lyrics is LyricsShown;
    final source = shown ? lyricsLabelOf(l10n, lyrics, short: true) : '';
    final online = shown ? onlineShownOf(lyrics) : null;
    // Lyrics without times show their source and still have an action.
    final named = source.isEmpty
        ? lyricStateLabel(l10n, state)
        : l10n.lyricsCardLabel(l10n.playbackLyricsCard, source);
    final action = state.action;
    final label = source.isEmpty || action == null ? named : '$named. $action';
    final button = state.target != LyricTapTarget.none;
    final open = widget.onOpen;
    final onTap = open == null || !button
        ? null
        : () => unawaited(
            _tap.run(context, ref, shown: playing, openLyrics: open),
          );
    Widget primary(Widget child) => Semantics(
      container: true,
      button: button,
      enabled: button ? onTap != null : null,
      label: label,
      // An action is already in the name.
      onTapHint: onTap == null || state.action != null
          ? null
          : l10n.lyricsCardOpenHint,
      excludeSemantics: true,
      onTap: onTap,
      child: child,
    );
    final content = Padding(
      padding: const EdgeInsets.all(KSpace.x4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ExcludeSemantics(
            child: IgnorePointer(
              child: Row(
                spacing: KSpace.x2,
                children: [
                  Expanded(
                    child: Text(
                      l10n.playbackLyricsCard,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.titleSmall,
                    ),
                  ),
                  // The source (plugin icon and name, or the short label)
                  // sits against the open icon; a long name ellipsizes.
                  if (online != null || source.isNotEmpty)
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: _sourceMaxWidth),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: KSpace.x2,
                        children: [
                          if (online != null)
                            PluginAvatar(
                              providerId: online.providerId,
                              name: online.providerName,
                              size: KIconSize.xs,
                            ),
                          if (source.isNotEmpty)
                            Flexible(
                              child: Text(
                                source,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: text.labelMedium?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  Icon(
                    KIcons.openFull,
                    size: KIconSize.sm,
                    color: scheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: KSpace.x2),
          if (lyrics is LyricsShown && lyrics.lyrics.synced)
            ExcludeSemantics(
              child: IgnorePointer(
                child: CardSyncedLines(
                  trackId: playing.trackId,
                  lyrics: lyrics.lyrics,
                  size:
                      KLyricsMetrics.cardLineSize *
                      ref.watch(lyricsFontScaleProvider).factor,
                  dim: ref.watch(lyricsDimProvider),
                  textAlign: lyricsTextAlign(ref.watch(lyricsAlignProvider)),
                ),
              ),
            )
          else
            LyricStateRow(state),
        ],
      ),
    );
    final card = Material(
      color: scheme.surfaceContainerHigh,
      borderRadius: KRadius.lg,
      clipBehavior: Clip.antiAlias,
      child: state.hideable
          ? Stack(
              children: [
                Positioned.fill(child: primary(InkWell(onTap: onTap))),
                content,
              ],
            )
          : InkWell(onTap: onTap, child: content),
    );
    return state.hideable ? card : primary(card);
  }
}
