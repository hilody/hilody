import '../../../../l10n/gen/app_localizations.dart';

/// Whether [label] is the song count a real selection used to store as its
/// source name (`24 bài`, `24 songs`, `1 song`), written in any language the
/// app supports, with or without the digit grouping (`2.400 bài` now, `2400
/// bài` in rows saved before the count was grouped). Anything else on a `selection` row is the name of an online
/// source or of the AI assistant.
///
/// The label must equal the count text of some supported language for the
/// number in it (or that text with its digit grouping removed), so a name such as `Top 40` or `24 song` is not a count. A
/// name that is exactly a count text (`1001 songs`) cannot be told apart.
final _grouping = RegExp(r'(?<=\d)[.,](?=\d{3})');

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
