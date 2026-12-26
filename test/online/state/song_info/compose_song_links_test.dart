import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/state/menus/online_song_entry.dart';
import 'package:hilody/src/media/domain/remote_sources.dart';
import 'package:hilody/src/media/domain/remote_track_info.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/data/lookup/link_rule_inputs.dart';
import 'package:hilody/src/online/data/tracks/card_refs.dart';
import 'package:hilody/src/online/data/tracks/card_refs_watch.dart';
import 'package:hilody/src/online/state/song_info/compose_song_links.dart';

const _rule = LinkRule(
  manifestHosts: {'*.audius.co', 'cdn.example.com'},
  configValues: ['sk-123'],
);
const _good = 'https://music.audius.co/the-weeknd/blinding-lights';

OnlineSongKey song({
  String? webUrl = _good,
  String? artist = 'The Weeknd & Daft Punk',
  String? album = 'Starboy',
}) => OnlineSongKey(
  id: const TrackId(7),
  remote: RemoteTrackInfo(
    sourceId: 1,
    installId: 'inst',
    locator: 'l',
    webUrl: webUrl,
  ),
  artistText: artist,
  albumName: album,
);

const _refs = CardRefs(
  artists: [
    RefEntry(id: 'a1', name: 'The Weeknd'),
    RefEntry(id: 'a2', name: 'Daft Punk'),
  ],
  album: RefEntry(id: 'al1', name: 'Starboy'),
);

OnlineSongLinks compose({
  OnlineSongKey? key,
  TrackSourceState state = TrackSourceState.available,
  bool artistPage = true,
  bool albumPage = true,
  CardRefs refs = _refs,
  LinkRule? rule = _rule,
  EditedArtists? edited,
}) => composeSongLinks(
  edited: edited,
  song: key ?? song(),
  state: state,
  hasArtistPage: artistPage,
  hasAlbumPage: albumPage,
  refs: refs,
  liveRule: rule,
  artistLocation: (i, id) => '/a/$i/$id',
  albumLocation: (i, id) => '/b/$i/$id',
);

List<String?> places(OnlineSongLinks l) => [
  for (final p in l.artists) p.place?.location,
];

