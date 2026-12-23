import 'dart:convert';

import 'package:collection/collection.dart';

import '../../../foundation/result.dart';
import '../../../foundation/text/text_fold.dart' show stripInvisible;
import '../../../media/domain/replay_gain.dart';
import '../info/release_date.dart';
import '../scan/tag_read.dart';
import 'extra_tags.dart';

/// Codec version for `track_edits.edits`, `track_edits.source`, and
/// `track_edits.version`.
const int trackEditsCodecVersion = 1;

/// Maximum UTF-8 byte length for encoded `edits` or `source` JSON blobs.
const int maxTrackEditsJsonBytes = 16 * 1024;

/// Starts an album id the app made up, so that it is never taken for a
/// MusicBrainz one (and is never written into a file).
const String appAlbumIdPrefix = 'hilody:';

const _albumIdKey = 'albumId';

/// Editable metadata fields stored in `track_edits.edits`.
enum TrackEditField {
  title,
  artist,
  albumArtist,
  album,
  composer,
  genre,
  releaseDate,
  trackNo,
  trackTotal,
  discNo,
  discTotal,
  language,
  comment,
  description,
}

final Map<String, TrackEditField> _fieldsByName = {
  for (final f in TrackEditField.values) f.name: f,
};

const _mapEq = MapEquality<TrackEditField, String?>();
const _listEq = ListEquality<String>();

/// [value] as a save stores it: trimmed, null when nothing visible is left.
String? cleanTagText(String? value) {
  final trimmed = value?.trim();
  return trimmed == null || stripInvisible(trimmed).trim().isEmpty
      ? null
      : trimmed;
}

List<String> _cleanList(List<String> values) =>
    List<String>.unmodifiable([for (final v in values) ?cleanTagText(v)]);

int? _parsePositiveInt(String? raw) {
  final text = cleanTagText(raw);
  if (text == null) return null;
  final parsed = int.tryParse(text);
  return parsed != null && parsed > 0 ? parsed : null;
}

/// Reason encoding [TrackEdits] or [TrackSource] was refused.
enum TrackEditsEncodeError {
  /// Encoded JSON exceeds [maxTrackEditsJsonBytes].
  tooLarge,

  /// Edited description exceeds the remaining UTF-8 budget of `extra_tags`.
  descriptionTooLong,
}

/// Sparse map of user overrides for one track.
///
/// An absent key means "use source". A key mapped to `null` means "user
/// explicitly cleared this field".
class TrackEdits {
  TrackEdits(Map<TrackEditField, String?> fields, {this.albumId})
    : fields = Map<TrackEditField, String?>.unmodifiable(fields);

  const TrackEdits.empty() : fields = const {}, albumId = null;

  final Map<TrackEditField, String?> fields;

  /// Overrides the album id of the tags, chosen by the app when an edit moves
  /// the song to another album; not a field the user edits. Null: the tag's
  /// own id. Empty: no id.
  final String? albumId;

  bool get isEmpty => fields.isEmpty && albumId == null;
  bool get isNotEmpty => !isEmpty;
  bool contains(TrackEditField field) => fields.containsKey(field);
  String? operator [](TrackEditField field) => fields[field];

  @override
  bool operator ==(Object other) =>
      other is TrackEdits &&
      other.albumId == albumId &&
      _mapEq.equals(fields, other.fields);

  @override
  int get hashCode => Object.hash(_mapEq.hash(fields), albumId);
}

/// Result of decoding `track_edits.edits`.
sealed class TrackEditsDecodeResult {
  const TrackEditsDecodeResult();
}

final class TrackEditsDecoded extends TrackEditsDecodeResult {
  const TrackEditsDecoded(this.edits);
  final TrackEdits edits;
}

final class TrackEditsUnusable extends TrackEditsDecodeResult {
  const TrackEditsUnusable(this.reason);
  final String reason;
}

