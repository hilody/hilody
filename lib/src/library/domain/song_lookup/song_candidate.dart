/// What a metadata plugin's `song` script answers, and its reader. The answer
/// is untrusted: every string is cleaned, a broken item is dropped alone.
library;

import 'dart:convert';

import '../../../foundation/text/unsafe_text.dart';
import '../info/release_date.dart';
import '../tags/track_edits.dart' show TrackEditField;

const maxSongAnswerBytes = 256 * 1024;
const maxSongCandidates = 10;
const maxSongReleases = 50;
const maxSongArtists = 20;
const maxSongText = 300;
const maxSongVersionText = 200;
const maxSongIdLength = 256;
const maxSongArtworkUrlLength = 2048;

/// An answer of broken items would otherwise give a reason for each.
const maxSongDropReasons = 3;

/// Title plus artists, and album plus album artists: together they stay well
/// under what one song's saved edits may hold.
const maxSongJoinedBytes = 2 * 1024;

const _maxDurationMs = 24 * 60 * 60 * 1000;

/// One release a recording is on.
class SongRelease {
  const SongRelease({
    required this.album,
    this.albumArtists = const [],
    this.date,
    this.trackNo,
    this.trackTotal,
    this.discNo,
    this.discTotal,
    this.compilation = false,
    this.artworkUrl,
    this.wrong = const {},
  });

  final String album;

  /// Empty without one.
  final List<String> albumArtists;

  /// `YYYY`, `YYYY-MM` or `YYYY-MM-DD`.
  final String? date;
  final int? trackNo;
  final int? trackTotal;
  final int? discNo;
  final int? discTotal;
  final bool compilation;

  /// The album's picture, `https` only. Shown, never filled into the song.
  final String? artworkUrl;

  /// Fields the source sent but that were unusable: unlike absent ones, they
  /// never clear what the song has.
  final Set<TrackEditField> wrong;
}

/// One recording of the answer.
class SongCandidate {
  const SongCandidate({
    required this.id,
    required this.title,
    required this.artists,
    this.durationMs,
    this.version = '',
    this.releases = const [],
    this.artworkUrl,
  });

  final String id;
  final String title;
  final List<String> artists;
  final int? durationMs;

  /// The source's note, like "live"; empty without one.
  final String version;

  /// Best first.
  final List<SongRelease> releases;

  /// The recording's own picture, `https` only.
  final String? artworkUrl;
}

class SongAnswer {
  const SongAnswer(this.candidates, this.dropped);

  final List<SongCandidate> candidates;

  /// Fixed reasons for the log, without any of the answer's text.
  final List<String> dropped;
}

/// The answer as a whole is unusable: a plugin fault, not "no such song".
class SongOutputException implements Exception {
  const SongOutputException(this.reason, {this.dropped = const []});

  final String reason;
  final List<String> dropped;

  @override
  String toString() => 'SongOutputException($reason)';
}

/// Reads the output JSON of `song`. Throws [SongOutputException] for more than
/// [maxSongAnswerBytes], a non-array, and a non-empty array without a single
/// usable candidate.
SongAnswer readSongCandidates(String json) {
  // The length check first spares encoding an oversized answer.
  if (json.length > maxSongAnswerBytes ||
      utf8.encode(json).length > maxSongAnswerBytes) {
    throw const SongOutputException('song output is too large');
  }
  final Object? data;
  try {
    data = jsonDecode(json);
  } on FormatException {
    throw const SongOutputException('song output is not JSON');
  }
  if (data is! List) {
    throw const SongOutputException('song output must be an array');
  }
  final candidates = <SongCandidate>[];
  final dropped = <String>[];
  final seen = <String>{};
  void note(String reason) {
    if (dropped.length < maxSongDropReasons) dropped.add(reason);
  }

  for (var i = 0; i < data.length; i++) {
    if (candidates.length >= maxSongCandidates) {
      note('results past the $maxSongCandidates-th were ignored');
      break;
    }
    final c = _candidate(data[i], (what) {
      note('result #${i + 1}: $what');
    });
    if (c == null) continue;
    if (seen.add(c.id)) {
      candidates.add(c);
    } else {
      note('result #${i + 1}: "id" repeats an earlier result');
    }
  }
  if (data.isNotEmpty && candidates.isEmpty) {
    throw SongOutputException(
      'song output has no usable result',
      dropped: dropped,
    );
  }
  return SongAnswer(candidates, dropped);
}

SongCandidate? _candidate(Object? item, void Function(String) drop) {
  SongCandidate? bad(String what) {
    drop(what);
    return null;
  }

  if (item is! Map) return bad('must be an object');
  final id = item['id'];
  if (id is! String ||
      id.isEmpty ||
      id.runes.length > maxSongIdLength ||
      unsafeFormatChars.hasMatch(id) ||
      hasUnpairedSurrogate(id)) {
    return bad('bad "id"');
  }
  final title = _text(item['title'], maxSongText);
  if (title == null) return bad('bad "title"');
  final artists = _names(item['artists']);
  if (artists == null) return bad('bad "artists"');
  if (_tooLong(title, artists)) return bad('title and artists are too long');
  var version = '';
  final rawVersion = item['version'];
  if (rawVersion != null) {
    // Losing the note would raise the match level, so the result goes.
    if (rawVersion is! String || hasUnpairedSurrogate(rawVersion)) {
      return bad('bad "version"');
    }
    version = _clean(rawVersion);
    // A note of hidden characters only is unreadable, not absent.
    if (version.runes.length > maxSongVersionText ||
        (version.isEmpty && rawVersion.trim().isNotEmpty)) {
      return bad('bad "version"');
    }
  }
  final ms = _integer(item['durationMs']);
  final releases = <SongRelease>[];
  final rawReleases = item['releases'];
  if (rawReleases is List) {
    for (var i = 0; i < rawReleases.length; i++) {
      if (releases.length >= maxSongReleases) {
        drop('releases past the $maxSongReleases-th were ignored');
        break;
      }
      final r = _release(rawReleases[i]);
      if (r == null) {
        drop('bad release #${i + 1}');
      } else {
        releases.add(r);
      }
    }
  } else if (rawReleases != null) {
    drop('"releases" must be an array');
  }
  return SongCandidate(
    id: id,
    title: title,
    artists: artists,
    durationMs: ms != null && ms > 0 && ms < _maxDurationMs ? ms : null,
    version: version,
    releases: releases,
    artworkUrl: readArtworkUrl(item['artworkUrl']),
  );
}

