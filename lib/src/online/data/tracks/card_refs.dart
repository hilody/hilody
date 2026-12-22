import 'dart:convert';

import 'package:collection/collection.dart';

import '../../../foundation/text/unsafe_text.dart' show hasUnpairedSurrogate;
import '../../../library/domain/tags/extra_tags.dart' show extraTagsVersion;
import '../../domain/contract/contract_limits.dart';
import '../../domain/contract/online_card.dart';
import '../contract/card_reader.dart' show idProblem;

/// Largest `track_details.extra_tags` blob, in UTF-8 bytes (the limit the
/// tag reader keeps as well).
const maxExtraTagsBytes = 4096;

const _key = 'online';

/// An artist or album of an online song: the plugin's own [id] (checked,
/// never empty) and the [name] it was shown with.
class RefEntry {
  const RefEntry({required this.id, required this.name});

  final String id;
  final String name;

  @override
  bool operator ==(Object other) =>
      other is RefEntry && other.id == id && other.name == name;

  @override
  int get hashCode => Object.hash(id, name);

  /// No names or ids: they come from a plugin and may end up in logs.
  @override
  String toString() => 'RefEntry()';
}

/// The artist and album ids stored for an online song, as a later screen
/// reads them to open the artist or the album.
class CardRefs {
  const CardRefs({this.artists = const [], this.album});

  static const empty = CardRefs();

  final List<RefEntry> artists;
  final RefEntry? album;

  bool get isEmpty => artists.isEmpty && album == null;

  @override
  bool operator ==(Object other) {
    return other is CardRefs &&
        other.album == album &&
        const ListEquality<RefEntry>().equals(other.artists, artists);
  }

  @override
  int get hashCode => Object.hash(album, Object.hashAll(artists));

  @override
  String toString() =>
      'CardRefs(${artists.length} artists, '
      'album: ${album != null})';
}

/// [id] and [name] may be stored: the id passes the plugin id rules and the
/// name is a non-empty, valid, bounded text.
bool _usable(String? id, String? name) {
  if (id == null || name == null) return false;
  if (idProblem(id) != null) return false;
  if (name.isEmpty || name.runes.length > maxTitleRunes) return false;
  return !hasUnpairedSurrogate(name);
}

/// [id] and [name] as an entry, or null when either may not be stored.
RefEntry? _refEntryOf(String? id, String? name) =>
    _usable(id, name) ? RefEntry(id: id!, name: name!) : null;

RefEntry? _entryOf(Object? raw) {
  if (raw is! Map) return null;
  final id = raw['id'];
  final name = raw['name'];
  return _refEntryOf(id is String ? id : null, name is String ? name : null);
}

/// The JSON object of [raw] when it is one; null for null, broken JSON or
/// any other shape.
Map<String, Object?>? _objectOf(String? raw) {
  if (raw == null || raw.isEmpty) return null;
  try {
    final json = jsonDecode(raw);
    return json is Map<String, Object?> ? json : null;
  } on FormatException {
    return null;
  }
}

/// The refs held by an `extra_tags` blob. Null, broken JSON, another
/// version, wrong types and ids that fail the id rules give no refs for the
/// part concerned; never throws.
CardRefs decodeCardRefs(String? raw) {
  final json = _objectOf(raw);
  if (json == null || json['v'] != extraTagsVersion) return CardRefs.empty;
  final online = json[_key];
  if (online is! Map) return CardRefs.empty;
  final artists = online['artists'];
  return CardRefs(
    artists: [
      if (artists is List)
        for (final a in artists.take(maxCardArtists)) ?_entryOf(a),
    ],
    album: _entryOf(online['album']),
  );
}

/// The refs of [raw] can be rewritten: it is empty, broken JSON, not an
/// object, or a version 1 object whose other keys encode again. Another
/// version belongs to someone else and is left alone; so is a blob that
/// holds something JSON cannot write back (a stored `1e999`).
bool canWriteCardRefs(String? raw) {
  if (raw == null || raw.isEmpty) return true;
  final json = _objectOf(raw);
  if (json == null) return true;
  if (json['v'] != extraTagsVersion) return false;
  try {
    jsonEncode(_othersOf(raw));
    return true;
  } catch (_) {
    return false;
  }
}

Map<String, Object?> _othersOf(String? raw) {
  final json = _objectOf(raw);
  if (json == null || json['v'] != extraTagsVersion) return {};
  return {
    for (final e in json.entries)
      if (e.key != 'v' && e.key != _key) e.key: e.value,
  };
}

String _encode(Map<String, Object?> others, CardRefs refs) => jsonEncode({
  'v': extraTagsVersion,
  ...others,
  if (!refs.isEmpty)
    _key: {
      if (refs.artists.isNotEmpty)
        'artists': [
          for (final a in refs.artists) {'id': a.id, 'name': a.name},
        ],
      if (refs.album != null)
        'album': {'id': refs.album!.id, 'name': refs.album!.name},
    },
});

