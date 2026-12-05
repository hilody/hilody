import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/media/domain/remote_covers.dart';
import 'package:kanaru/src/media/domain/remote_track_info.dart';
import 'package:kanaru/src/playback/state/media_session_remote_art.dart';

import '../../support/fake_remote_covers.dart';

RemoteTrackInfo _remote(String locator) =>
    RemoteTrackInfo(sourceId: 1, installId: 'inst', locator: locator);

RemoteCoverFiles _files(String name) => RemoteCoverFiles(
  thumbPath: '/cache/online-covers/g/$name.thumb.jpg',
  fullPath: '/cache/online-covers/g/$name.full.jpg',
);

void main() {
  late FakeRemoteCovers covers;
  late List<(int, Uri)> arts;
  late RemoteArtTracker tracker;

  setUp(() {
    covers = FakeRemoteCovers();
    arts = [];
    tracker = RemoteArtTracker(
      loadOf: (remote) => covers.load(remoteCoverOfTrack(remote), urgent: true),
      onArt: (entry, uri) => arts.add((entry, uri)),
    );
  });
  tearDown(() async {
    tracker.clear();
    await covers.close();
  });

  test(
    'art is the file address of the full image, asked for urgently',
    () async {
      tracker.track(1, _remote('a'));
      expect(covers.loads.single.urgent, isTrue);
      covers.loads.single.complete(_files('a'));
      await pumpEventQueue();
      expect(arts, hasLength(1));
      expect(arts.single.$1, 1);
      expect(arts.single.$2.scheme, 'file');
      expect(arts.single.$2.toFilePath(), _files('a').fullPath);
    },
  );

  test('entry A files never reach entry B', () async {
    tracker.track(1, _remote('a'));
    // A answers at the moment B takes over, before A's waiter ran.
    covers.loads[0].complete(_files('a'));
    tracker.track(2, _remote('b'));
    await pumpEventQueue();
    expect(arts, isEmpty);
    covers.loads[1].complete(_files('b'));
    await pumpEventQueue();
    expect(arts.map((a) => a.$1), [2]);
    expect(arts.single.$2.toFilePath(), _files('b').fullPath);
  });

  test('the new load is taken before the old one is released', () {
    tracker.track(1, _remote('a'));
    tracker.track(2, _remote('b'));
    expect(covers.events, ['load 1', 'load 2', 'release 1']);
  });

  test('asking again for the entry it follows starts no second load', () {
    tracker.track(1, _remote('a'));
    tracker.track(1, _remote('a'));
    expect(covers.loads, hasLength(1));
  });

  test('asking again for the entry it follows hands the art over again', () async {
    tracker.track(1, _remote('a'));
    covers.loads.single.complete(_files('a'));
    await pumpEventQueue();
    tracker.track(1, _remote('a'));
    await pumpEventQueue();
    expect(arts.map((a) => a.$1), [1, 1]);
    expect(covers.loads, hasLength(1));
  });

  test('clear releases the load and drops a late answer', () async {
    tracker.track(1, _remote('a'));
    tracker.clear();
    expect(covers.events, ['load 1', 'release 1']);
    covers.loads.single.complete(_files('a'));
    await pumpEventQueue();
    expect(arts, isEmpty);
    tracker.clear();
    expect(covers.released, 1, reason: 'clear is idempotent');
  });

  test('a temporary miss asks once more while the entry is current', () async {
    tracker.track(1, _remote('a'));
    covers.loads[0].complete(
      RemoteCoverNone(
        retryAt: DateTime.now().add(const Duration(milliseconds: 30)),
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(covers.loads, hasLength(2));
    expect(covers.events, ['load 1', 'load 2', 'release 1']);
    // A second temporary miss is not retried again.
    covers.loads[1].complete(
      RemoteCoverNone(
        retryAt: DateTime.now().add(const Duration(milliseconds: 30)),
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(covers.loads, hasLength(2));
    expect(arts, isEmpty);
  });

  test('a retry does not run after the entry changed or was cleared', () async {
    tracker.track(1, _remote('a'));
    covers.loads[0].complete(
      RemoteCoverNone(
        retryAt: DateTime.now().add(const Duration(milliseconds: 30)),
      ),
    );
    await pumpEventQueue();
    tracker.clear();
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(covers.loads, hasLength(1));
  });

  test('a definite miss shows no art and asks no more', () async {
    tracker.track(1, _remote('a'));
    covers.loads[0].complete(const RemoteCoverNone());
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(arts, isEmpty);
    expect(covers.loads, hasLength(1));
  });

  test('a load that throws leaves nothing held and no art', () {
    final broken = RemoteArtTracker(
      loadOf: (_) => throw StateError('closed'),
      onArt: (e, u) => arts.add((e, u)),
    );
    broken.track(1, _remote('a'));
    broken.clear();
    expect(arts, isEmpty);
  });
}
