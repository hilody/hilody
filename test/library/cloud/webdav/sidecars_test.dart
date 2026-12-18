import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/data/cloud/webdav/webdav_sidecars.dart';
import 'package:hilody/src/storage/domain/cloud/remote_entry.dart';

void main() {
  test(
    'scope lyrics and artwork to their directory and skip oversized images',
    () {
      final index = WebDavSidecars();
      for (final name in [
        'Track.LRC',
        'cover.jpeg',
        'front.png',
        'track.jpg',
      ]) {
        index.add(
          RemoteEntry(
            locator: 'A/$name',
            name: name,
            size: name == 'track.jpg' ? 101 : 1,
          ),
        );
      }
      expect(index.lyrics('A/track.flac'), 'A/Track.LRC');
      expect(index.lyrics('B/track.flac'), isNull);
      expect(index.cover('A/track.mp3', 100)!.locator, 'A/cover.jpeg');
      expect(index.cover('A/track.mp3', 101)!.locator, 'A/track.jpg');
      expect(index.cover('B/track.mp3', 101), isNull);
    },
  );

  test('keeps dotfile stems intact when matching sidecars', () {
    final index = WebDavSidecars()
      ..add(const RemoteEntry(locator: 'A/.lrc', name: '.lrc', size: 1))
      ..add(
        const RemoteEntry(
          locator: 'A/.hidden.lrc',
          name: '.hidden.lrc',
          size: 1,
        ),
      );
    expect(index.lyrics('A/.hidden'), 'A/.hidden.lrc');
    expect(index.lyrics('A/.other'), isNull);
  });
}
