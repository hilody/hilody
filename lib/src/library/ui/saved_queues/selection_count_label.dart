import '../../../../l10n/gen/app_localizations.dart';

/// Whether [label] is the song count a real selection used to store as its
/// source name (`24 bài`, `24 songs`, `1 song`), written in any language the
/// app supports. Anything else on a `selection` row is the name of an online
/// source or of the AI assistant.
///
/// The label must equal the count text of some supported language for the
/// number in it, so a name such as `Top 40` or `24 song` is not a count. A
/// name that is exactly a count text (`1001 songs`) cannot be told apart.
bool isSelectionCountLabel(String label) {
  final text = label.trim();
  final digits = text.replaceAll(RegExp(r'[^0-9]'), '');
  // Ten or more digits are no song count (and would not fit an int parse).
  if (digits.isEmpty || digits.length > 9) return false;
  final count = int.parse(digits);
  for (final locale in AppLocalizations.supportedLocales) {
    if (lookupAppLocalizations(locale).librarySongCount(count) == text) {
      return true;
    }
  }
  return false;
}
