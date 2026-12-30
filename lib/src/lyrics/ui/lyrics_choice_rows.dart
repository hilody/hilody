import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../../library/ui/covers/source_mark.dart';
import '../../media/domain/track_id.dart';
import '../domain/lyrics_status.dart';
import '../domain/lyrics_summary.dart';
import '../domain/online/online_lyrics_ref.dart';
import '../state/lyrics_choice_commands.dart';
import '../state/online/playing_source_info_provider.dart';
import '../state/track_lyrics_providers.dart';
import 'lyrics_copy_buttons.dart';
import 'online/online_labels.dart';
import 'online/online_row_info.dart';
import 'online/online_source_providers.dart';
import 'playing_source_row.dart';

final _log = Logger('lyrics_choice_rows');

/// The lyrics a track's file holds, whatever the user chose: what the
/// "Lời trong file" row describes. Null when the file has none or the read
/// has not finished.
LyricsSummary? fileLyricsSummary(TrackLyrics lyrics) => switch (lyrics) {
  LyricsShown(:final lyrics) when lyrics.online == null => summaryOfLyrics(
    lyrics,
  ),
  LyricsOff(:final available?) when available.online == null => summaryOfLyrics(
    available,
  ),
  _ => null,
};

/// The single-choice rows of "Lời cho bài này": the track's own source (only
/// for a track of an online source with lyrics), lyrics from the file, the
/// online copy (only when the track has one: shown, kept, or what automatic
/// selection would show, and it is not the own source's: that row shows it)
/// and no lyrics. The chosen row is shown by its tint
/// and bold title only; while an online copy shows, the row that stands for it
/// also holds [LyricsCopyButtons].
///
/// Choosing reads the commands, closes the modal through [close], then writes
/// one choice. The row that is already chosen only closes. [close] returns
/// false when the modal is already closing: nothing is written then, so a
/// double tap writes once. "Lời trong file" while a kept copy exists is a
/// choice of its own (the file wins, the kept copy stays and its row stays);
/// without one it is plain automatic selection.
class LyricsChoiceRows extends ConsumerWidget {
  const LyricsChoiceRows({
    super.key,
    required this.trackId,
    required this.close,
    this.pickerContext,
    this.online,
  });

  final TrackId trackId;
  final bool Function() close;
  final BuildContext? Function()? pickerContext;

  /// The online row's data, from [onlineRowInfoOf]; null hides the row.
  final OnlineRowInfo? online;

  void _choose(
    WidgetRef ref,
    Future<void> Function(LyricsChoiceCommands commands) write, {
    required bool chosen,
  }) {
    final commands = ref.read(lyricsChoiceCommandsProvider);
    if (!close() || chosen) return;
    unawaited(
      write(commands).catchError((Object error, StackTrace stack) {
        _log.warning('lyrics choice write failed', error, stack);
      }),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final lyrics = ref.watch(trackLyricsProvider(trackId));
    final fileSummary = fileLyricsSummary(lyrics);
    final isOff = lyrics is LyricsOff;
    final fileChosen = lyrics is LyricsShown && lyrics.lyrics.online == null;
    final online = this.online;
    final keptCopy = online != null && online.how == OnlineHow.kept;
    final playing = ref.watch(playingSourceInfoProvider(trackId));
    // The own source's row stands for its copy: a second row would be a
    // second chosen one.
    final shownOnline = online?.providerId == playing?.providerId
        ? null
        : online;
    final buttons = online != null && online.selected
        ? LyricsCopyButtons(trackId: trackId, info: online, close: close)
        : null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (playing != null)
          PlayingSourceRow(
            trackId: trackId,
            info: playing,
            pickerContext: pickerContext,
            close: close,
            below: shownOnline == null ? buttons : null,
          ),
        SelectionRow(
          leading: const Icon(KIcons.musicFile),
          title: Text(l10n.lyricsChoiceFile),
          subtitle: Text(
            fileSummary == null
                ? l10n.lyricsChoiceFileNone
                : _fileSubtitle(l10n, fileSummary),
          ),
          selected: fileChosen,
          enabled: fileSummary != null,
          onTap: () => _choose(
            ref,
            (c) => keptCopy ? c.setFile(trackId) : c.clear(trackId),
            chosen: fileChosen,
          ),
        ),
        if (shownOnline != null)
          SelectionRow(
            leading: SourceMark.plugin(
              shownOnline.providerId,
              shownOnline.providerName,
              size: KIconSize.md,
              removed: ref.watch(
                onlineSourceRemovedProvider(shownOnline.providerId),
              ),
            ),
            title: Text(l10n.lyricsChoiceOnline),
            subtitle: Text(
              onlineRowSubtitle(
                l10n,
                shownOnline,
                removed: ref.watch(
                  onlineSourceRemovedProvider(shownOnline.providerId),
                ),
              ),
            ),
            selected: shownOnline.selected,
            below: buttons,
            onTap: () => _choose(
              ref,
              (c) => c.clear(trackId),
              chosen: shownOnline.selected,
            ),
          ),
        SelectionRow(
          leading: const Icon(KIcons.lyricsOff),
          title: Text(l10n.lyricsChoiceOff),
          selected: isOff,
          onTap: () => _choose(ref, (c) => c.setOff(trackId), chosen: isOff),
        ),
      ],
    );
  }
}

String _fileSubtitle(AppLocalizations l10n, LyricsSummary summary) =>
    switch (summary) {
      LyricsSummary.tagKaraoke => l10n.lyricsChoiceSubTagKaraoke,
      LyricsSummary.tagSynced => l10n.lyricsChoiceSubTagSynced,
      LyricsSummary.tagPlain => l10n.lyricsChoiceSubTagPlain,
      LyricsSummary.lrcKaraoke => l10n.lyricsChoiceSubLrcKaraoke,
      LyricsSummary.lrcSynced => l10n.lyricsChoiceSubLrcSynced,
      LyricsSummary.lrcPlain => l10n.lyricsChoiceSubLrcPlain,
      _ => l10n.lyricsChoiceFileNone,
    };