void main() {
  test('an edited credit keeps the plugin links of its artists', () {
    OnlineSongLinks of(
      String text,
      List<String> shows, {
      List<String>? original = const ['The Weeknd', 'Daft Punk'],
      CardRefs refs = _refs,
    }) => compose(
      key: song(artist: text),
      refs: refs,
      edited: (shows: shows, original: original),
    );

    // A name holding a comma is one stored name, not two.
    expect(places(of('Weeknd, The, Daft Punk', ['Weeknd, The', 'Daft Punk'])), [
      '/a/inst/a1',
      null,
      '/a/inst/a2',
    ]);
    expect(places(of('Daft Punk', ['Daft Punk'])), ['/a/inst/a2']);
    expect(places(of('Someone', ['Someone'])), [null]);
    // The first artist of the plugin has no id: the second keeps its own.
    const one = CardRefs(
      artists: [RefEntry(id: 'a2', name: 'Daft Punk')],
    );
    expect(places(of('TW & DP', ['TW', 'DP'], refs: one)), [
      null,
      null,
      '/a/inst/a2',
    ]);
    // Originals never recorded: only the artists with ids are known.
    expect(places(of('TW & DP', ['TW', 'DP'], original: null)), [
      '/a/inst/a1',
      null,
      '/a/inst/a2',
    ]);
  });

  test('an edited album name keeps the plugin album link', () {
    final l = compose(key: song(album: 'My album'));
    expect(
      (l.album!.name, l.album!.place!.location),
      ('My album', '/b/inst/al1'),
    );
  });

  group('pages', () {
    test('an available source with the pages links artists and album', () {
      final l = compose();
      expect(places(l), ['/a/inst/a1', null, '/a/inst/a2']);
      expect(
        [for (final p in l.artists) p.text].join(),
        'The Weeknd & Daft Punk',
      );
      expect(l.artists.first.place!.name, 'The Weeknd');
      expect(
        l.album,
        const OnlineAlbum(
          'Starboy',
          place: OnlinePlace(location: '/b/inst/al1', name: 'Starboy'),
        ),
      );
    });

    test('removed or locked: names only, the album keeps its name', () {
      for (final s in [TrackSourceState.removed, TrackSourceState.locked]) {
        final l = compose(state: s);
        expect(places(l), [null]);
        expect(l.artists.single.text, 'The Weeknd & Daft Punk');
        expect(l.album, const OnlineAlbum('Starboy'));
      }
    });

    test('a plugin without that page links nothing of it', () {
      expect(places(compose(artistPage: false)), [null]);
      expect(compose(artistPage: false).album!.place, isNotNull);
      expect(compose(albumPage: false).album, const OnlineAlbum('Starboy'));
      expect(places(compose(albumPage: false)), [
        '/a/inst/a1',
        null,
        '/a/inst/a2',
      ]);
    });

    test('an old row without ids is plain text', () {
      final l = compose(refs: CardRefs.empty);
      expect(places(l), [null]);
      expect(l.album, const OnlineAlbum('Starboy'));
    });

    test('no album name, no artist text', () {
      final l = compose(key: song(album: null, artist: null));
      expect(l.album, isNull);
      expect(l.artists, isEmpty);
      expect(compose(key: song(album: '')).album, isNull);
    });

    test('the album place needs the album ref, not just the name', () {
      final refs = CardRefs(artists: _refs.artists);
      expect(compose(refs: refs).album!.place, isNull);
    });
  });

  group('web link', () {
    test('a live source shows a link that passes its hosts and settings', () {
      expect(compose().webLink, _good);
      expect(compose(state: TrackSourceState.locked).webLink, _good);
    });

    test('a live source without its rule inputs shows none', () {
      expect(compose(rule: null).webLink, isNull);
    });

    test('refused: http, port, fragment, secret parameter, a setting', () {
      for (final url in [
        'http://music.audius.co/x',
        'https://music.audius.co:8443/x',
        'https://music.audius.co/x#top',
        'https://music.audius.co/x?token=abc',
        'https://user:pw@music.audius.co/x',
        'https://localhost/x',
        'https://10.0.0.1/x',
      ]) {
        expect(
          compose(key: song(webUrl: url)).webLink,
          isNull,
          reason: url,
        );
        expect(
          compose(
            key: song(webUrl: url),
            state: TrackSourceState.removed,
          ).webLink,
          isNull,
          reason: 'removed: $url',
        );
      }
      expect(compose(key: song(webUrl: null)).webLink, isNull);
    });

    test(
      'a setting value inside refuses the link while the source is live',
      () {
        for (final url in [
          'https://music.audius.co/x?q=sk-123',
          'https://music.audius.co/sk-123/x',
        ]) {
          expect(
            compose(key: song(webUrl: url)).webLink,
            isNull,
            reason: url,
          );
          expect(
            compose(
              key: song(webUrl: url),
              state: TrackSourceState.locked,
            ).webLink,
            isNull,
            reason: 'locked: $url',
          );
          // A removed plugin's settings are not read: the link passed the rule
          // with them when it was stored.
          expect(
            compose(
              key: song(webUrl: url),
              state: TrackSourceState.removed,
            ).webLink,
            url,
          );
        }
      },
    );

    test('a removed source judges the link by its own host', () {
      final l = compose(state: TrackSourceState.removed, rule: null);
      expect(l.webLink, _good);
      // Settings of another package are not known to it and not asked.
      expect(
        compose(
          state: TrackSourceState.removed,
          rule: const LinkRule(
            manifestHosts: {'evil.example'},
            configValues: ['the-weeknd'],
          ),
        ).webLink,
        _good,
      );
    });

    test('a removed source with a link of no usable host shows none', () {
      expect(songWebLink('not a link', live: false, liveRule: null), isNull);
      expect(songWebLink('https:///x', live: false, liveRule: null), isNull);
    });

    test('a removed source shows a link only under a public host name', () {
      for (final url in [
        'https://0x7f.1/a',
        'https://2130706433/a',
        'https://127.1/a',
        'https://1.1/a',
        'https://127.0.0.1/a',
        'https://[::1]/a',
        'https://localhost/a',
        'https://nas/a',
        'https://printer.local/a',
      ]) {
        expect(
          songWebLink(url, live: false, liveRule: null),
          isNull,
          reason: url,
        );
      }
      expect(songWebLink(_good, live: false, liveRule: null), _good);
    });
  });
}
