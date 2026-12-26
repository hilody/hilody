import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../library/domain/scan/artist_split.dart';
import '../../library/state/custom_cover_providers.dart';
import '../../media/domain/library_keys.dart';
import '../../media/domain/track_art.dart';
import '../../media/domain/track_id.dart';
import '../../media/domain/track_info.dart';
import '../../playback/state/track_info_providers.dart';

/// The picture of who sings a song: [artist], the one the user chose for that
/// artist, else [cover], the art of the song itself. Never another album's
/// cover: it would pass for this song's.
typedef LyricPortrait = ({File? artist, TrackArt cover});

/// The portrait for a song. The singer is the first of its artists. While the
/// artist's picture is looked for, [LyricPortrait.cover] is what shows.
final lyricPortraitProvider = Provider.autoDispose
    .family<LyricPortrait, TrackId>((ref, id) {
      final info = ref.watch(trackInfoProvider(id)).value;
      final key = info == null ? null : _singerKey(info);
      final artist = key == null
          ? null
          : ref
                .watch(
                  customCoverFileProvider((
                    kind: CustomCoverKind.artist,
                    itemKey: ArtistKey(key).encode(),
                  )),
                )
                .value;
      return (artist: artist, cover: TrackArt.ofOrNone(info));
    });

/// The artist key of the first artist of [info]; null without one.
String? _singerKey(TrackInfo info) {
  if (info.artists.isNotEmpty) {
    final key = groupKey(info.artists.first);
    return key.isEmpty ? null : key;
  }
  // No list of artists: the text may still name several.
  return artistsForRow([?info.artist]).firstOrNull?.key;
}
