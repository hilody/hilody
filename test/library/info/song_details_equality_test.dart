import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/domain/browse/menu_targets.dart';
import 'package:kanaru/src/library/domain/info/song_details.dart';
import 'package:kanaru/src/media/domain/library_keys.dart';
import 'package:kanaru/src/media/domain/remote_track_info.dart';
import 'package:kanaru/src/media/domain/track_id.dart';

SongDetails make({
  List<ArtistRef>? artists,
  int playCount = 0,
  String? artistText,
  RemoteTrackInfo? remote,
}) => SongDetails(
  id: const TrackId(1),
  title: 'T',
  status: SongFileStatus.present,
  addedAt: 10,
  folder: const FolderRef(
    sourceId: 1,
    sourceUid: 's',
    folderKey: '',
    name: 'M',
    songCount: 0,
  ),
  artists: artists ?? [ArtistRef(ArtistKey('a'), 'A')],
  playCount: playCount,
  artistText: artistText,
  remote: remote,
);

void main() {
  test('equal values with separate artist lists are equal', () {
    final a = make(), b = make();
    expect(identical(a.artists, b.artists), isFalse);
    expect(a, b);
    expect(a.hashCode, b.hashCode);
  });

  test('a different artist, order or count differs', () {
    final x = ArtistRef(ArtistKey('x'), 'X'),
        y = ArtistRef(ArtistKey('y'), 'Y');
    expect(make(artists: [x, y]), isNot(make(artists: [y, x])));
    expect(make(artists: [x]), isNot(make(artists: [x, y])));
    expect(make(artists: [x]), isNot(make(artists: [y])));
  });

  test('the artist text changes equality and the hash', () {
    final a = make(artistText: 'The Weeknd'), b = make(artistText: 'Drake');
    expect(a, isNot(b));
    expect(a, isNot(make()));
    expect(a, make(artistText: 'The Weeknd'));
    expect(a.hashCode, make(artistText: 'The Weeknd').hashCode);
  });

  test('the origin of an online song changes equality and the hash', () {
    RemoteTrackInfo from({String? account, String? webUrl}) => RemoteTrackInfo(
      sourceId: 1,
      installId: 'inst',
      locator: 'l',
      account: account,
      webUrl: webUrl,
    );
    final a = make(remote: from(webUrl: 'https://a.example/x'));
    expect(a, make(remote: from(webUrl: 'https://a.example/x')));
    expect(
      a.hashCode,
      make(remote: from(webUrl: 'https://a.example/x')).hashCode,
    );
    expect(a, isNot(make()));
    expect(a, isNot(make(remote: from(webUrl: 'https://b.example/x'))));
    expect(
      a,
      isNot(
        make(
          remote: from(account: 'install:5', webUrl: 'https://a.example/x'),
        ),
      ),
    );
  });

  test('a scalar field changes equality', () {
    expect(make(playCount: 1), isNot(make()));
  });
}
