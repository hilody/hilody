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
/// [searching] while it is not known yet whether there is an [artist] picture.
typedef LyricPortrait = ({File? artist, TrackArt cover, bool searching});

/// The portrait for a song. The singer is the first of its artists. While the
/// artist's picture is looked for, [LyricPortrait.cover] is what shows.
final lyricPortraitProvider = Provider.autoDispose
    .family<LyricPortrait, TrackId>((ref, id) {
      final found = ref.watch(trackInfoProvider(id));
      final info = found.value;
      final key = info == null ? null : _singerKey(info);
      final picture = key == null
          ? null
          : ref.watch(
              customCoverFileProvider((
                kind: CustomCoverKind.artist,
                itemKey: ArtistKey(key).encode(),
              )),
            );
      final asked = picture ?? found;
      return (
        artist: picture?.value,
        cover: TrackArt.ofOrNone(info),
        searching: !asked.hasValue && !asked.hasError,
      );
    });

/// The luminance, 0 to 255, under which 4 % and 96 % of a picture lie, and in
/// [mid] where two colours part it: the middle one, see [_cut].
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
    return (low: at(.04), mid: _cut(light), high: at(.96));
  } on Object catch (e) {
    _log.fine('the tones of a portrait were not read: ${e.runtimeType}');
    return null;
  } finally {
    image?.dispose();
    codec?.dispose();
  }
}

/// The level of [light], sorted, above which a two tone picture is light. The
/// middle pixel, unless it is one of a large flat area or leaves one side next
/// to nothing: then the level that best parts the dark from the light (Otsu).
/// A picture of one level is all light, never a black square.
double _cut(List<double> light) {
  // Without its ends, which a few specks of noise would set.
  final spread =
      light[(light.length * .96).floor()] - light[(light.length * .04).floor()];
  if (spread < 8) return light.first - 8;
  final middle = light[light.length ~/ 2];
  final flat = light.where((v) => (v - middle).abs() <= 4).length;
  final above = light.where((v) => v > middle).length;
  if (flat < light.length * .2 && above > light.length * .15) return middle;
  final total = light.fold(0.0, (sum, v) => sum + v);
  var below = 0.0;
  var best = 0.0;
  var cut = middle;
  for (var i = 0; i < light.length - 1; i++) {
    below += light[i];
    if (light[i] == light[i + 1]) continue;
    final n = i + 1;
    final apart = below / n - (total - below) / (light.length - n);
    final between = n * (light.length - n) * apart * apart;
    if (between > best) {
      best = between;
      // A hair above the darker side, which rounding must not light.
      cut = light[i] + .5;
    }
  }
  return cut;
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