SongRelease? _release(Object? item) {
  if (item is! Map) return null;
  final album = _text(item['album'], maxSongText);
  if (album == null) return null;
  final wrong = <TrackEditField>{};

  var albumArtists = const <String>[];
  if (item['albumArtists'] != null) {
    final names = _names(item['albumArtists']);
    if (names == null) {
      wrong.add(TrackEditField.albumArtist);
    } else {
      albumArtists = names;
    }
  }
  if (_tooLong(album, albumArtists)) return null;

  String? date;
  final rawDate = item['date'];
  if (rawDate != null) {
    if (rawDate is String && _validDate(rawDate)) {
      date = rawDate;
    } else {
      wrong.add(TrackEditField.releaseDate);
    }
  }

  (int?, int?) pair(
    String noKey,
    String totalKey,
    TrackEditField noField,
    TrackEditField totalField,
  ) {
    final rawNo = item[noKey];
    final rawTotal = item[totalKey];
    if (rawNo == null && rawTotal == null) return (null, null);
    bool inRange(int? n) => n != null && n >= 1 && n <= 999;
    final no = _integer(rawNo);
    final total = _integer(rawTotal);
    if (!inRange(no) ||
        (rawTotal != null && (!inRange(total) || no! > total!))) {
      wrong.addAll([noField, totalField]);
      return (null, null);
    }
    return (no, total);
  }

  final track = pair(
    'trackNo',
    'trackTotal',
    TrackEditField.trackNo,
    TrackEditField.trackTotal,
  );
  final disc = pair(
    'discNo',
    'discTotal',
    TrackEditField.discNo,
    TrackEditField.discTotal,
  );
  return SongRelease(
    album: album,
    albumArtists: albumArtists,
    date: date,
    trackNo: track.$1,
    trackTotal: track.$2,
    discNo: disc.$1,
    discTotal: disc.$2,
    compilation: item['compilation'] == true,
    artworkUrl: readArtworkUrl(item['artworkUrl']),
    wrong: wrong,
  );
}

/// A bad link only loses the picture, without a word: the log never sees it.
String? readArtworkUrl(Object? raw) {
  if (raw is! String || raw.length > maxSongArtworkUrlLength) return null;
  final uri = Uri.tryParse(raw);
  return uri != null &&
          uri.isScheme('https') &&
          uri.host.isNotEmpty &&
          uri.userInfo.isEmpty
      ? raw
      : null;
}

final _breaks = RegExp(r'[\t\n\v\f\r\u0085\u2028\u2029]');
final _spaces = RegExp(r'\s+');
// Characters that show nothing but are not "format" ones.
final _blanks = RegExp(r'[\u034f\u115f\u1160\u2800\u3164\uffa0]');
// Variation selectors stay inside a name (emoji, kanji forms), not alone.
final _selectorsOnly = RegExp(
  r'^[\ufe00-\ufe0f\u{e0100}-\u{e01ef} ]+$',
  unicode: true,
);

String _clean(String raw) {
  final text = raw
      .replaceAll(_breaks, ' ')
      .replaceAll(unsafeFormatChars, '')
      .replaceAll(_blanks, '')
      .replaceAll(_spaces, ' ')
      .trim();
  return _selectorsOnly.hasMatch(text) ? '' : text;
}

/// The cleaned string of 1 to [max] characters; null otherwise. Never cut.
String? _text(Object? raw, int max) {
  if (raw is! String || hasUnpairedSurrogate(raw)) return null;
  final text = _clean(raw);
  return text.isEmpty || text.runes.length > max ? null : text;
}

List<String>? _names(Object? raw) {
  if (raw is! List || raw.isEmpty || raw.length > maxSongArtists) return null;
  final names = <String>[];
  for (final value in raw) {
    final name = _text(value, maxSongText);
    if (name == null) return null;
    names.add(name);
  }
  return names;
}

bool _tooLong(String name, List<String> artists) =>
    utf8.encode(name).length + utf8.encode(artists.join('; ')).length >
    maxSongJoinedBytes;

/// JSON written by JavaScript may spell a whole number as `8.0`.
int? _integer(Object? value) => switch (value) {
  int() => value,
  double() when value.isFinite && value == value.truncateToDouble() =>
    value.toInt(),
  _ => null,
};

final _dateShape = RegExp(r'^\d{4}(-\d{2}(-\d{2})?)?$');

bool _validDate(String text) {
  if (!_dateShape.hasMatch(text)) return false;
  final date = parseReleaseDate(text);
  if (date == null || date.year < 1000 || date.year > 2100) return false;
  // The parser drops a month or day that does not exist.
  if (text.length > 4 && date.month == null) return false;
  return text.length <= 7 || date.day != null;
}
