import 'dart:convert';

import '../../../media/domain/replay_gain.dart';

/// Version written into every `track_details.extra_tags` blob.
const extraTagsVersion = 1;

/// Largest encoded blob, in UTF-8 bytes. The description is cut to fit.
const _maxBytes = 4096;

/// Raw release date strings are short; anything longer is dropped.
const _maxReleaseDateBytes = 64;

const _rgKeys = {
  'rgTrackGain',
  'rgTrackKind',
  'rgTrackPeak',
  'rgAlbumGain',
  'rgAlbumKind',
  'rgAlbumPeak',
};

/// Which tag family a ReplayGain value came from.
enum ReplayGainKind { rg, r128 }

/// Tag fields without a column of their own, kept in one JSON blob.
class ExtraTags {
  const ExtraTags({
    this.releaseDate,
    this.description,
    this.rgTrackGain,
    this.rgTrackKind,
    this.rgTrackPeak,
    this.rgAlbumGain,
    this.rgAlbumKind,
    this.rgAlbumPeak,
  });

  /// Raw tag text (`YYYY`, `YYYY-MM-DD`, ...); see `parseReleaseDate`.
  final String? releaseDate;
  final String? description;

  /// Track loudness gain in dB (2 decimals; R128 kept at −23 LUFS).
  final double? rgTrackGain;

  /// Tag family of [rgTrackGain]; non-null iff [rgTrackGain] is non-null.
  final ReplayGainKind? rgTrackKind;

  /// Track sample peak in `(0, 10]`.
  final double? rgTrackPeak;

  /// Album loudness gain in dB (2 decimals; R128 kept at −23 LUFS).
  final double? rgAlbumGain;

  /// Tag family of [rgAlbumGain]; non-null iff [rgAlbumGain] is non-null.
  final ReplayGainKind? rgAlbumKind;

  /// Album sample peak in `(0, 10]`.
  final double? rgAlbumPeak;

  bool get isEmpty =>
      releaseDate == null &&
      description == null &&
      rgTrackGain == null &&
      rgTrackPeak == null &&
      rgAlbumGain == null &&
      rgAlbumPeak == null;

  @override
  bool operator ==(Object other) =>
      other is ExtraTags &&
      other.releaseDate == releaseDate &&
      other.description == description &&
      other.rgTrackGain == rgTrackGain &&
      other.rgTrackKind == rgTrackKind &&
      other.rgTrackPeak == rgTrackPeak &&
      other.rgAlbumGain == rgAlbumGain &&
      other.rgAlbumKind == rgAlbumKind &&
      other.rgAlbumPeak == rgAlbumPeak;

  @override
  int get hashCode => Object.hash(
    releaseDate,
    description,
    rgTrackGain,
    rgTrackKind,
    rgTrackPeak,
    rgAlbumGain,
    rgAlbumKind,
    rgAlbumPeak,
  );
}

String? _clean(String? s) {
  final t = s?.trim();
  return t == null || t.isEmpty ? null : t;
}

typedef _NormalizedRg = ({
  double? trackGain,
  ReplayGainKind? trackKind,
  double? trackPeak,
  double? albumGain,
  ReplayGainKind? albumKind,
  double? albumPeak,
});

_NormalizedRg _normalizeRg({
  double? rgTrackGain,
  ReplayGainKind? rgTrackKind,
  double? rgTrackPeak,
  double? rgAlbumGain,
  ReplayGainKind? rgAlbumKind,
  double? rgAlbumPeak,
}) {
  final trackGain = normalizeReplayGainDb(rgTrackGain);
  final trackKind = trackGain == null
      ? null
      : (rgTrackKind ?? ReplayGainKind.rg);
  final trackPeak = normalizeReplayGainPeak(rgTrackPeak);
  final albumGain = normalizeReplayGainDb(rgAlbumGain);
  final albumKind = albumGain == null
      ? null
      : (rgAlbumKind ?? ReplayGainKind.rg);
  final albumPeak = normalizeReplayGainPeak(rgAlbumPeak);
  return (
    trackGain: trackGain,
    trackKind: trackKind,
    trackPeak: trackPeak,
    albumGain: albumGain,
    albumKind: albumKind,
    albumPeak: albumPeak,
  );
}

