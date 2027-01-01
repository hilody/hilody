import '../../../foundation/text/unsafe_text.dart' show hasUnpairedSurrogate;
import '../../../plugins/domain/contract/shared_limits.dart';
import '../../../plugins/domain/package/text_clean.dart';

import '../../domain/contract/contract_limits.dart';
import '../../domain/contract/item_ref.dart';
import '../../domain/contract/online_card.dart';
import 'output_json.dart';

final _control = RegExp(r'\p{Cc}', unicode: true);

/// The reason [id] is not a usable plugin id, or null when it is. An id is
/// handed back to the plugin untouched, so it is checked, never trimmed.
String? idProblem(Object? id) {
  if (id is! String || id.isEmpty || id.runes.length > maxPluginIdRunes) {
    return 'id must be 1 to $maxPluginIdRunes characters';
  }
  if (_control.hasMatch(id)) return 'id has a control character';
  // A proxy URL cannot carry them: URI parsing removes dot segments.
  if (id == '.' || id == '..') return 'id must not be "." or ".."';
  if (isUrlShapedId(id)) return 'id looks like a URL';
  if (hasUnpairedSurrogate(id)) return 'id is not valid text';
  return null;
}

/// [value] cleaned when it is a string of 1 to [max] code points, else null.
String? cleanedText(Object? value, int max) {
  if (value is! String) return null;
  final text = cleanText(value);
  if (text.isEmpty || text.runes.length > max) return null;
  return text;
}

/// The kind a plugin names, or null when [raw] names none.
OnlineCardKind? namedKind(Object? raw) =>
    OnlineCardKind.values.asNameMap()[raw];

/// The card, or the fixed reason it is dropped. Optional fields that break a
/// rule read as absent; they never drop the card.
(OnlineCard?, String?) readCard(Object? raw, {CardRef? fallbackAlbum}) {
  if (raw is! Map) return (null, 'card must be an object');
  final rawKind = raw['kind'];
  final kind = rawKind == null ? OnlineCardKind.track : namedKind(rawKind);
  if (kind == null) return (null, 'unknown kind');
  final id = raw['id'];
  final problem = idProblem(id);
  if (problem != null) return (null, problem);
  final title = cleanedText(raw['title'], maxTitleRunes);
  if (title == null) {
    return (null, 'title must be 1 to $maxTitleRunes characters');
  }
  final album = _readAlbum(raw);
  final ms = positiveInt(raw['durationMs']);
  return (
    OnlineCard(
      kind: kind,
      id: id as String,
      title: title,
      subtitle: cleanedText(raw['subtitle'], maxSubtitleRunes),
      artist: cleanedText(raw['artist'], maxArtistRunes),
      artists: readCardArtists(raw['artists']),
      album: album ?? fallbackAlbum,
      albumInferred: album == null && fallbackAlbum != null,
      duration: ms == null || ms > maxPluginDurationMs
          ? null
          : Duration(milliseconds: ms),
      artworkUrl: artworkLink(raw['artworkUrl']),
      webUrl: httpsLink(raw['webUrl']),
      plays: _plays(raw['plays']),
      hasLyrics: raw['hasLyrics'] == true,
    ),
    null,
  );
}

/// The `artists` array of a card or detail header (at most [maxCardArtists]).
List<CardRef> readCardArtists(Object? raw) {
  if (raw is! List) return const [];
  final out = <CardRef>[];
  for (final entry in raw) {
    if (out.length >= maxCardArtists) break;
    if (entry is! Map) continue;
    final name = cleanedText(entry['title'], maxArtistRunes);
    if (name == null) continue;
    final id = entry['id'];
    out.add(
      CardRef(id: idProblem(id) == null ? id as String : null, name: name),
    );
  }
  return List.unmodifiable(out);
}

/// `album: {id?, title}`, or the older `album` text with `albums[0]`.
CardRef? _readAlbum(Map<Object?, Object?> raw) {
  final album = raw['album'];
  final albums = raw['albums'];
  final first = album is Map
      ? album
      : albums is List && albums.isNotEmpty && albums.first is Map
      ? albums.first as Map
      : null;
  final name =
      cleanedText(album, maxTitleRunes) ??
      (first == null ? null : cleanedText(first['title'], maxTitleRunes));
  if (name == null) return null;
  final id = first?['id'];
  return CardRef(id: idProblem(id) == null ? id as String : null, name: name);
}

/// A play count: a whole number from 0 to [maxPlays] (a whole double counts).
int? _plays(Object? value) {
  final int number;
  if (value is int) {
    number = value;
  } else if (value is double && value.isFinite && value == value.truncate()) {
    if (value.abs() > maxPlays) return null;
    number = value.toInt();
  } else {
    return null;
  }
  return number >= 0 && number <= maxPlays ? number : null;
}
