import '../../../l10n/gen/app_localizations.dart';
import '../../foundation/format/date_text.dart';
import '../../foundation/format/time_of_day_text.dart';
import '../domain/browse/language_names.dart';
import '../domain/playlists/playlist_models.dart';

/// Name of a language for a list row or page: its own name, plus the name in
/// the app language when that differs (`日本語 · Tiếng Nhật`). A code the table
/// does not know shows as the code; null is the group without a language.
String languageDisplayName(AppLocalizations l10n, String? code) {
  if (code == null) return l10n.libraryLanguageUnknown;
  final names = languageNameOf(code);
  if (names == null) return code;
  final localized = l10n.localeName == 'vi' ? names.vi : names.en;
  return localized == names.native
      ? names.native
      : '${names.native} · $localized';
}

/// Name a playlist is shown under: Favorites has a localized name (its stored
/// name is not shown), a saved queue the date it was saved (never "Today": a
/// file or a picker outlives the day), every other playlist its own.
String playlistDisplayName(AppLocalizations l10n, PlaylistSummary summary) {
  final queue = summary.savedQueue;
  if (queue != null) return savedQueueExportName(l10n, queue.savedAt);
  return summary.isFavorites ? l10n.playlistFavoritesName : summary.name;
}

/// The name an exported file starts from: it never says "Today", the file
/// outlives the day (`Queue 21/11/2026 21:17`).
String savedQueueExportName(AppLocalizations l10n, int savedAt) {
  final at = DateTime.fromMillisecondsSinceEpoch(savedAt);
  return l10n.savedQueueExportName('${dayText(at)} ${timeOfDayText(at)}');
}