/// Typed snapshot of the last authoritative raw [TagFields] read for a track.
///
/// Preserves multi-value lists, raw release date + year, tagged vs detected
/// language, sort tags, release flags, ReplayGain, and whether the title fell
/// back to the filename so edits can be applied or reverted losslessly.
class TrackSource {
  TrackSource({
    this.title,
    bool? titleFromFilename,
    List<String> artists = const [],
    this.artistText,
    this.album,
    List<String> albumArtists = const [],
    List<String> genres = const [],
    List<String> composers = const [],
    this.year,
    this.releaseDate,
    this.trackNo,
    this.trackTotal,
    this.discNo,
    this.discTotal,
    this.titleSort,
    this.artistSort,
    this.albumSort,
    this.languageTag,
    this.detectedLanguage,
    this.comment,
    this.description,
    this.compilation,
    List<String> releaseTypes = const [],
    this.mbAlbumId,
    this.rgTrackGain,
    this.rgTrackKind,
    this.rgTrackPeak,
    this.rgAlbumGain,
    this.rgAlbumKind,
    this.rgAlbumPeak,
  }) : titleFromFilename = titleFromFilename ?? (title == null),
       artists = List<String>.unmodifiable(artists),
       albumArtists = List<String>.unmodifiable(albumArtists),
       genres = List<String>.unmodifiable(genres),
       composers = List<String>.unmodifiable(composers),
       releaseTypes = List<String>.unmodifiable(releaseTypes);

  /// Captures a normalized raw tag snapshot from an authoritative [TagFields].
  factory TrackSource.fromTagFields(TagFields f) {
    final title = cleanTagText(f.title);
    final trackGain = normalizeReplayGainDb(f.rgTrackGain);
    final albumGain = normalizeReplayGainDb(f.rgAlbumGain);
    return TrackSource(
      title: title,
      titleFromFilename: title == null,
      artists: _cleanList(f.artists),
      album: cleanTagText(f.album),
      albumArtists: _cleanList(f.albumArtists),
      genres: _cleanList(f.genres),
      composers: _cleanList(f.composers),
      year: f.year,
      releaseDate: cleanTagText(f.releaseDate),
      trackNo: f.trackNo,
      trackTotal: f.trackTotal,
      discNo: f.discNo,
      discTotal: f.discTotal,
      titleSort: cleanTagText(f.titleSort),
      artistSort: cleanTagText(f.artistSort),
      albumSort: cleanTagText(f.albumSort),
      languageTag: cleanTagText(f.languageTag),
      detectedLanguage: cleanTagText(f.detectedLanguage),
      comment: cleanTagText(f.comment),
      description: cleanTagText(f.description),
      compilation: f.compilation,
      releaseTypes: _cleanList(f.releaseTypes),
      mbAlbumId: cleanTagText(f.mbAlbumId),
      rgTrackGain: trackGain,
      rgTrackKind: trackGain == null
          ? null
          : (f.rgTrackKind ?? ReplayGainKind.rg),
      rgTrackPeak: normalizeReplayGainPeak(f.rgTrackPeak),
      rgAlbumGain: albumGain,
      rgAlbumKind: albumGain == null
          ? null
          : (f.rgAlbumKind ?? ReplayGainKind.rg),
      rgAlbumPeak: normalizeReplayGainPeak(f.rgAlbumPeak),
    );
  }

  final String? title;

  /// True when the authoritative tag had no title and the builder fell back to
  /// the filename stem.
  final bool titleFromFilename;
  final List<String> artists;

  /// Credit line shown for [artists] when the origin sends both, as a plugin
  /// card does: its names are already separate and are never split again.
  /// Null for tags, whose line is [artists] joined.
  final String? artistText;
  final String? album;
  final List<String> albumArtists;
  final List<String> genres;
  final List<String> composers;
  final int? year;
  final String? releaseDate;
  final int? trackNo;
  final int? trackTotal;
  final int? discNo;
  final int? discTotal;
  final String? titleSort;
  final String? artistSort;
  final String? albumSort;
  final String? languageTag;
  final String? detectedLanguage;
  final String? comment;
  final String? description;
  final bool? compilation;
  final List<String> releaseTypes;
  final String? mbAlbumId;
  final double? rgTrackGain;
  final ReplayGainKind? rgTrackKind;
  final double? rgTrackPeak;
  final double? rgAlbumGain;
  final ReplayGainKind? rgAlbumKind;
  final double? rgAlbumPeak;

