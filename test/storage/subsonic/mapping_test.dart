import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/storage/data/subsonic/subsonic_mapping.dart';

Map<String, dynamic> fixture(String server, String endpoint) {
  final data =
      (jsonDecode(
            File('test/fixtures/subsonic/$server/$endpoint.json')
                .readAsStringSync(),
          ) as Map)['subsonic-response']
          as Map;
  return switch (endpoint) {
    'getAlbum' => ((data['album'] as Map)['song'] as List).first,
    'search3' => ((data['searchResult3'] as Map)['song'] as List).first,
    'getPlaylist' => ((data['playlist'] as Map)['entry'] as List).first,
    _ => data['song'],
  } as Map<String, dynamic>;
}

void main() {
  for (final server in ['navidrome', 'gonic']) {
    test('$server album and detail agree, search uses opaque id', () {
      final song = SubsonicSong.fromJson(
        fixture(server, 'getSong'),
        detail: true,
      );
      final album = SubsonicSong.fromJson(fixture(server, 'getAlbum'));
      expect(album.revision, isNotNull);
      expect(
        song.revision,
        server == 'gonic'
            ? '7b5c9e194c2139f135f20f82c8c1f3ff14368e41'
            : '97bd149bc696776d0e2356cd67e8b0ce8dce4262',
      );
      expect(song.revision, album.revision);
      expect(
        song.locator,
        server == 'gonic' ? 'tr-5000' : '3wb9tpUgeZGpZ2dQCTkiCD',
      );
      expect(song.title, server == 'gonic' ? 'Edited Title' : 'Song 0-0-4');
      expect(song.durationMs, 1000);
      expect(song.albumArtists, ['Ed Sheeran']);
      expect(
        SubsonicSong.fromJson(fixture(server, 'search3')).locator,
        server == 'gonic' ? 'tr-5' : '3X0gdmC6oE4uYO0kivIkdZ',
      );
    });
  }
  test('compact results have no revision, nested keys are canonical, paths are ignored', () {
    final raw = fixture('navidrome', 'getPlaylist')
      ..['replayGain'] = {'trackGain': 1, 'albumGain': 2};
    final rev = SubsonicSong.fromJson(raw).revision;
    expect(rev, isNotNull);
    raw
      ..['path'] = 'changed'
      ..['replayGain'] = {'albumGain': 2, 'trackGain': 1};
    expect(SubsonicSong.fromJson(raw).revision, rev);
    for (final field in [
      'title',
      'coverArt',
      'albumId',
      'musicBrainzId',
      'discNumber',
      'replayGain',
    ]) {
      expect(
        SubsonicSong.fromJson({...raw, field: 'changed'}).revision,
        isNot(rev),
      );
    }
    raw.remove('size');
    expect(SubsonicSong.fromJson(raw).revision, isNull);
  });

  test(
    'accepts integer JSON values for id, title, album, artist and coverArt',
    () {
      final parsed = SubsonicSong.fromJson({
        'id': 123,
        'title': 1989,
        'album': 21,
        'artist': 777,
        'coverArt': 456,
      }, detail: true);
      expect(parsed.locator, '123');
      expect(parsed.title, '1989');
      expect(parsed.album, '21');
      expect(parsed.artists, ['777']);
      expect(parsed.coverRef, '456');
    },
  );
}
