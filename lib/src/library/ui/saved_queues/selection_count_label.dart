import '../../../../l10n/gen/app_localizations.dart';

/// A digit group separator inside a number.
final _grouping = RegExp(r'(?<=\d)[.,](?=\d{3})');

/// Whether [label] is the song count a real selection used to store as its
/// source name (`24 bài`, `24 songs`, `1 song`), written in any language the
/// app supports. Anything else on a `selection` row is the name of an online
/// source or of the AI assistant.
///
/// The label must equal the count text of some supported language for the
/// number in it, as it is now (`2.400 bài`) or without digit groups, as older
/// rows hold it (`2400 bài`). So `Top 40` or `24 song` is not a count. A name
/// that is exactly a count text (`1001 songs`) cannot be told apart.
bool isSelectionCountLabel(String label) {
  final text = label.trim();
  final digits = text.replaceAll(RegExp(r'[^0-9]'), '');
  // Ten or more digits are no song count (and would not fit an int parse).
  if (digits.isEmpty || digits.length > 9) return false;
  final count = int.parse(digits);
  for (final locale in AppLocalizations.supportedLocales) {
    final shown = lookupAppLocalizations(locale).librarySongCount(count);
    if (shown == text || shown.replaceAll(_grouping, '') == text) return true;
  }
  return false;
}
