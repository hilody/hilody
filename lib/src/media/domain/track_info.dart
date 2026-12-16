import 'package:collection/collection.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody/src/media/domain/remote_track_info.dart';
import 'package:hilody/src/media/domain/track_id.dart';

enum TrackAvailability { present, missing, hidden, remote }

final RegExp _cueSuffix = RegExp(r'#\d+$');

/// Upper-case file extension of a locator, for [TrackInfo.format]. Only a
/// trailing CUE suffix ('#NN') is stripped ('C# Minor.flac' keeps its name).
/// Null when there is no extension or the file is a '.cue' sheet.
String? formatFromLocator(String locator) {
  final path = locator.replaceFirst(_cueSuffix, '');
  final name = path.substring(path.lastIndexOf('/') + 1);
  final dot = name.lastIndexOf('.');
  if (dot <= 0 || dot == name.length - 1) return null;
  final ext = name.substring(dot + 1).toLowerCase();
  return ext == 'cue' ? null : ext.toUpperCase();
}

/// What every list, the player and media controls show for one track.
/// Playback resolves the file path separately; the UI never needs it.
class TrackInfo {
  const TrackInfo({
    required this.id,
    required this.title,
    required this.status,
    required this.relPath,
    this.artist,
    this.album,
    this.albumArtist,
    this.artists = const [],
    this.year,
    this.trackNo,
    this.discNo,
    this.durationMs,
    this.coverKey,
    this.albumKey,
    this.genre,
    this.language,
    this.format,
    this.sampleRate,
    this.bitrate,
    this.bitDepth,
    this.playCount = 0,
    this.remote,
    this.cloudSourceUid,
    this.cloudSourceKind,
    this.cloudGone = false,
  });

  final TrackId id;
  final String title;
  final String? artist;
  final String? album;
  final String? albumArtist;

  /// From track_artists, in tag order; empty = use [artist].
  final List<String> artists;
  final int? year;
  final int? trackNo;
  final int? discNo;
  final int? durationMs;
  final String? coverKey;

  /// Null when the track has no album.
  final AlbumKey? albumKey;
  final String? genre;
  final String? language;

  /// Upper-case codec/extension ('FLAC'): the `codec` column, falling back to
  /// `formatFromLocator(rel_path)`. A remote row uses the codec only (its
  /// locator is the plugin's id, not a file name).
  final String? format;
  final int? sampleRate;
  final int? bitrate;
  final int? bitDepth;
  final int playCount;
  final TrackAvailability status;
  final String relPath;

  /// Set for a row of a plugin source (status remote): where it came from.
  final RemoteTrackInfo? remote;

  /// Account identity for a cloud row, independent of the browsed account.
  final String? cloudSourceUid;
  final String? cloudSourceKind;
  final bool cloudGone;

  /// Seed of the placeholder cover when the track has no cover image: one value
  /// for every surface, so the same track never changes colour between them.
  String get coverSeed => albumKey?.encode() ?? title;

  @override
  bool operator ==(Object other) {
    if (other is! TrackInfo) return false;
    return const ListEquality<String>().equals(artists, other.artists) &&
        id == other.id &&
        title == other.title &&
        artist == other.artist &&
        album == other.album &&
        albumArtist == other.albumArtist &&
        year == other.year &&
        trackNo == other.trackNo &&
        discNo == other.discNo &&
        durationMs == other.durationMs &&
        coverKey == other.coverKey &&
        albumKey == other.albumKey &&
        genre == other.genre &&
        language == other.language &&
        format == other.format &&
        sampleRate == other.sampleRate &&
        bitrate == other.bitrate &&
        bitDepth == other.bitDepth &&
        playCount == other.playCount &&
        status == other.status &&
        relPath == other.relPath &&
        cloudSourceUid == other.cloudSourceUid &&
        cloudSourceKind == other.cloudSourceKind &&
        cloudGone == other.cloudGone &&
        remote == other.remote;
  }

  @override
  int get hashCode => Object.hashAll([
    id,
    title,
    artist,
    album,
    albumArtist,
    Object.hashAll(artists),
    year,
    trackNo,
    discNo,
    durationMs,
    coverKey,
    albumKey,
    genre,
    language,
    format,
    sampleRate,
    bitrate,
    bitDepth,
    playCount,
    status,
    relPath,
    remote,
    cloudSourceUid,
    cloudSourceKind,
    cloudGone,
  ]);

  @override
  String toString() => 'TrackInfo(${id.value}, $title)';
}