  /// Reconstructs [TagFields] suitable for the row builder, optionally carrying
  /// technical audio columns from [audioFrom].
  TagFields toTagFields({TagFields? audioFrom}) => TagFields(
    title: titleFromFilename ? null : title,
    artists: artists,
    album: album,
    albumArtists: albumArtists,
    genres: genres,
    composers: composers,
    year: year,
    releaseDate: releaseDate,
    trackNo: trackNo,
    trackTotal: trackTotal,
    discNo: discNo,
    discTotal: discTotal,
    titleSort: titleSort,
    artistSort: artistSort,
    albumSort: albumSort,
    languageTag: languageTag,
    detectedLanguage: detectedLanguage,
    comment: comment,
    description: description,
    durationMs: audioFrom?.durationMs,
    bitrate: audioFrom?.bitrate,
    sampleRate: audioFrom?.sampleRate,
    bitDepth: audioFrom?.bitDepth,
    channels: audioFrom?.channels,
    codec: audioFrom?.codec,
    compilation: compilation,
    releaseTypes: releaseTypes,
    mbAlbumId: mbAlbumId,
    rgTrackGain: rgTrackGain,
    rgTrackKind: rgTrackKind,
    rgTrackPeak: rgTrackPeak,
    rgAlbumGain: rgAlbumGain,
    rgAlbumKind: rgAlbumKind,
    rgAlbumPeak: rgAlbumPeak,
  );

  @override
  bool operator ==(Object other) =>
      other is TrackSource &&
      other.title == title &&
      other.titleFromFilename == titleFromFilename &&
      _listEq.equals(other.artists, artists) &&
      other.artistText == artistText &&
      other.album == album &&
      _listEq.equals(other.albumArtists, albumArtists) &&
      _listEq.equals(other.genres, genres) &&
      _listEq.equals(other.composers, composers) &&
      other.year == year &&
      other.releaseDate == releaseDate &&
      other.trackNo == trackNo &&
      other.trackTotal == trackTotal &&
      other.discNo == discNo &&
      other.discTotal == discTotal &&
      other.titleSort == titleSort &&
      other.artistSort == artistSort &&
      other.albumSort == albumSort &&
      other.languageTag == languageTag &&
      other.detectedLanguage == detectedLanguage &&
      other.comment == comment &&
      other.description == description &&
      other.compilation == compilation &&
      _listEq.equals(other.releaseTypes, releaseTypes) &&
      other.mbAlbumId == mbAlbumId &&
      other.rgTrackGain == rgTrackGain &&
      other.rgTrackKind == rgTrackKind &&
      other.rgTrackPeak == rgTrackPeak &&
      other.rgAlbumGain == rgAlbumGain &&
      other.rgAlbumKind == rgAlbumKind &&
      other.rgAlbumPeak == rgAlbumPeak;

  @override
  int get hashCode => Object.hashAll([
    title,
    titleFromFilename,
    _listEq.hash(artists),
    artistText,
    album,
    _listEq.hash(albumArtists),
    _listEq.hash(genres),
    _listEq.hash(composers),
    year,
    releaseDate,
    trackNo,
    trackTotal,
    discNo,
    discTotal,
    titleSort,
    artistSort,
    albumSort,
    languageTag,
    detectedLanguage,
    comment,
    description,
    compilation,
    _listEq.hash(releaseTypes),
    mbAlbumId,
    rgTrackGain,
    rgTrackKind,
    rgTrackPeak,
    rgAlbumGain,
    rgAlbumKind,
    rgAlbumPeak,
  ]);
}

/// Result of decoding `track_edits.source`.
sealed class TrackSourceDecodeResult {
  const TrackSourceDecodeResult();
}

final class TrackSourceDecoded extends TrackSourceDecodeResult {
  const TrackSourceDecoded(this.source);
  final TrackSource source;
}

final class TrackSourceUnusable extends TrackSourceDecodeResult {
  const TrackSourceUnusable(this.reason);
  final String reason;
}