/// The refs that fit next to the other keys of [existing] and the blob that
/// holds them. Invalid entries and everything past [maxCardArtists] are
/// dropped, then artists from the end and last the album until the blob is
/// within [maxExtraTagsBytes]. Each entry is encoded once and the sizes are
/// added up; the blob is null when nothing is left to store. [existing] must
/// pass [canWriteCardRefs].
({CardRefs refs, String? blob}) fitCardRefs(String? existing, CardRefs refs) {
  final others = _othersOf(existing);
  final base = utf8.encode(_encode(others, CardRefs.empty)).length;
  final artists = [
    for (final a in refs.artists.take(maxCardArtists))
      ?_refEntryOf(a.id, a.name),
  ];
  final album = refs.album == null
      ? null
      : _refEntryOf(refs.album!.id, refs.album!.name);
  int sizeOf(RefEntry e) =>
      utf8.encode(jsonEncode({'id': e.id, 'name': e.name})).length;
  final lengths = [for (final a in artists) sizeOf(a)];
  final albumBytes = album == null ? 0 : sizeOf(album);
  // `,"online":{` + parts + `}}` replaces the closing brace of the base.
  const frame = 11 + 2;
  const artistsKey = 11; // "artists":[ ... ]  (the `]` is one more)
  const albumKey = 8; // "album":
  var artistBytes = lengths.fold(0, (a, b) => a + b) + lengths.length - 1;
  var count = artists.length;
  bool fits(int k) {
    final parts = <int>[
      if (k > 0) artistsKey + artistBytes + 1,
      if (album != null) albumKey + albumBytes,
    ];
    if (parts.isEmpty) return true;
    final total =
        base - 1 + frame + parts.fold(0, (a, b) => a + b) + parts.length - 1;
    return total <= maxExtraTagsBytes;
  }

  while (count > 0 && !fits(count)) {
    count--;
    artistBytes -= lengths[count] + 1;
  }
  final keepAlbum = album != null && fits(count);
  final fitted = CardRefs(
    artists: artists.sublist(0, count),
    album: keepAlbum ? album : null,
  );
  final empty = fitted.isEmpty && others.isEmpty;
  return (refs: fitted, blob: empty ? null : _encode(others, fitted));
}

/// The blob of [fitCardRefs]; null when nothing is left to store.
String? encodeCardRefs(String? existing, CardRefs refs) =>
    fitCardRefs(existing, refs).blob;

/// One song while the cards of a write are folded over what is stored:
/// the stored artist and album text, the stored blob and the refs it holds.
/// Cards are applied in order, so a repeated card follows the same rules as
/// the first.
class SongRefsState {
  SongRefsState({
    this.artist,
    this.album,
    this.raw,
    this.artistUnwritten = false,
  }) : stored = decodeCardRefs(raw),
      refs = decodeCardRefs(raw);

  /// `tracks.artist` and `tracks.album` as they are now.
  String? artist;
  String? album;

  /// [artist] is only remembered for a song without a row: until a card
  /// brings a text, the ids of any card are taken, as for a new song.
  bool artistUnwritten;

  /// `track_details.extra_tags` as read, null when absent.
  final String? raw;

  /// The refs [raw] held before any card.
  final CardRefs stored;
  CardRefs refs;

  /// Merges one card, per field like the `tracks` columns:
  /// - artists: cards with some usable ids and an artist text replace the
  ///   stored ones (without text: only when no text is known or the names
  ///   are the stored ones); with none, they stay unless the card brings an
  ///   artist text that differs from the stored one; a card without artist
  ///   text leaves them;
  /// - album: absent stays; with an id it replaces; with only a name it stays
  ///   when the name equals the stored album text, else it is cleared.
  void apply(OnlineCard card) {
    final fresh = [
      for (final a in card.artists.take(maxCardArtists))
        ?_refEntryOf(a.id, a.name),
    ];
    final text = card.artist;
    if (fresh.isNotEmpty) {
      // Without artist text on the card the refs must not drift from the
      // stored text: they are replaced only when no text is known or when the
      // names are the stored ones (ids refreshed).
      final sameNames = const ListEquality<String>().equals(
        [for (final a in fresh) a.name],
        [for (final a in refs.artists) a.name],
      );
      if (text != null || artist == null || artistUnwritten || sameNames) {
        refs = CardRefs(artists: fresh, album: refs.album);
      }
    } else if (text != null && text != artist) {
      refs = CardRefs(album: refs.album);
    }
    if (text != null) {
      artist = text;
      artistUnwritten = false;
    }
    final ref = card.album;
    if (ref != null) {
      final entry = _refEntryOf(ref.id, ref.name);
      if (entry != null) {
        refs = CardRefs(artists: refs.artists, album: entry);
      } else if (ref.name != album) {
        refs = CardRefs(artists: refs.artists);
      }
      album = ref.name;
    }
  }
}
