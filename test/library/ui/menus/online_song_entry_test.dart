import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/state/menus/online_song_entry.dart';
import 'package:hilody/src/media/domain/remote_track_info.dart';
import 'package:hilody/src/media/domain/track_id.dart';

const _song = OnlineSongKey(
  id: TrackId(3),
  remote: RemoteTrackInfo(
    sourceId: 1,
    installId: 'inst',
    locator: 'l',
    webUrl: 'https://music.audius.co/x',
  ),
  artistText: 'The Weeknd & Daft Punk',
  albumName: 'Starboy',
);

final _linked = OnlineSongLinks(
  artists: const [
    OnlineTextPiece(
      'The Weeknd',
      place: OnlinePlace(location: '/a', name: 'The Weeknd'),
    ),
    OnlineTextPiece(' & Daft Punk'),
  ],
  album: const OnlineAlbum('Starboy'),
  webLink: 'https://music.audius.co/x',
);

class _Entry implements OnlineSongEntry {
  _Entry(this.provider);

  final Provider<OnlineSongLinks> provider;

  @override
  ProviderListenable<OnlineSongLinks> linksOf(OnlineSongKey song) => provider;

  @override
  Future<OnlineSongLinks> readLinks(
    ProviderContainer container,
    OnlineSongKey song,
  ) async => container.read(provider);
}

void main() {
  test('without a port the texts are plain and there is no link', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final links = container.read(onlineSongLinksProvider(_song));
    expect([for (final p in links.artists) p.text], ['The Weeknd & Daft Punk']);
    expect(links.artists.single.place, isNull);
    expect(links.album, const OnlineAlbum('Starboy'));
    expect(links.webLink, isNull);
  });

  test('plain facts of a song without texts are empty', () {
    final links = OnlineSongLinks.plain(
      const OnlineSongKey(
        id: TrackId(3),
        remote: RemoteTrackInfo(sourceId: 1, installId: 'i', locator: 'l'),
      ),
    );
    expect(links.artists, isEmpty);
    expect(links.album, isNull);
  });

  test('the port is watched: a change in it reaches the listener', () async {
    final facts = NotifierProvider<_Facts, OnlineSongLinks>(_Facts.new);
    final container = ProviderContainer(
      overrides: [
        onlineSongEntryProvider.overrideWithValue(
          _Entry(Provider((ref) => ref.watch(facts))),
        ),
      ],
    );
    addTearDown(container.dispose);
    final seen = <OnlineSongLinks>[];
    container.listen(
      onlineSongLinksProvider(_song),
      (_, n) => seen.add(n),
      fireImmediately: true,
    );
    expect(seen.single.webLink, isNull);
    container.read(facts.notifier).set(_linked);
    await container.pump();
    expect(seen.last, _linked);
    container.read(facts.notifier).set(const OnlineSongLinks());
    await container.pump();
    expect(seen.last, const OnlineSongLinks());
  });

  test('facts and keys compare by value', () {
    expect(_linked, isNot(const OnlineSongLinks()));
    expect(OnlineSongLinks.plain(_song), OnlineSongLinks.plain(_song));
    expect(_linked.hashCode, isNot(const OnlineSongLinks().hashCode));
    const other = OnlineSongKey(
      id: TrackId(3),
      remote: RemoteTrackInfo(
        sourceId: 1,
        installId: 'inst',
        locator: 'l',
        webUrl: 'https://music.audius.co/y',
      ),
      artistText: 'The Weeknd & Daft Punk',
      albumName: 'Starboy',
    );
    expect(_song, isNot(other));
    expect(_song.hashCode, isNot(other.hashCode));
    expect(_song, _song);
  });
}

class _Facts extends Notifier<OnlineSongLinks> {
  @override
  OnlineSongLinks build() => const OnlineSongLinks();

  void set(OnlineSongLinks v) => state = v;
}
