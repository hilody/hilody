import '../../../media/domain/replay_gain.dart';
import '../../domain/cloud/source_error.dart';
import 'subsonic_fingerprint.dart';

String? _text(Object? value) => switch (value) {
  String() when value.trim().isNotEmpty => value,
  int() => '$value',
  _ => null,
};
int? _number(Object? value) =>
    value is num && value.isFinite ? value.toInt() : null;

double? _rgGain(Object? value) =>
    value is num ? normalizeReplayGainDb(value) : null;

double? _rgPeak(Object? value) =>
    value is num ? normalizeReplayGainPeak(value) : null;

Map<Object?, Object?>? _rgMap(Object? value) =>
    value is Map<Object?, Object?> ? value : null;

bool _hasNonFinite(Object? value) => switch (value) {
  num n => !n.isFinite,
  Map m => m.values.any(_hasNonFinite),
  List l => l.any(_hasNonFinite),
  _ => false,
};

Object? _sanitizeNonFinite(Object? value) => switch (value) {
  num n when !n.isFinite => null,
  Map m => <String, dynamic>{
    for (final e in m.entries) '${e.key}': _sanitizeNonFinite(e.value),
  },
  List l => [for (final v in l) _sanitizeNonFinite(v)],
  _ => value,
};

Map<String, dynamic> _forFingerprint(Map<String, dynamic> song) {
  final rg = song['replayGain'];
  if (!_hasNonFinite(rg)) return song;
  return {...song, 'replayGain': _sanitizeNonFinite(rg)};
}

List<String> _names(Object? objects, Object? fallback) {
  final names = <String>[];
  if (objects is List) {
    for (final o in objects) {
      final name = _text(o is Map ? o['name'] ?? o['value'] : o);
      if (name != null) names.add(name);
    }
  }
  return names.isEmpty ? [?_text(fallback)] : names;
}

List<String> _composers(Map<String, dynamic> song) {
  final contributors = song['contributors'];
  return _names([
    if (contributors is List)
      for (final c in contributors)
        if (c is Map && _text(c['role'])?.toLowerCase() == 'composer')
          c['artist'],
  ], song['displayComposer'] ?? song['composer']);
}

/// Shared by browse and getSong. The library layer converts this to TagFields.
final class SubsonicSong {
  SubsonicSong._(
    Map<String, dynamic> song,
    this.locator,
    this.title,
    bool detail,
  ) : revision = subsonicFingerprint(_forFingerprint(song), detail: detail),
      coverRef = _text(song['coverArt']),
      album = _text(song['album']),
      artists = _names(song['artists'], song['artist']),
      albumArtists = _names(song['albumArtists'], song['albumArtist']),
      composers = _composers(song),
      genres = _names(song['genres'], song['genre']),
      trackNo = _number(song['track']),
      discNo = _number(song['discNumber']),
      year = _number(song['year']),
      durationMs = _number(song['duration']) == null
          ? null
          : ((song['duration'] as num) * 1000).round(),
      size = _number(song['size']),
      bitrate = _number(song['bitRate']),
      codec = _text(song['suffix']),
      rgTrackGain = _rgGain(_rgMap(song['replayGain'])?['trackGain']),
      rgTrackPeak = _rgPeak(_rgMap(song['replayGain'])?['trackPeak']),
      rgAlbumGain = _rgGain(_rgMap(song['replayGain'])?['albumGain']),
      rgAlbumPeak = _rgPeak(_rgMap(song['replayGain'])?['albumPeak']);

  factory SubsonicSong.fromJson(
    Map<String, dynamic> song, {
    bool detail = false,
  }) {
    final id = _text(song['id']);
    final title = _text(song['title']);
    if (id == null || title == null) {
      throw const SourceError(SourceErrorKind.protocol);
    }
    return SubsonicSong._(song, id, title, detail);
  }
  final String locator, title;
  final String? revision, coverRef, album, codec;
  final List<String> artists, albumArtists, genres, composers;
  final int? trackNo, discNo, year, durationMs, size, bitrate;
  final double? rgTrackGain, rgTrackPeak, rgAlbumGain, rgAlbumPeak;
}
