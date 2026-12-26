import '../../../l10n/gen/app_localizations.dart';
import '../domain/lyrics_status.dart';
import '../domain/lyrics_summary.dart';
import 'online/online_labels.dart';
import 'online/online_source_of.dart';

/// The words for a [LyricsSummary]: "Lời trong tag · Đồng bộ", "Tệp .lrc ·
/// Thường", "Tắt lời", "Không có lời".
String lyricsSummaryLabel(AppLocalizations l10n, LyricsSummary summary) {
  return switch (summary) {
    LyricsSummary.tagKaraoke => l10n.lyricsLabelTagKaraoke,
    LyricsSummary.tagSynced => l10n.lyricsLabelTagSynced,
    LyricsSummary.tagPlain => l10n.lyricsLabelTagPlain,
    LyricsSummary.lrcKaraoke => l10n.lyricsLabelLrcKaraoke,
    LyricsSummary.lrcSynced => l10n.lyricsLabelLrcSynced,
    LyricsSummary.lrcPlain => l10n.lyricsLabelLrcPlain,
    LyricsSummary.off => l10n.lyricsLabelOff,
    LyricsSummary.none || LyricsSummary.unavailable => l10n.lyricsLabelNone,
    LyricsSummary.onlineKaraoke ||
    LyricsSummary.onlineSynced ||
    LyricsSummary.onlinePlain ||
    LyricsSummary.instrumental ||
    LyricsSummary.searching ||
    LyricsSummary.loading => '',
  };
}

/// The words for what a track shows now: [lyricsSummaryLabel] for local
/// lyrics, "NetEase · Đồng bộ" for online ones, and the state of a lookup
/// ("Đang tìm…", "Chưa tìm được lời", "Nguồn lời tạm dừng").
String lyricsLabelOf(AppLocalizations l10n, TrackLyrics lyrics) {
  final online = onlineShownOf(lyrics);
  if (online != null) {
    return onlineSourceLabel(
      l10n,
      plugin: online.providerName,
      kind: online.kind,
      instrumental: online.instrumental,
    );
  }
  return switch (lyrics) {
    LyricsSearching() => l10n.lyricsLabelSearching,
    LyricsLookupFailed() => l10n.lyricsLabelFailed,
    LyricsLookupPaused() => l10n.lyricsLabelPaused,
    _ => lyricsSummaryLabel(l10n, summaryOf(lyrics)),
  };
}
