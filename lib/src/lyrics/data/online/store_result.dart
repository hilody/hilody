import '../../domain/online/online_text.dart';

export '../../domain/online/plugin_output.dart'
    show lyricsTextTooLarge, romanizedTextTooLarge, rubyPayloadTooLarge;

/// What a write to the online lyrics tables did.
enum StoreResult {
  /// The row is written.
  stored,

  /// Nothing was written: the track no longer exists, or the data is not
  /// storable (no text and not instrumental, a text over 1 MiB). Never an
  /// exception: the track may be collected while a lookup is running.
  notStored,
}

/// [text] as it is stored: null when blank.
String? storableText(String? text) =>
    text == null || text.trim().isEmpty ? null : text;

/// [text] as it is stored: null when blank or when the LRC parser reads no
/// line in it (header tags only), which could never be shown.
String? storableLyrics(String? text) {
  final t = storableText(text);
  return t == null || parseOnlineText(synced: t) == null ? null : t;
}
