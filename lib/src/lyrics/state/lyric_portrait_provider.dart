import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

import '../../library/domain/scan/artist_split.dart';
import '../../library/state/custom_cover_providers.dart';
import '../../media/domain/cover_files.dart';
import '../../media/domain/library_keys.dart';
import '../../media/domain/remote_covers.dart';
import '../../media/domain/track_art.dart';
import '../../media/domain/track_id.dart';
import '../../media/domain/track_info.dart';
import '../../media/state/remote_covers_provider.dart';
import '../../platform/state/platform_providers.dart';
import '../../playback/state/track_info_providers.dart';

final _log = Logger('lyricPortrait');

/// The middle share of a cover a portrait is cut from.
const double portraitCoverCut = 0.6;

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

/// The luminance, 0 to 255, under which 4 %, 50 % and 96 % of a picture lie.
typedef PictureTones = ({double low, double mid, double high});

/// The tones of the picture at `path`; with `crop` of its middle only. Read
/// from a small decode and kept, so a picture is measured once.
final pictureTonesProvider = FutureProvider.autoDispose
    .family<PictureTones?, ({String path, bool crop})>((ref, key) async {
      final tones = await _tones(File(key.path), key.crop);
      // A picture not on disk yet is looked for again.
      if (tones != null) ref.keepAlive();
      return tones;
    });

/// The tones of the portrait of a song; null until they are known.
final portraitTonesProvider = FutureProvider.autoDispose
    .family<PictureTones?, TrackId>((ref, id) async {
      final portrait = ref.watch(lyricPortraitProvider(id));
      var path = portrait.artist?.path;
      final crop = path == null;
      final key = portrait.cover.coverKey;
      if (path == null && key != null && isCoverKey(key)) {
        path = p.join(
          ref.read(appPathsProvider).cacheDir.path,
          coverRelativePath(key, CoverSize.thumb),
        );
      } else if (path == null) {
        if (portrait.cover.remote case final remote?) {
          final result = await ref.watch(
            remoteCoverProvider((ref: remote, urgent: false)).future,
          );
          if (result is RemoteCoverFiles) path = result.thumbPath;
        }
      }
      if (path == null) return null;
      return ref.watch(pictureTonesProvider((path: path, crop: crop)).future);
    });

Future<PictureTones?> _tones(File file, bool crop) async {
  const side = 48;
  ui.Codec? codec;
  ui.Image? image;
  try {
    codec = await ui.instantiateImageCodec(
      await file.readAsBytes(),
      targetWidth: side,
      targetHeight: side,
    );
    image = (await codec.getNextFrame()).image;
    final data = await image.toByteData();
    if (data == null) return null;
    final from = crop ? (side * (1 - portraitCoverCut) / 2).round() : 0;
    final light = <double>[
      for (var y = from; y < side - from; y++)
        for (var x = from; x < side - from; x++)
          data.getUint8((y * side + x) * 4) * .3 +
              data.getUint8((y * side + x) * 4 + 1) * .59 +
              data.getUint8((y * side + x) * 4 + 2) * .11,
    ]..sort();
    double at(double share) => light[(light.length * share).floor()];
    return (low: at(.04), mid: at(.5), high: at(.96));
  } on Object catch (e) {
    _log.fine('the tones of a portrait were not read: ${e.runtimeType}');
    return null;
  } finally {
    image?.dispose();
    codec?.dispose();
  }
}

/// The artist key of the first artist of [info]; null without one.
String? _singerKey(TrackInfo info) {
  if (info.artists.isNotEmpty) {
    final key = groupKey(info.artists.first);
    return key.isEmpty ? null : key;
  }
  // No list of artists: the text may still name several.
  return artistsForRow([?info.artist]).firstOrNull?.key;
}
