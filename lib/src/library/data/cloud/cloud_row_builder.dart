import 'package:hilody_source_api/hilody_source_api.dart';

import '../../domain/cloud/cloud_versions.dart';
import '../../domain/scan/read_rules.dart';
import '../../domain/scan/scan_diff.dart';
import '../../domain/scan/tag_read.dart';
import '../scan/track_row_builder.dart';

/// Whether no read of the file has reached this row, so the names a listing
/// gave may still stand or change. A rename can put a read row back to version
/// 0; its codec or album tells it apart.
bool isUnreadCloudRow(int tagsVersion, String? codec, String? album) =>
    tagsVersion == 0 && codec == null && album == null;

/// Builds raw [TagFields] from normalized source song fields.
TagFields serverTagFields({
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
}) => TagFields(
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
  rgTrackPeak: rgTrackPeak,
  rgAlbumGain: rgAlbumGain,
  rgAlbumPeak: rgAlbumPeak,
);

/// Builds a `tracks` snapshot row from normalized source song fields.
///
/// Shared by cloud browse writes and playback detail refresh so both paths
/// apply identical tag mapping and [LibraryReadRules], while keeping server
/// file paths out of `rel_path`.
BuiltTrack buildServerTagsRow({
  required int sourceId,
  required String sourceUid,
  required String locator,
  required int? sizeBytes,
  required String? revision,
  required int now,
  LibraryReadRules? readRules,
  StoredTrackRow? stored,
  TagFields? overrideFields,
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
  stored: stored,
  overrideFields: overrideFields,
  editedDescription: overrideFields?.description != null,
  tagsVersion: cloudTagsVersion,
  read: TagRead(
    path: '',
    fields: serverTagFields(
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
      rgTrackPeak: rgTrackPeak,
      rgAlbumGain: rgAlbumGain,
      rgAlbumPeak: rgAlbumPeak,
    ),
  ),
);

/// Raw tags of an item a server described; null when it carries none.
TagFields? cloudItemTagFields(CloudSongItem item) {
  final tags = item.serverTags;
  return tags == null
      ? null
      : serverTagFields(
          title: tags.title,
          artists: tags.artists,
          album: tags.album,
          albumArtists: tags.albumArtists,
          genres: tags.genres,
          composers: tags.composers,
          year: tags.year,
          trackNo: tags.trackNo,
          discNo: tags.discNo,
          durationMs: tags.durationMs,
          bitrate: tags.bitrate,
          codec: tags.codec,
          rgTrackGain: tags.rgTrackGain,
          rgTrackPeak: tags.rgTrackPeak,
          rgAlbumGain: tags.rgAlbumGain,
          rgAlbumPeak: tags.rgAlbumPeak,
        );
}

/// A `tracks` row from the server tags of [item].
BuiltTrack buildCloudItemRow(
  CloudSongItem item, {
  required int sourceId,
  required String sourceUid,
  required int now,
  LibraryReadRules? readRules,
  TagFields? overrideFields,
}) {
  final tags = item.serverTags;
  return buildServerTagsRow(
    sourceId: sourceId,
    sourceUid: sourceUid,
    locator: item.locator,
    sizeBytes: item.sizeBytes,
    revision: item.revision,
    now: now,
    readRules: readRules,
    overrideFields: overrideFields,
    title: tags?.title,
    artists: tags?.artists ?? const [],
    album: tags?.album,
    albumArtists: tags?.albumArtists ?? const [],
    genres: tags?.genres ?? const [],
    composers: tags?.composers ?? const [],
    year: tags?.year,
    trackNo: tags?.trackNo,
    discNo: tags?.discNo,
    durationMs: tags?.durationMs,
    bitrate: tags?.bitrate,
    codec: tags?.codec,
    rgTrackGain: tags?.rgTrackGain,
    rgTrackPeak: tags?.rgTrackPeak,
    rgAlbumGain: tags?.rgAlbumGain,
    rgAlbumPeak: tags?.rgAlbumPeak,
  );
}