/// Encodes [edits] as versioned JSON under [maxTrackEditsJsonBytes].
///
/// Refuses a description that would overflow the remaining 4 KiB budget of
/// `track_details.extra_tags` alongside [source] / [existingExtraTags].
Result<String, TrackEditsEncodeError> encodeTrackEdits(
  TrackEdits edits, {
  TagFields? source,
  String? existingExtraTags,
}) {
  if (edits.contains(TrackEditField.description)) {
    final desc = edits[TrackEditField.description];
    if (desc != null) {
      final effectiveReleaseDate = edits.contains(TrackEditField.releaseDate)
          ? edits[TrackEditField.releaseDate]
          : source?.releaseDate;
      if (!extraTagsDescriptionFits(
        desc,
        releaseDate: effectiveReleaseDate,
        releaseDateEdited: edits.contains(TrackEditField.releaseDate),
        rgTrackGain: source?.rgTrackGain,
        rgTrackKind: source?.rgTrackKind,
        rgTrackPeak: source?.rgTrackPeak,
        rgAlbumGain: source?.rgAlbumGain,
        rgAlbumKind: source?.rgAlbumKind,
        rgAlbumPeak: source?.rgAlbumPeak,
        existingExtraTags: existingExtraTags,
      )) {
        return const Err(TrackEditsEncodeError.descriptionTooLong);
      }
    }
  }
  final payload = <String, Object?>{'v': trackEditsCodecVersion};
  for (final entry in edits.fields.entries) {
    payload[entry.key.name] = entry.value;
  }
  if (edits.albumId case final id?) payload[_albumIdKey] = id;
  final encoded = jsonEncode(payload);
  if (utf8.encode(encoded).length > maxTrackEditsJsonBytes) {
    return const Err(TrackEditsEncodeError.tooLarge);
  }
  return Ok(encoded);
}

/// Decodes a `track_edits.edits` JSON string.
///
/// Unknown keys are ignored for forward compatibility within the same version;
/// malformed JSON, non-objects, unsupported versions, wrong value types, or
/// blobs over [maxTrackEditsJsonBytes] return [TrackEditsUnusable].
TrackEditsDecodeResult decodeTrackEdits(String raw) {
  if (utf8.encode(raw).length > maxTrackEditsJsonBytes) {
    return const TrackEditsUnusable('exceeds size cap');
  }
  final Object? parsed;
  try {
    parsed = jsonDecode(raw);
  } on FormatException {
    return const TrackEditsUnusable('invalid json');
  }
  if (parsed is! Map<String, Object?>) {
    return const TrackEditsUnusable('not a json object');
  }
  if (parsed['v'] != trackEditsCodecVersion) {
    return TrackEditsUnusable('unsupported version: ${parsed['v']}');
  }
  final fields = <TrackEditField, String?>{};
  for (final entry in parsed.entries) {
    if (entry.key == 'v') continue;
    final field = _fieldsByName[entry.key];
    if (field == null) continue;
    final value = entry.value;
    if (value != null && value is! String) {
      return TrackEditsUnusable('invalid value type for ${entry.key}');
    }
    fields[field] = value as String?;
  }
  // A legacy override may predate the reserve but must fit on its own.
  final description = cleanTagText(fields[TrackEditField.description]);
  if (description != null &&
      encodeExtraTags(description: description, editedDescription: true) ==
          null) {
    return const TrackEditsUnusable('description exceeds extra_tags size cap');
  }
  final albumId = parsed[_albumIdKey];
  if (albumId != null && albumId is! String) {
    return const TrackEditsUnusable('invalid value type for $_albumIdKey');
  }
  return TrackEditsDecoded(TrackEdits(fields, albumId: albumId as String?));
}

/// Encodes [source] as versioned JSON under [maxTrackEditsJsonBytes].
Result<String, TrackEditsEncodeError> encodeTrackSource(TrackSource source) {
  final payload = <String, Object?>{
    'v': trackEditsCodecVersion,
    'title': ?source.title,
    if (source.titleFromFilename) 'titleFromFilename': true,
    if (source.artists.isNotEmpty) 'artists': source.artists,
    'artistText': ?source.artistText,
    'album': ?source.album,
    if (source.albumArtists.isNotEmpty) 'albumArtists': source.albumArtists,
    if (source.genres.isNotEmpty) 'genres': source.genres,
    if (source.composers.isNotEmpty) 'composers': source.composers,
    'year': ?source.year,
    'releaseDate': ?source.releaseDate,
    'trackNo': ?source.trackNo,
    'trackTotal': ?source.trackTotal,
    'discNo': ?source.discNo,
    'discTotal': ?source.discTotal,
    'titleSort': ?source.titleSort,
    'artistSort': ?source.artistSort,
    'albumSort': ?source.albumSort,
    'languageTag': ?source.languageTag,
    'detectedLanguage': ?source.detectedLanguage,
    'comment': ?source.comment,
    'description': ?source.description,
    'compilation': ?source.compilation,
    if (source.releaseTypes.isNotEmpty) 'releaseTypes': source.releaseTypes,
    'mbAlbumId': ?source.mbAlbumId,
    'rgTrackGain': ?source.rgTrackGain,
    if (source.rgTrackGain != null && source.rgTrackKind != null)
      'rgTrackKind': source.rgTrackKind!.name,
    'rgTrackPeak': ?source.rgTrackPeak,
    'rgAlbumGain': ?source.rgAlbumGain,
    if (source.rgAlbumGain != null && source.rgAlbumKind != null)
      'rgAlbumKind': source.rgAlbumKind!.name,
    'rgAlbumPeak': ?source.rgAlbumPeak,
  };
  final encoded = jsonEncode(payload);
  if (utf8.encode(encoded).length > maxTrackEditsJsonBytes) {
    return const Err(TrackEditsEncodeError.tooLarge);
  }
  return Ok(encoded);
}

