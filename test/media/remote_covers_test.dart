import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/media/domain/remote_covers.dart';
import 'package:kanaru/src/media/domain/remote_track_info.dart';

void main() {
  test('a remote track maps to a track cover ref with its link', () {
    const info = RemoteTrackInfo(
      sourceId: 3,
      installId: 'install-a',
      locator: 'song-9',
      coverUrl: 'https://cdn.example.test/a.jpg',
      account: 'install:7',
    );
    final ref = remoteCoverOfTrack(info);
    expect(ref.account, 'install:7');
    expect(ref.installId, 'install-a');
    expect(ref.kind, RemoteCoverKind.track);
    expect(ref.itemId, 'song-9');
    expect(ref.url, 'https://cdn.example.test/a.jpg');
  });

  test('printing a ref shows neither the ids nor the link', () {
    const ref = RemoteCoverRef(
      installId: 'secret-install',
      kind: RemoteCoverKind.album,
      itemId: 'secret-item',
      url: 'https://secret.example.test/x',
    );
    expect(ref.toString(), isNot(contains('secret')));
  });

  test('refs are equal by value and the item key ignores the link', () {
    const a = RemoteCoverRef(
      installId: 'i',
      kind: RemoteCoverKind.track,
      itemId: 'x',
      url: 'https://a.example.test/1',
    );
    const b = RemoteCoverRef(
      installId: 'i',
      kind: RemoteCoverKind.track,
      itemId: 'x',
      url: 'https://a.example.test/2',
    );
    expect(a == b, isFalse);
    expect(remoteCoverItemKey(a), remoteCoverItemKey(b));
  });

  test('the account is part of the ref but not of the item key', () {
    const card = RemoteCoverRef(
      installId: 'i',
      kind: RemoteCoverKind.track,
      itemId: 'x',
    );
    const song = RemoteCoverRef(
      installId: 'i',
      kind: RemoteCoverKind.track,
      itemId: 'x',
      account: 'install:1',
    );
    expect(card == song, isFalse);
    expect(card.hashCode == song.hashCode, isFalse);
    expect(remoteCoverItemKey(card), remoteCoverItemKey(song));
  });

  test('the item key tells kinds apart and cannot be forged by joining', () {
    String key(String install, RemoteCoverKind kind, String item) =>
        remoteCoverItemKey(
          RemoteCoverRef(installId: install, kind: kind, itemId: item),
        );
    expect(
      key('a|track|b', RemoteCoverKind.track, 'c'),
      isNot(key('a', RemoteCoverKind.track, 'b|track|c')),
    );
    expect(
      key('a', RemoteCoverKind.track, 'b'),
      isNot(key('a', RemoteCoverKind.album, 'b')),
    );
    expect(
      key('a', RemoteCoverKind.track, 'b'),
      matches(RegExp(r'^[0-9a-f]{64}$')),
    );
  });

  test('NoRemoteCovers answers none, has no changes and no group', () async {
    const covers = NoRemoteCovers();
    final load = covers.load(
      const RemoteCoverRef(
        installId: 'i',
        kind: RemoteCoverKind.track,
        itemId: 'x',
        url: 'https://a.example.test/1',
      ),
    );
    expect(await load.result, isA<RemoteCoverNone>());
    load.release();
    load.release();
    expect(await covers.changes.isEmpty, isTrue);
    expect(covers.groupOf('i'), '');
  });

  test('files are equal by paths and cover key; printing shows no key', () {
    const a = RemoteCoverFiles(
      thumbPath: 't',
      fullPath: 'f',
      coverKey: 'ab/0123456789abcdef0123456789abcdef',
    );
    const same = RemoteCoverFiles(
      thumbPath: 't',
      fullPath: 'f',
      coverKey: 'ab/0123456789abcdef0123456789abcdef',
    );
    const other = RemoteCoverFiles(
      thumbPath: 't',
      fullPath: 'f',
      coverKey: 'cd/0123456789abcdef0123456789abcdef',
    );
    const unknown = RemoteCoverFiles(thumbPath: 't', fullPath: 'f');
    expect(a, same);
    expect(a.hashCode, same.hashCode);
    expect(a, isNot(other));
    expect(a, isNot(unknown));
    expect(a.toString(), isNot(contains('ab/')));
  });
}
