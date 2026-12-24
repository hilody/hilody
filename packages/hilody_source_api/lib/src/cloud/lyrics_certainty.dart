/// Optional: a provider whose empty lyrics answer can be wrong for a while.
abstract interface class LyricsCertainty {
  /// True while the provider does not know yet every way its server offers
  /// lyrics. An empty answer of a `fetchLyrics` that started then must not be
  /// remembered.
  bool get lyricsUncertain;
}