(String?, bool) _optString(Map<String, Object?> map, String key) {
  if (!map.containsKey(key)) return (null, true);
  final value = map[key];
  if (value == null) return (null, true);
  if (value is String) return (value, true);
  return (null, false);
}

(int?, bool) _optInt(Map<String, Object?> map, String key) {
  if (!map.containsKey(key)) return (null, true);
  final value = map[key];
  if (value == null) return (null, true);
  if (value is int) return (value, true);
  return (null, false);
}

(bool?, bool) _optBool(Map<String, Object?> map, String key) {
  if (!map.containsKey(key)) return (null, true);
  final value = map[key];
  if (value == null) return (null, true);
  if (value is bool) return (value, true);
  return (null, false);
}

(List<String>, bool) _optStringList(Map<String, Object?> map, String key) {
  if (!map.containsKey(key)) return (const [], true);
  final value = map[key];
  if (value == null) return (const [], true);
  if (value is! List<Object?>) return (const [], false);
  final out = <String>[];
  for (final item in value) {
    if (item is! String) return (const [], false);
    out.add(item);
  }
  return (out, true);
}

(double?, ReplayGainKind?, bool) _optGain(
  Map<String, Object?> map,
  String gainKey,
  String kindKey,
) {
  final rawGain = map[gainKey];
  if (rawGain != null && rawGain is! num) return (null, null, false);
  final gain = rawGain is num ? normalizeReplayGainDb(rawGain) : null;
  final rawKind = map[kindKey];
  if (rawKind != null && rawKind is! String) return (null, null, false);
  if (gain == null) return (null, null, true);
  final kind = switch (rawKind) {
    null || 'rg' => ReplayGainKind.rg,
    'r128' => ReplayGainKind.r128,
    _ => null,
  };
  if (kind == null) return (null, null, false);
  return (gain, kind, true);
}

(double?, bool) _optPeak(Map<String, Object?> map, String key) {
  if (!map.containsKey(key)) return (null, true);
  final value = map[key];
  if (value == null) return (null, true);
  if (value is! num) return (null, false);
  return (normalizeReplayGainPeak(value), true);
}

