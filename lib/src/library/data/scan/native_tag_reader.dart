import '../../../rust/api/tags.dart';
import '../../domain/scan/tag_read.dart';
import '../../domain/tags/extra_tags.dart' show ReplayGainKind;
import 'native_error_mapping.dart';

/// Reads the tags of many files. The Rust call runs on its background pool.
abstract interface class TagReader {
  /// One result per path (matched by [TagRead.path]). May throw when the
  /// native library is unavailable.
  Future<List<TagRead>> read(List<String> paths);
}

/// [TagReader] over `read_tags_batch`; the only user of the generated API.
class RustTagReader implements TagReader {
  const RustTagReader();

  @override
  Future<List<TagRead>> read(List<String> paths) async {
    final dtos = await readTagsBatch(paths: paths);
    return [for (final dto in dtos) _map(dto)];
  }

  static TagRead _map(TagReadDto dto) {
    final e = dto.error;
    final f = dto.fields;
    return TagRead(
      path: dto.path,
      error: e == null ? null : failureOf(e),
      fields: f == null
          ? null
          : TagFields(
              title: f.title,
              artists: f.artists,
              album: f.album,
              albumArtists: f.albumArtists,
              genres: f.genres,
              composers: f.composers,
              year: f.year,
              releaseDate: f.releaseDate,
              trackNo: f.trackNo,
              trackTotal: f.trackTotal,
              discNo: f.discNo,
              discTotal: f.discTotal,
              titleSort: f.titleSort,
              artistSort: f.artistSort,
              albumSort: f.albumSort,
              languageTag: f.languageTag,
              detectedLanguage: f.detectedLanguage,
              comment: f.comment,
              description: f.description,
              durationMs: f.durationMs,
              bitrate: f.bitrate,
              sampleRate: f.sampleRate,
              bitDepth: f.bitDepth,
              channels: f.channels,
              codec: f.codec,
              compilation: f.compilation,
              releaseTypes: f.releaseTypes,
              mbAlbumId: f.mbAlbumId,
              rgTrackGain: f.rgTrackGain,
              rgTrackKind: _rgKind(f.rgTrackKind),
              rgTrackPeak: f.rgTrackPeak,
              rgAlbumGain: f.rgAlbumGain,
              rgAlbumKind: _rgKind(f.rgAlbumKind),
              rgAlbumPeak: f.rgAlbumPeak,
            ),
    );
  }

  static ReplayGainKind? _rgKind(ReplayGainKindDto? kind) => switch (kind) {
    ReplayGainKindDto.rg => ReplayGainKind.rg,
    ReplayGainKindDto.r128 => ReplayGainKind.r128,
    null => null,
  };
}
