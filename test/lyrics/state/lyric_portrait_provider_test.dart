import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/state/custom_cover_providers.dart';
import 'package:hilody/src/lyrics/state/lyric_portrait_provider.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody/src/playback/state/track_info_providers.dart';

const _id = TrackId(1);
const _cover = 'aaaaaaaaaaaaaaaa';

TrackInfo _info({String? artist, List<String> artists = const []}) => TrackInfo(
  id: _id,
  title: 'Song',
  status: TrackAvailability.present,
  relPath: 'song.flac',
  artist: artist,
  artists: artists,
  coverKey: _cover,
);

/// The portrait of [info] when the user chose a picture for [pictured] only,
/// read once [files] has answered.
Future<LyricPortrait> _portrait(
  TrackInfo info, {
  String? pictured,
  Stream<File?>? files,
}) async {
  final picture = File('artist.jpg');
  final container = ProviderContainer(
    overrides: [
      trackInfoProvider.overrideWith((ref, id) => Stream.value(info)),
      customCoverFileProvider.overrideWith(
        (ref, item) =>
            files ??
            Stream.value(
              pictured != null &&
                      item ==
                          (
                            kind: CustomCoverKind.artist,
                            itemKey: ArtistKey(pictured).encode(),
                          )
                  ? picture
                  : null,
            ),
      ),
    ],
  );
  addTearDown(container.dispose);
  final sub = container.listen(lyricPortraitProvider(_id), (_, _) {});
  await pumpEventQueue();
  return sub.read();
}

void main() {
  test('the picture chosen for the first artist', () async {
    final shown = await _portrait(
      _info(artist: 'Adele, Sia', artists: ['Adele', 'Sia']),
      pictured: 'adele',
    );
    expect(shown.artist?.path, 'artist.jpg');
  });

  test('the first artist of a text that names several', () async {
    final shown = await _portrait(
      _info(artist: 'Adele feat. Sia'),
      pictured: 'adele',
    );
    expect(shown.artist?.path, 'artist.jpg');
  });

  test('without a picture of that artist, the cover of the song', () async {
    final shown = await _portrait(
      _info(artists: ['Adele', 'Sia']),
      pictured: 'sia',
    );
    expect(shown.artist, isNull);
    expect(shown.cover.coverKey, _cover);
  });

  test('the cover of the song while the picture is looked for', () async {
    final files = StreamController<File?>();
    addTearDown(files.close);
    final shown = await _portrait(_info(artist: 'Adele'), files: files.stream);
    expect(shown.artist, isNull);
    expect(shown.cover.coverKey, _cover);
  });
}