/// Decodes a `track_edits.source` JSON string.
///
/// Unknown keys are ignored; malformed JSON, unsupported versions, wrong value
/// types, or blobs over [maxTrackEditsJsonBytes] return [TrackSourceUnusable].
TrackSourceDecodeResult decodeTrackSource(String raw) {
  if (utf8.encode(raw).length > maxTrackEditsJsonBytes) {
    return const TrackSourceUnusable('exceeds size cap');
  }
  final Object? parsed;
  try {
    parsed = jsonDecode(raw);
  } on FormatException {
    return const TrackSourceUnusable('invalid json');
  }
  if (parsed is! Map<String, Object?>) {
    return const TrackSourceUnusable('not a json object');
  }
  if (parsed['v'] != trackEditsCodecVersion) {
    return TrackSourceUnusable('unsupported version: ${parsed['v']}');
  }

  final (title, titleOk) = _optString(parsed, 'title');
  final (titleFromFilename, tffOk) = _optBool(parsed, 'titleFromFilename');
  final (artists, artistsOk) = _optStringList(parsed, 'artists');
  final (artistText, artistTextOk) = _optString(parsed, 'artistText');
  final (album, albumOk) = _optString(parsed, 'album');
  final (albumArtists, albumArtistsOk) = _optStringList(parsed, 'albumArtists');
  final (genres, genresOk) = _optStringList(parsed, 'genres');
  final (composers, composersOk) = _optStringList(parsed, 'composers');
  final (year, yearOk) = _optInt(parsed, 'year');
  final (releaseDate, releaseDateOk) = _optString(parsed, 'releaseDate');
  final (trackNo, trackNoOk) = _optInt(parsed, 'trackNo');
  final (trackTotal, trackTotalOk) = _optInt(parsed, 'trackTotal');
  final (discNo, discNoOk) = _optInt(parsed, 'discNo');
  final (discTotal, discTotalOk) = _optInt(parsed, 'discTotal');
  final (titleSort, titleSortOk) = _optString(parsed, 'titleSort');
  final (artistSort, artistSortOk) = _optString(parsed, 'artistSort');
  final (albumSort, albumSortOk) = _optString(parsed, 'albumSort');
  final (languageTag, languageTagOk) = _optString(parsed, 'languageTag');
  final (detectedLanguage, detectedLangOk) = _optString(
    parsed,
    'detectedLanguage',
  );
  final (comment, commentOk) = _optString(parsed, 'comment');
  final (description, descriptionOk) = _optString(parsed, 'description');
  final (compilation, compilationOk) = _optBool(parsed, 'compilation');
  final (releaseTypes, releaseTypesOk) = _optStringList(parsed, 'releaseTypes');
  final (mbAlbumId, mbAlbumIdOk) = _optString(parsed, 'mbAlbumId');
  final (rgTrackGain, rgTrackKind, rgTrackOk) = _optGain(
    parsed,
    'rgTrackGain',
    'rgTrackKind',
  );
  final (rgTrackPeak, rgTrackPeakOk) = _optPeak(parsed, 'rgTrackPeak');
  final (rgAlbumGain, rgAlbumKind, rgAlbumOk) = _optGain(
    parsed,
    'rgAlbumGain',
    'rgAlbumKind',
  );
  final (rgAlbumPeak, rgAlbumPeakOk) = _optPeak(parsed, 'rgAlbumPeak');

  final valid =
      titleOk &&
      tffOk &&
      artistsOk &&
      artistTextOk &&
      albumOk &&
      albumArtistsOk &&
      genresOk &&
      composersOk &&
      yearOk &&
      releaseDateOk &&
      trackNoOk &&
      trackTotalOk &&
      discNoOk &&
      discTotalOk &&
      titleSortOk &&
      artistSortOk &&
      albumSortOk &&
      languageTagOk &&
      detectedLangOk &&
      commentOk &&
      descriptionOk &&
      compilationOk &&
      releaseTypesOk &&
      mbAlbumIdOk &&
      rgTrackOk &&
      rgTrackPeakOk &&
      rgAlbumOk &&
      rgAlbumPeakOk;
  if (!valid) {
    return const TrackSourceUnusable('invalid field type');
  }
  return TrackSourceDecoded(
    TrackSource(
      title: title,
      titleFromFilename: titleFromFilename ?? (title == null),
      artists: artists,
      artistText: artistText,
      album: album,
      albumArtists: albumArtists,
      genres: genres,
      composers: composers,
      year: year,
      releaseDate: releaseDate,
      trackNo: trackNo,
      trackTotal: trackTotal,
      discNo: discNo,
      discTotal: discTotal,
      titleSort: titleSort,
      artistSort: artistSort,
      albumSort: albumSort,
      languageTag: languageTag,
      detectedLanguage: detectedLanguage,
      comment: comment,
      description: description,
      compilation: compilation,
      releaseTypes: releaseTypes,
      mbAlbumId: mbAlbumId,
      rgTrackGain: rgTrackGain,
      rgTrackKind: rgTrackKind,
      rgTrackPeak: rgTrackPeak,
      rgAlbumGain: rgAlbumGain,
      rgAlbumKind: rgAlbumKind,
      rgAlbumPeak: rgAlbumPeak,
    ),
  );
}

