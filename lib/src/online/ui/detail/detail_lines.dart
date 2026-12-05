import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/browse/library_labels.dart';
import '../../domain/contract/online_card.dart';
import '../../domain/contract/online_detail.dart';
import '../rows/online_card_kind_label.dart';

/// Third line of an album hero: "Album · Audius · 2026 · 8 bài · 27 phút".
///
/// The year shows when the plugin gave one. The count is the plugin's own
/// `trackCount` when given, else the loaded rows ("N+ bài" while more pages
/// can come). The length shows only when every row is loaded and has one:
/// a partial sum would be a wrong total.
String albumLine3(
  AppLocalizations l10n, {
  required String sourceName,
  required DetailHeader header,
  required List<OnlineCard> rows,
  required bool hasNext,
}) {
  final total = header.trackCount;
  final loaded = rows.length;
  final durations = [for (final r in rows) r.duration];
  final complete = !hasNext && loaded > 0 && durations.every((d) => d != null);
  return [
    '${l10n.onlineKindAlbum} · $sourceName',
    if (header.year != null) '${header.year}',
    if (total != null)
      l10n.onlineDetailSongCount(total)
    else if (loaded > 0)
      hasNext
          ? l10n.onlineManySongs(loaded)
          : l10n.onlineDetailSongCount(loaded),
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

/// Name for a playlist saved from a page whose own title cleans to nothing:
/// "Album · Audius".
String detailFallbackName(
  AppLocalizations l10n,
  OnlineCardKind kind,
  String sourceName,
) => l10n.onlineSaveFallbackName(onlineCardKindLabel(l10n, kind), sourceName);