String? _fitDescription(
  String text, {
  required bool hasOther,
  required String Function(String? desc) encodeWith,
}) {
  final full = encodeWith(text);
  if (utf8.encode(full).length <= _maxBytes) return full;

  final runes = text.runes.toList();
  // Binary search for the longest prefix whose encoded JSON fits in _maxBytes.
  var lo = 0;
  var hi = runes.length > _maxBytes ? _maxBytes : runes.length;
  String? best;
  while (lo <= hi) {
    final mid = (lo + hi) >> 1;
    final cutText = mid == 0
        ? null
        : _clean(String.fromCharCodes(runes, 0, mid));
    final candidate = encodeWith(cutText);
    if (utf8.encode(candidate).length <= _maxBytes) {
      best = cutText == null && !hasOther ? null : candidate;
      lo = mid + 1;
    } else {
      hi = mid - 1;
    }
  }
  return best;
}

String _json({
  String? releaseDate,
  String? description,
  double? rgTrackGain,
  ReplayGainKind? rgTrackKind,
  double? rgTrackPeak,
  double? rgAlbumGain,
  ReplayGainKind? rgAlbumKind,
  double? rgAlbumPeak,
}) => jsonEncode({
  'v': extraTagsVersion,
  'releaseDate': ?releaseDate,
  'description': ?description,
  'rgTrackGain': ?rgTrackGain,
  if (rgTrackGain != null && rgTrackKind != null)
    'rgTrackKind': rgTrackKind.name,
  'rgTrackPeak': ?rgTrackPeak,
  'rgAlbumGain': ?rgAlbumGain,
  if (rgAlbumGain != null && rgAlbumKind != null)
    'rgAlbumKind': rgAlbumKind.name,
  'rgAlbumPeak': ?rgAlbumPeak,
});

/// Encodes optional tag fields for `extra_tags`. Null when every field is
/// empty. The blob always carries `"v"`, skips null keys and never exceeds
/// 4 KB: a longer description is cut on a Unicode scalar boundary to the
/// longest prefix that fits.
String? encodeExtraTags({
  String? releaseDate,
  String? description,
  double? rgTrackGain,
  ReplayGainKind? rgTrackKind,
  double? rgTrackPeak,
  double? rgAlbumGain,
  ReplayGainKind? rgAlbumKind,
  double? rgAlbumPeak,
}) {
  var date = _clean(releaseDate);
  // A date that long is garbage: drop it rather than keep a prefix.
  if (date != null && utf8.encode(date).length > _maxReleaseDateBytes) {
    date = null;
  }
  final text = _clean(description);
  final rg = _normalizeRg(
    rgTrackGain: rgTrackGain,
    rgTrackKind: rgTrackKind,
    rgTrackPeak: rgTrackPeak,
    rgAlbumGain: rgAlbumGain,
    rgAlbumKind: rgAlbumKind,
    rgAlbumPeak: rgAlbumPeak,
  );
  final hasOther =
      date != null ||
      rg.trackGain != null ||
      rg.trackPeak != null ||
      rg.albumGain != null ||
      rg.albumPeak != null;
  if (!hasOther && text == null) return null;

  String encodeWith(String? desc) => _json(
    releaseDate: date,
    description: desc,
    rgTrackGain: rg.trackGain,
    rgTrackKind: rg.trackKind,
    rgTrackPeak: rg.trackPeak,
    rgAlbumGain: rg.albumGain,
    rgAlbumKind: rg.albumKind,
    rgAlbumPeak: rg.albumPeak,
  );

  if (text == null) return encodeWith(null);
  return _fitDescription(text, hasOther: hasOther, encodeWith: encodeWith);
}

/// Returns `true` when the six ReplayGain fields stored in [existing] match
/// the normalized incoming ReplayGain values.
bool replayGainEquals(
  String? existing, {
  double? rgTrackGain,
  ReplayGainKind? rgTrackKind,
  double? rgTrackPeak,
  double? rgAlbumGain,
  ReplayGainKind? rgAlbumKind,
  double? rgAlbumPeak,
}) {
  final stored = decodeExtraTags(existing);
  final next = _normalizeRg(
    rgTrackGain: rgTrackGain,
    rgTrackKind: rgTrackKind,
    rgTrackPeak: rgTrackPeak,
    rgAlbumGain: rgAlbumGain,
    rgAlbumKind: rgAlbumKind,
    rgAlbumPeak: rgAlbumPeak,
  );
  return stored.rgTrackGain == next.trackGain &&
      stored.rgTrackKind == next.trackKind &&
      stored.rgTrackPeak == next.trackPeak &&
      stored.rgAlbumGain == next.albumGain &&
      stored.rgAlbumKind == next.albumKind &&
      stored.rgAlbumPeak == next.albumPeak;
}