/// Applies user [edits] on top of raw [source] tags before passing to the row
/// builder.
///
/// - Editing `title`, `artist`, or `album` clears the corresponding sort tag so
///   the builder derives sort order from the new text.
/// - Editing `language` sets `languageTag` and clears `detectedLanguage` so the
///   builder records `language_detected = 0` (and clearing language stays null).
/// - Editing `releaseDate` parses and sets both `releaseDate` and `year`.
/// - Unedited fields keep their exact raw values (including multi-value lists).
TagFields applyTrackEdits(TagFields source, TrackEdits edits) {
  if (edits.isEmpty) return source;

  final hasTitle = edits.contains(TrackEditField.title);
  final hasArtist = edits.contains(TrackEditField.artist);
  final hasAlbumArtist = edits.contains(TrackEditField.albumArtist);
  final hasAlbum = edits.contains(TrackEditField.album);
  final hasComposer = edits.contains(TrackEditField.composer);
  final hasGenre = edits.contains(TrackEditField.genre);
  final hasReleaseDate = edits.contains(TrackEditField.releaseDate);
  final hasLanguage = edits.contains(TrackEditField.language);

  List<String> singleOrEmpty(String? raw) {
    final cleaned = cleanTagText(raw);
    return cleaned == null ? const [] : [cleaned];
  }

  int? year = source.year;
  String? releaseDate = source.releaseDate;
  if (hasReleaseDate) {
    final raw = cleanTagText(edits[TrackEditField.releaseDate]);
    if (raw == null) {
      year = null;
      releaseDate = null;
    } else {
      final parsed = parseReleaseDate(raw);
      year = parsed?.year;
      releaseDate = parsed != null ? raw : null;
    }
  }

  return TagFields(
    title: hasTitle ? cleanTagText(edits[TrackEditField.title]) : source.title,
    artists: hasArtist
        ? singleOrEmpty(edits[TrackEditField.artist])
        : source.artists,
    album: hasAlbum ? cleanTagText(edits[TrackEditField.album]) : source.album,
    albumArtists: hasAlbumArtist
        ? singleOrEmpty(edits[TrackEditField.albumArtist])
        : source.albumArtists,
    genres: hasGenre
        ? singleOrEmpty(edits[TrackEditField.genre])
        : source.genres,
    composers: hasComposer
        ? singleOrEmpty(edits[TrackEditField.composer])
        : source.composers,
    year: year,
    releaseDate: releaseDate,
    trackNo: edits.contains(TrackEditField.trackNo)
        ? _parsePositiveInt(edits[TrackEditField.trackNo])
        : source.trackNo,
    trackTotal: edits.contains(TrackEditField.trackTotal)
        ? _parsePositiveInt(edits[TrackEditField.trackTotal])
        : source.trackTotal,
    discNo: edits.contains(TrackEditField.discNo)
        ? _parsePositiveInt(edits[TrackEditField.discNo])
        : source.discNo,
    discTotal: edits.contains(TrackEditField.discTotal)
        ? _parsePositiveInt(edits[TrackEditField.discTotal])
        : source.discTotal,
    titleSort: hasTitle ? null : source.titleSort,
    artistSort: hasArtist ? null : source.artistSort,
    albumSort: hasAlbum ? null : source.albumSort,
    languageTag: hasLanguage
        ? cleanTagText(edits[TrackEditField.language])
        : source.languageTag,
    detectedLanguage: hasLanguage ? null : source.detectedLanguage,
    comment: edits.contains(TrackEditField.comment)
        ? cleanTagText(edits[TrackEditField.comment])
        : source.comment,
    description: edits.contains(TrackEditField.description)
        ? cleanTagText(edits[TrackEditField.description])
        : source.description,
    durationMs: source.durationMs,
    bitrate: source.bitrate,
    sampleRate: source.sampleRate,
    bitDepth: source.bitDepth,
    channels: source.channels,
    codec: source.codec,
    compilation: source.compilation,
    releaseTypes: source.releaseTypes,
    mbAlbumId: edits.albumId == null
        ? source.mbAlbumId
        : cleanTagText(edits.albumId),
    rgTrackGain: source.rgTrackGain,
    rgTrackKind: source.rgTrackKind,
    rgTrackPeak: source.rgTrackPeak,
    rgAlbumGain: source.rgAlbumGain,
    rgAlbumKind: source.rgAlbumKind,
    rgAlbumPeak: source.rgAlbumPeak,
  );
}
