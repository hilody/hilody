import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/browse/library_labels.dart';
import '../../domain/contract/online_card.dart';
import '../../domain/contract/online_detail.dart';
import '../rows/online_card_kind_label.dart';

/// The song count of a hero's third line: the plugin's own `trackCount` when
/// given, else the loaded rows ("N+ bài" while more pages can come); null
/// when nothing is known.
String? _countText(
  AppLocalizations l10n,
  DetailHeader header,
  int loaded,
  bool hasNext,
) {
  final total = header.trackCount;
  if (total != null) return l10n.onlineDetailSongCount(total);
  if (loaded == 0) return null;
  return hasNext
      ? l10n.onlineManySongs(loaded)
      : l10n.onlineDetailSongCount(loaded);
}

/// Third line of a playlist hero: "Playlist · Audius · 12 bài" ("20+ bài"
/// while more pages can come). No year and no length.
String playlistLine3(
  AppLocalizations l10n, {
  required String sourceName,
  required DetailHeader header,
  required List<OnlineCard> rows,
  required bool hasNext,
}) => [
  '${l10n.onlineKindPlaylist} · $sourceName',
  ?_countText(l10n, header, rows.length, hasNext),
].join(' · ');

/// Third line of an album hero: "Album · Audius · 2026 · 8 bài · 27 phút".
///
/// The year shows when the plugin gave one. The count follows the rule of
/// [playlistLine3]. The length shows only when every row is loaded and has
/// one: a partial sum would be a wrong total.
String albumLine3(
  AppLocalizations l10n, {
  required String sourceName,
  required DetailHeader header,
  required List<OnlineCard> rows,
  required bool hasNext,
}) {
  final loaded = rows.length;
  final durations = [for (final r in rows) r.duration];
  final complete = !hasNext && loaded > 0 && durations.every((d) => d != null);
  return [
    '${l10n.onlineKindAlbum} · $sourceName',
    if (header.year != null) '${header.year}',
    ?_countText(l10n, header, loaded, hasNext),
    if (complete)
      formatTotalDuration(
        l10n,
        durations.fold<int>(0, (sum, d) => sum + d!.inMilliseconds),
      ),
  ].join(' · ');
}

/// Third line of an artist hero: "Nghệ sĩ · Audius".
String artistLine3(AppLocalizations l10n, {required String sourceName}) =>
    '${l10n.onlineKindArtist} · $sourceName';

/// Name for a playlist saved from a page whose own title cleans to nothing,
/// and the second line of a card that has neither owner nor subtitle:
/// "Album · Audius". While the source name is unknown (blank) it is the kind
/// alone, never "Album · ".
String detailFallbackName(
  AppLocalizations l10n,
  OnlineCardKind kind,
  String sourceName,
) {
  final label = onlineCardKindLabel(l10n, kind);
  final source = sourceName.trim();
  return source.isEmpty ? label : l10n.onlineSaveFallbackName(label, source);
}
