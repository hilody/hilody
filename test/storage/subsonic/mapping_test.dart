import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/storage/data/subsonic/browse/subsonic_library_browse.dart';
import 'package:hilody/src/storage/data/subsonic/subsonic_fingerprint.dart';
import 'package:hilody/src/storage/data/subsonic/subsonic_mapping.dart';
import 'package:hilody/src/storage/data/subsonic/subsonic_provider.dart';

import 'server.dart';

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

  group('replayGain', () {
    test(
      'reads full OpenSubsonic replayGain and ignores baseGain/fallbackGain',
      () {
        final parsed = SubsonicSong.fromJson({
          'id': 's1',
          'title': 'Song',
          'replayGain': {
            'trackGain': -7.214,
            'trackPeak': 0.988542,
            'albumGain': -6.834,
            'albumPeak': 0.991234,
            'baseGain': 0.0,
            'fallbackGain': -3.0,
          },
        }, detail: true);
        expect(parsed.rgTrackGain, -7.21);
        expect(parsed.rgTrackPeak, 0.988542);
        expect(parsed.rgAlbumGain, -6.83);
        expect(parsed.rgAlbumPeak, 0.991234);
      },
    );

    test('handles absent, null, empty, and non-map replayGain', () {
      for (final raw in [
        <String, dynamic>{'id': 's1', 'title': 'Old server'},
        <String, dynamic>{'id': 's2', 'title': 'Null', 'replayGain': null},
        <String, dynamic>{'id': 's3', 'title': 'Empty', 'replayGain': {}},
        <String, dynamic>{'id': 's4', 'title': 'List', 'replayGain': []},
        <String, dynamic>{'id': 's5', 'title': 'Str', 'replayGain': 'bad'},
      ]) {
        final parsed = SubsonicSong.fromJson(raw, detail: true);
        expect(parsed.rgTrackGain, isNull, reason: parsed.locator);
        expect(parsed.rgTrackPeak, isNull, reason: parsed.locator);
        expect(parsed.rgAlbumGain, isNull, reason: parsed.locator);
        expect(parsed.rgAlbumPeak, isNull, reason: parsed.locator);
      }
    });

    test(
      'drops invalid types and out-of-range fields without dropping the song',
      () {
        final parsed = SubsonicSong.fromJson({
          'id': 's1',
          'title': 'Mixed',
          'replayGain': {
            'trackGain': '-7.21',
            'trackPeak': 0,
            'albumGain': -6.8,
            'albumPeak': 10.01,
          },
        }, detail: true);
        expect(parsed.title, 'Mixed');
        expect(parsed.rgTrackGain, isNull);
        expect(parsed.rgTrackPeak, isNull);
        expect(parsed.rgAlbumGain, -6.8);
        expect(parsed.rgAlbumPeak, isNull);

        final extreme = SubsonicSong.fromJson({
          'id': 's2',
          'title': 'Extreme',
          'replayGain': {
            'trackGain': 64.01,
            'albumGain': -64.01,
            'trackPeak': -0.2,
            'albumPeak': true,
          },
        }, detail: true);
        expect(extreme.rgTrackGain, isNull);
        expect(extreme.rgAlbumGain, isNull);
        expect(extreme.rgTrackPeak, isNull);
        expect(extreme.rgAlbumPeak, isNull);
      },
    );

    test('preserves zero gain and track-only replayGain', () {
      final zero = SubsonicSong.fromJson({
        'id': 's1',
        'title': 'Zero',
        'replayGain': {'trackGain': 0, 'albumGain': -0.004},
      }, detail: true);
      expect(zero.rgTrackGain, 0.0);
      expect(zero.rgTrackGain!.isNegative, isFalse);
      expect(zero.rgAlbumGain, 0.0);
      expect(zero.rgAlbumGain!.isNegative, isFalse);
      expect(zero.rgTrackPeak, isNull);

      final trackOnly = SubsonicSong.fromJson({
        'id': 's2',
        'title': 'Track only',
        'replayGain': {'trackGain': -5.4},
      }, detail: true);
      expect(trackOnly.rgTrackGain, -5.4);
      expect(trackOnly.rgAlbumGain, isNull);
      expect(trackOnly.rgTrackPeak, isNull);
      expect(trackOnly.rgAlbumPeak, isNull);
    });

    test('treats placeholder zero replayGain as absent while keeping real 0 dB with peak', () {
      for (final rg in [
        {'trackGain': 0},
        {'trackGain': 0, 'albumGain': 0},
        {'trackGain': 0, 'albumGain': 0, 'trackPeak': 0, 'albumPeak': 0},
        {'trackGain': 0, 'albumGain': 0, 'trackPeak': 1, 'albumPeak': 1},
        {'trackGain': 0.0, 'trackPeak': 1.0},
      ]) {
        final parsed = SubsonicSong.fromJson({
          'id': 's-zero',
          'title': 'Untagged',
          'replayGain': rg,
        }, detail: true);
        expect(parsed.rgTrackGain, isNull, reason: '$rg');
        expect(parsed.rgTrackPeak, isNull, reason: '$rg');
        expect(parsed.rgAlbumGain, isNull, reason: '$rg');
        expect(parsed.rgAlbumPeak, isNull, reason: '$rg');
      }

      final realZero = SubsonicSong.fromJson({
        'id': 's-real-zero',
        'title': 'Real Zero',
        'replayGain': {'trackGain': 0, 'trackPeak': 0.98},
      }, detail: true);
      expect(realZero.rgTrackGain, 0.0);
      expect(realZero.rgTrackGain!.isNegative, isFalse);
      expect(realZero.rgTrackPeak, 0.98);
      expect(realZero.rgAlbumGain, isNull);
      expect(realZero.rgAlbumPeak, isNull);
    });

    test('keeps fingerprint unchanged for valid replayGain and isolates non-finite values', () async {
      final validRaw = fixture('navidrome', 'getAlbum')
        ..['replayGain'] = {
          'trackGain': -7.21,
          'trackPeak': 0.988542,
          'albumGain': -6.83,
          'albumPeak': 0.991234,
        };
      final expectedValidHash = subsonicFingerprint(validRaw);
      expect(expectedValidHash, isNotNull);
      final validSong = SubsonicSong.fromJson(validRaw);
      expect(validSong.revision, expectedValidHash);
      expect(validSong.revision, subsonicFingerprint(validRaw, detail: true));

      final badRg = jsonDecode(
        '{"trackPeak":1e999,"albumGain":-6.8}',
      ) as Map<String, dynamic>;
      expect(badRg['trackPeak'], double.infinity);

      final detailRaw = <String, dynamic>{
        'id': 's-inf-detail',
        'title': 'Infinite Detail',
        'replayGain': badRg,
      };
      final detailParsed = SubsonicSong.fromJson(detailRaw, detail: true);
      expect(detailParsed.revision, isNotNull);
      expect(detailParsed.rgTrackPeak, isNull);
      expect(detailParsed.rgAlbumGain, -6.8);

      final browseRaw = fixture('navidrome', 'getAlbum')
        ..['id'] = 's-inf-browse'
        ..['replayGain'] = badRg;
      final browseParsed = SubsonicSong.fromJson(browseRaw);
      expect(browseParsed.revision, isNotNull);
      expect(browseParsed.rgTrackPeak, isNull);
      expect(browseParsed.rgAlbumGain, -6.8);

      // Full browse page with one song carrying 1e999 trackPeak must still
      // return both songs and only drop the bad field on the first song.
      final secondRaw = fixture('navidrome', 'getAlbum')
        ..['id'] = 's-ok-2'
        ..['title'] = 'Healthy Track'
        ..['replayGain'] = {'trackGain': -5.5, 'trackPeak': 0.95};
      final firstTemplate = fixture('navidrome', 'getAlbum')
        ..['id'] = 's-inf-1'
        ..['title'] = 'Broken Peak'
        ..['replayGain'] = {'trackPeak': '__INF__', 'albumGain': -6.8};
      final rawBody = jsonEncode({
        'subsonic-response': {
          'status': 'ok',
          'album': {
            'id': 'al-1',
            'name': 'Album',
            'song': [firstTemplate, secondRaw],
          },
        },
      }).replaceFirst('"__INF__"', '1e999');

      final server = Server();
      await server.start((r) {
        r.response
          ..headers.set('content-type', 'application/json')
          ..write(rawBody);
      });
      final browse = SubsonicLibraryBrowse(
        SubsonicProvider(server.client),
        accountUid: 'sub-1',
      );
      final res = await browse.album('al-1', cancel: CancelToken());
      final album = switch (res) {
        Ok(:final value) => value,
        Err(:final error) => fail('Expected Ok, got $error'),
      };
      expect(album.songs, hasLength(2));
      expect(album.songs[0].locator, 's-inf-1');
      expect(album.songs[0].revision, isNotNull);
      expect(album.songs[0].serverTags!.rgTrackPeak, isNull);
      expect(album.songs[0].serverTags!.rgAlbumGain, -6.8);
      expect(album.songs[1].locator, 's-ok-2');
      expect(album.songs[1].serverTags!.rgTrackGain, -5.5);
      expect(album.songs[1].serverTags!.rgTrackPeak, 0.95);
    });
  });
}
