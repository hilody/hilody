import 'dart:convert';

/// Version written into every `track_details.extra_tags` blob.
const extraTagsVersion = 1;

/// Largest encoded blob, in UTF-8 bytes. The description is cut to fit.
const _maxBytes = 4096;

/// Raw release date strings are short; anything longer is dropped.
const _maxReleaseDateBytes = 64;

/// Maximum accepted absolute ReplayGain value in dB.
const _maxRgGainDb = 64.0;

/// Maximum accepted ReplayGain sample peak (must be strictly positive).
const _maxRgPeak = 10.0;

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

double? _cleanGain(double? value) {
  if (value == null || !value.isFinite || value.abs() > _maxRgGainDb) {
    return null;
  }
  final rounded = (value * 100).round() / 100;
  return rounded == 0 ? 0.0 : rounded;
}

double? _cleanPeak(double? value) {
  if (value == null || !value.isFinite || value <= 0 || value > _maxRgPeak) {
    return null;
  }
  return value;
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
  final trackGain = _cleanGain(rgTrackGain);
  final trackKind = trackGain == null
      ? null
      : (rgTrackKind ?? ReplayGainKind.rg);
  final trackPeak = _cleanPeak(rgTrackPeak);
  final albumGain = _cleanGain(rgAlbumGain);
  final albumKind = albumGain == null
      ? null
      : (rgAlbumKind ?? ReplayGainKind.rg);
  final albumPeak = _cleanPeak(rgAlbumPeak);
  final hasOther =
      date != null ||
      trackGain != null ||
      trackPeak != null ||
      albumGain != null ||
      albumPeak != null;
  if (!hasOther && text == null) return null;

  String encodeWith(String? desc) => _json(
    releaseDate: date,
    description: desc,
    rgTrackGain: trackGain,
    rgTrackKind: trackKind,
    rgTrackPeak: trackPeak,
    rgAlbumGain: albumGain,
    rgAlbumKind: albumKind,
    rgAlbumPeak: albumPeak,
  );

  final full = encodeWith(text);
  if (utf8.encode(full).length <= _maxBytes || text == null) return full;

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

(double?, ReplayGainKind?) _decodeGainWithKind(
  Object? rawGain,
  Object? rawKind,
) {
  final gain = rawGain is num ? _cleanGain(rawGain.toDouble()) : null;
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
    rgTrackPeak: trackPeak is num ? _cleanPeak(trackPeak.toDouble()) : null,
    rgAlbumGain: albumGain,
    rgAlbumKind: albumKind,
    rgAlbumPeak: albumPeak is num ? _cleanPeak(albumPeak.toDouble()) : null,
  );
}