/// Updates only the six ReplayGain keys on [existing], preserving every other
/// key (`description`, `releaseDate`, `online`, etc.), re-applying the 4 KB
/// cap, and returning `null` when no keys remain.
///
/// Blobs with another schema version or non-encodable foreign values are
/// returned unchanged.
String? updateExtraTagsReplayGain(
  String? existing, {
  double? rgTrackGain,
  ReplayGainKind? rgTrackKind,
  double? rgTrackPeak,
  double? rgAlbumGain,
  ReplayGainKind? rgAlbumKind,
  double? rgAlbumPeak,
}) {
  final next = _normalizeRg(
    rgTrackGain: rgTrackGain,
    rgTrackKind: rgTrackKind,
    rgTrackPeak: rgTrackPeak,
    rgAlbumGain: rgAlbumGain,
    rgAlbumKind: rgAlbumKind,
    rgAlbumPeak: rgAlbumPeak,
  );
  final rgEntries = <String, Object?>{
    'rgTrackGain': ?next.trackGain,
    if (next.trackGain != null && next.trackKind != null)
      'rgTrackKind': next.trackKind!.name,
    'rgTrackPeak': ?next.trackPeak,
    'rgAlbumGain': ?next.albumGain,
    if (next.albumGain != null && next.albumKind != null)
      'rgAlbumKind': next.albumKind!.name,
    'rgAlbumPeak': ?next.albumPeak,
  };

  final others = <String, Object?>{};
  if (existing != null && existing.isNotEmpty) {
    Object? parsed;
    try {
      parsed = jsonDecode(existing);
    } on FormatException {
      parsed = null;
    }
    if (parsed is Map<String, Object?>) {
      final version = parsed['v'];
      if (version != null && version != extraTagsVersion) {
        return existing;
      }
      for (final entry in parsed.entries) {
        if (entry.key != 'v' && !_rgKeys.contains(entry.key)) {
          others[entry.key] = entry.value;
        }
      }
    }
  }

  if (others.isEmpty && rgEntries.isEmpty) return null;

  String encodeMap(Map<String, Object?> map) =>
      jsonEncode({'v': extraTagsVersion, ...map});

  try {
    final full = encodeMap({...others, ...rgEntries});
    if (utf8.encode(full).length <= _maxBytes) return full;

    final rawDesc = others['description'];
    if (rawDesc is String) {
      final text = _clean(rawDesc);
      final withoutDesc = {
        for (final e in others.entries)
          if (e.key != 'description') e.key: e.value,
      };
      if (text != null) {
        final fitted = _fitDescription(
          text,
          hasOther: withoutDesc.isNotEmpty || rgEntries.isNotEmpty,
          encodeWith: (desc) =>
              encodeMap({...withoutDesc, 'description': ?desc, ...rgEntries}),
        );
        if (fitted != null) return fitted;
      }
    }

    if (others.isNotEmpty) {
      final withoutRg = encodeMap(others);
      if (utf8.encode(withoutRg).length <= _maxBytes) return withoutRg;
    }
    return existing;
  } catch (_) {
    return existing;
  }
}

(double?, ReplayGainKind?) _decodeGainWithKind(
  Object? rawGain,
  Object? rawKind,
) {
  final gain = rawGain is num ? normalizeReplayGainDb(rawGain) : null;
  if (gain == null) return (null, null);
  final kind = switch (rawKind) {
    null || 'rg' => ReplayGainKind.rg,
    'r128' => ReplayGainKind.r128,
    _ => null,
  };
  return kind == null ? (null, null) : (gain, kind);
}

/// Reads an `extra_tags` blob. Null, broken JSON, a non-object, unknown keys
/// and values of the wrong type all give empty fields, never an error.
ExtraTags decodeExtraTags(String? raw) {
  if (raw == null || raw.isEmpty) return const ExtraTags();
  final Object? json;
  try {
    json = jsonDecode(raw);
  } on FormatException {
    return const ExtraTags();
  }
  if (json is! Map<String, Object?>) return const ExtraTags();
  final date = json['releaseDate'];
  final text = json['description'];
  final (trackGain, trackKind) = _decodeGainWithKind(
    json['rgTrackGain'],
    json['rgTrackKind'],
  );
  final (albumGain, albumKind) = _decodeGainWithKind(
    json['rgAlbumGain'],
    json['rgAlbumKind'],
  );
  final trackPeak = json['rgTrackPeak'];
  final albumPeak = json['rgAlbumPeak'];
  return ExtraTags(
    releaseDate: date is String ? _clean(date) : null,
    description: text is String ? _clean(text) : null,
    rgTrackGain: trackGain,
    rgTrackKind: trackKind,
    rgTrackPeak: trackPeak is num ? normalizeReplayGainPeak(trackPeak) : null,
    rgAlbumGain: albumGain,
    rgAlbumKind: albumKind,
    rgAlbumPeak: albumPeak is num ? normalizeReplayGainPeak(albumPeak) : null,
  );
}
