/// The chip [title] as it reads inside a sentence: every word whose only
/// capital is its first letter is lower-cased (`Bài hát` -> `bài hát`,
/// `Videos & Music` -> `videos & music`); a word with other capitals or none
/// to change (`MV`, `EP`, `YouTube`, `K-Pop`) stays as the plugin wrote it.
String chipTitleInSentence(String title) =>
    title.trim().split(RegExp(r'\s+')).map(_lowerPlainWord).join(' ');

String _lowerPlainWord(String word) {
  final runes = word.runes.map(String.fromCharCode).toList();
  bool upper(String c) => c != c.toLowerCase();
  if (runes.isEmpty || !upper(runes.first)) return word;
  if (runes.skip(1).any(upper)) return word;
  return word.toLowerCase();
}
