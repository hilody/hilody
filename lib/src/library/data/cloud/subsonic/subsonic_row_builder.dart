import '../../../domain/cloud/cloud_versions.dart';
import '../../../domain/scan/read_rules.dart';
import '../../../domain/scan/tag_read.dart';
import '../../../domain/tags/extra_tags.dart' show ReplayGainKind;
import '../../scan/track_row_builder.dart';

/// Builds a `tracks` snapshot row from normalized Subsonic song fields.
///
/// Shared by cloud browse writes and playback detail refresh so both paths
/// apply identical tag mapping and [LibraryReadRules], while keeping server
/// file paths out of `rel_path`.
BuiltTrack buildSubsonicTrackRow({
  required int sourceId,
  required String sourceUid,
  required String locator,
  required int? sizeBytes,
  required String? revision,
  required int now,
  LibraryReadRules? readRules,
  String? title,
  List<String> artists = const [],
  String? album,
  List<String> albumArtists = const [],
  List<String> genres = const [],
  List<String> composers = const [],
  int? year,
  int? trackNo,
  int? discNo,
  int? durationMs,
  int? bitrate,
  String? codec,
  double? rgTrackGain,
  double? rgTrackPeak,
  double? rgAlbumGain,
  double? rgAlbumPeak,
}) => buildSnapshotRow(
  sourceId: sourceId,
  sourceUid: sourceUid,
  locator: locator,
  relPath: '',
  mtimeMs: null,
  sizeBytes: sizeBytes,
  revision: revision,
  now: now,
  readRules: readRules,
  tagsVersion: cloudTagsVersion,
  read: TagRead(
    path: '',
    fields: TagFields(
      title: title,
      artists: artists,
      album: album,
      albumArtists: albumArtists,
      genres: genres,
      composers: composers,
      year: year,
      trackNo: trackNo,
      discNo: discNo,
      durationMs: durationMs,
      bitrate: bitrate,
      codec: codec,
      rgTrackGain: rgTrackGain,
      rgTrackKind: rgTrackGain == null ? null : ReplayGainKind.rg,
      rgTrackPeak: rgTrackPeak,
      rgAlbumGain: rgAlbumGain,
      rgAlbumKind: rgAlbumGain == null ? null : ReplayGainKind.rg,
      rgAlbumPeak: rgAlbumPeak,
    ),
  ),
);
