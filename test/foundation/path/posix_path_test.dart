import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/foundation/path/posix_path.dart';

void main() {
  test('normalizeRootPath strips every trailing slash', () {
    expect(normalizeRootPath('/a/'), '/a');
    expect(normalizeRootPath('/a//'), '/a');
    expect(normalizeRootPath('/'), '/');
    expect(normalizeRootPath('//'), '/');
    expect(normalizeRootPath(''), '');
  });

  group('isPathInside', () {
    test('whole segments only', () {
      expect(isPathInside('/sd', '/sd'), isTrue);
      expect(isPathInside('/sd/a', '/sd'), isTrue);
      expect(isPathInside('/sd2/a', '/sd'), isFalse);
      expect(isPathInside('/music2', '/music'), isFalse);
      expect(isPathInside('Live Albums', 'Live'), isFalse);
    });

    test('root / and empty root contain every absolute path', () {
      expect(isPathInside('/x', '/'), isTrue);
      expect(isPathInside('/x', ''), isTrue);
      expect(isPathInside('', ''), isTrue);
    });

    test('root with a trailing slash matches children but not itself', () {
      expect(isPathInside('/a/b', '/a/'), isTrue);
      expect(isPathInside('/a', '/a/'), isFalse);
    });

    test('is text only: dot segments are not resolved', () {
      expect(isPathInside('/music/../etc/x', '/music'), isTrue);
    });
  });

  test('folderKeyOf is the text before the last slash', () {
    expect(folderKeyOf('c/d.mp3'), 'c');
    expect(folderKeyOf('d.mp3'), '');
    expect(folderKeyOf('a/b/c'), 'a/b');
  });

  test('fileExtensionOf keeps the dot-file and trailing-dot rules', () {
    expect(fileExtensionOf('a/Song.FLAC'), 'flac');
    expect(fileExtensionOf('a/.flac'), 'flac');
    expect(fileExtensionOf('a/noext'), '');
    expect(fileExtensionOf('a/song.'), '');
    expect(fileExtensionOf('a/song.mp3/'), '');
  });

  test('fileStemOf drops the last extension only', () {
    expect(fileStemOf('/a/b/07 - Song.flac'), '07 - Song');
    expect(fileStemOf('/a/noext'), 'noext');
    expect(fileStemOf('/a/.hidden'), '.hidden');
    expect(fileStemOf('a/x.tar.gz'), 'x.tar');
  });
}
