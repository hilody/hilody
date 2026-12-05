import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/media/domain/remote_covers.dart';
import 'package:kanaru/src/media/domain/remote_track_info.dart';
import 'package:kanaru/src/media/domain/track_art.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/media/domain/track_info.dart';

const _remote = RemoteTrackInfo(
  sourceId: 3,
  installId: 'inst',
  locator: 'yt-1',
  coverUrl: 'https://img.example/1.jpg',
);

TrackInfo _info({String? coverKey, RemoteTrackInfo? remote}) => TrackInfo(
  id: const TrackId(1),
  title: 'Shape of You',
  status: remote == null ? TrackAvailability.present : TrackAvailability.remote,
  relPath: 'a.flac',
  coverKey: coverKey,
  remote: remote,
);

void main() {
  test('of a plugin row keeps its remote ref and seed', () {
    final art = TrackArt.of(_info(remote: _remote));
    expect(art.coverKey, isNull);
    expect(art.remote, remoteCoverOfTrack(_remote));
    expect(art.seed, 'Shape of You');
  });

  test('of a local row has no remote', () {
    final art = TrackArt.of(_info(coverKey: 'k'));
    expect(art.coverKey, 'k');
    expect(art.remote, isNull);
  });

  test('withCoverKey keeps the remote ref; null drops only the local key', () {
    final art = TrackArt.of(_info(coverKey: 'k', remote: _remote));
    expect(art.withCoverKey('other').remote, art.remote);
    expect(art.withCoverKey('other').coverKey, 'other');
    expect(art.withCoverKey(null).coverKey, isNull);
    expect(art.withCoverKey(null).remote, art.remote);
    expect(art.withSeed('s').remote, art.remote);
  });

  test('value equality covers key, seed and ref', () {
    final a = TrackArt.of(_info(remote: _remote));
    expect(a, TrackArt.of(_info(remote: _remote)));
    expect(a == a.withCoverKey('k'), isFalse);
    expect(a == a.withSeed('x'), isFalse);
    expect(a == TrackArt.of(_info()), isFalse);
    expect(TrackArt.ofOrNone(null), TrackArt.none);
  });
}
