import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/media/domain/cover_files.dart';
import 'package:kanaru/src/online/data/cache/cover_names.dart';

void main() {
  const item =
      'a1b2c3d4e5f60718293a4b5c6d7e8f90a1b2c3d4e5f60718293a4b5c6d7e8f90';
  const key = 'ab/0123456789abcdef0123456789abcdef';

  test('the group follows the account, not only the install id', () {
    expect(
      coverGroupName('i', 'install:1'),
      isNot(coverGroupName('i', 'install:2')),
    );
    expect(coverGroupName('i', 'install:1'), coverGroupName('i', 'install:1'));
    expect(isCoverGroupName(coverGroupName('i', 'install:1')), isTrue);
  });

  test('a source without an account has one stable folder', () {
    expect(coverGroupName('i', null), coverGroupName('i', null));
    expect(coverGroupName('i', null), isNot(coverGroupName('j', null)));
    expect(coverGroupName('i', null), isNot(coverGroupName('i', '')));
    expect(isCoverGroupName(coverGroupName('i', null)), isTrue);
  });

  test('joining ids cannot make two groups collide', () {
    expect(coverGroupName('a|+x', null), isNot(coverGroupName('a', 'x')));
    expect(coverGroupName('a|-', null), isNot(coverGroupName('a', null)));
  });

  test('a file name round trips', () {
    final name = coverFileName(item, key, CoverSize.full);
    expect(name, '$item.ab0123456789abcdef0123456789abcdef.full.jpg');
    final parsed = parseCoverFileName(name)!;
    expect(parsed.itemKey, item);
    expect(parsed.coverKey, key);
    expect(parsed.size, CoverSize.full);
  });

  test('a different image of the same item has a different path', () {
    const other = 'cd/0123456789abcdef0123456789abcdef';
    expect(
      coverFileName(item, key, CoverSize.thumb),
      isNot(coverFileName(item, other, CoverSize.thumb)),
    );
  });

  test('a malformed cover key is an error, not a path', () {
    expect(
      () => coverFileName(item, '../x', CoverSize.thumb),
      throwsArgumentError,
    );
  });

  test('the parser refuses anything the cache did not write', () {
    final good = coverFileName(item, key, CoverSize.thumb);
    for (final bad in [
      '../$good',
      good.toUpperCase(),
      '${good}x',
      '$item.ab0123.thumb.jpg',
      '${item.substring(1)}.ab0123456789abcdef0123456789abcdef.thumb.jpg',
      '$item.ab0123456789abcdef0123456789abcdef.huge.jpg',
      '.kanaru-tmp-1',
    ]) {
      expect(parseCoverFileName(bad), isNull, reason: bad);
    }
  });
}
