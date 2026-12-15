import 'package:flutter/widgets.dart' show IconData;

/// Stable name of a row of the song info page, so tests and the view never
/// match on text.
enum InfoRowId {
  title,
  artists,
  album,
  albumArtist,
  genre,
  composer,
  released,
  trackNo,
  disc,
  language,
  comment,
  description,
  duration,
  format,
  codec,
  bitrate,
  sampleRate,
  bitDepth,
  channels,
  replayGain,
  path,
  musicFolder,
  size,
  modified,
  added,
  plugin,
  webLink,
  locator,
  favorite,
  rating,
  plays,
  skips,
  firstPlayed,
  lastPlayed,
}

/// What a row's value is: plain text, links to library pages, the file path
/// with its buttons, the favorite button, text with some linked stretches
/// (an online song's artists), the plugin of an online song, or its web link
/// with its buttons.
enum InfoRowKind { text, links, path, favorite, pieces, source, webLink }

/// One underlined link of a row: [text], the page it opens and the spoken
/// name.
class InfoLink {
  const InfoLink(this.text, this.location, this.semanticLabel, {this.extra});

  final String text;

  /// A router path: a `LibraryLocations` path or a page of a plugin.
  final String location;
  final String semanticLabel;

  /// The name an online page is opened with; null for a library page.
  final String? extra;

  @override
  bool operator ==(Object other) =>
      other is InfoLink &&
      other.text == text &&
      other.location == location &&
      other.semanticLabel == semanticLabel &&
      other.extra == extra;

  @override
  int get hashCode => Object.hash(text, location, semanticLabel, extra);
}

/// A stretch of a text row: plain, or a [link] when it has a page.
class InfoPiece {
  const InfoPiece(this.text, {this.link});

  final String text;
  final InfoLink? link;

  @override
  bool operator ==(Object other) =>
      other is InfoPiece && other.text == text && other.link == link;

  @override
  int get hashCode => Object.hash(text, link);
}

/// One label + value line, described without widgets.
class InfoRowSpec {
  const InfoRowSpec(
    this.id,
    this.label, {
    this.kind = InfoRowKind.text,
    this.value,
    this.copyText,
    this.links = const [],
    this.pieces = const [],
    this.installId,
    this.openLabel,
    this.badge,
    this.soon = false,
    this.empty = false,
    this.missing = false,
    this.canGoFolder = false,
    this.canReveal = false,
    this.muted = false,
    this.gone = false,
  });

  final InfoRowId id;
  final String label;
  final InfoRowKind kind;

  /// Shown text; null for an empty field and for a row of links.
  final String? value;

  /// What copying takes when it differs from [value] ("2018-03", not
  /// "2018-03 · 8 years ago").
  final String? copyText;
  final List<InfoLink> links;

  /// The text of a [InfoRowKind.pieces] row in order; the plain stretches
  /// between the links stay in the line.
  final List<InfoPiece> pieces;

  /// The plugin install of a [InfoRowKind.source] row (its icon).
  final String? installId;

  /// Name of the open button of a [InfoRowKind.webLink] row.
  final String? openLabel;

  /// Small label after the links ("tự nhận").
  final String? badge;

  /// Not available yet: dimmed, "Sắp có", never copied.
  final bool soon;

  /// No value: hidden unless the eye shows empty fields ("Không rõ").
  final bool empty;

  /// The file is gone: the path is struck through in `error`.
  final bool missing;

  /// Path row: offer folder navigation only for local files.
  final bool canGoFolder;

  /// Path row: show "open in the file manager".
  final bool canReveal;

  /// A value that is a note, not data ("Chưa nghe lần nào"): quiet text.
  final bool muted;

  /// A [InfoRowKind.source] row whose plugin was removed: no link, a warning.
  final bool gone;
}

/// A titled card of rows.
class InfoGroupSpec {
  const InfoGroupSpec(this.id, this.title, this.icon, this.rows);

  final String id;
  final String title;
  final IconData icon;
  final List<InfoRowSpec> rows;
}
