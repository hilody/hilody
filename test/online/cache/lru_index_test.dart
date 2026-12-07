import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/data/cache/disk_lru_scan.dart';
import 'package:kanaru/src/online/data/cache/lru_index.dart';

void main() {
  LruEntry entry(String item, int bytes, {String group = 'g', int at = 0}) =>
      LruEntry(
        group: group,
        item: item,
        coverKey: 'ab/0123456789abcdef0123456789abcdef',
        bytes: bytes,
        lastAccess: DateTime.utc(2026, 12, 5).add(Duration(seconds: at)),
      );

  test('dropping a stale entry leaves the newer one and a right total', () {
    final index = LruIndex();
    final old = entry('i', 100);
    index.put(old);
    final fresh = entry('i', 40);
    index.put(fresh);
    expect(index.totalBytes, 40);

    index.drop(old);

    expect(index.entry('g', 'i'), same(fresh));
    expect(index.totalBytes, 40);
  });

  test('dropping the same entry twice subtracts once', () {
    final index = LruIndex();
    final e = entry('i', 100);
    index.put(e);
    index.drop(e);
    index.drop(e);
    expect(index.totalBytes, 0);
  });

  test('evict spares held items and stops at 90 percent', () {
    final index = LruIndex();
    index.put(entry('a', 100, at: 1));
    index.put(entry('b', 100, at: 2));
    index.put(entry('c', 100, at: 3));
    index.markOwned('g');
    index.hold('a');
    final gone = index.evict(250);
    expect(gone.map((e) => e.item), ['b']);
    expect(index.totalBytes, 200);
    expect(index.evict(1000), isEmpty);
  });

  test('a killed group loses its entries and stays dead', () {
    final index = LruIndex();
    index.put(entry('a', 10));
    index.put(entry('b', 10, group: 'other'));
    index.kill('g');
    expect(index.isDead('g'), isTrue);
    expect(index.entry('g', 'a'), isNull);
    expect(index.totalBytes, 10);
    expect(index.groups, {'other'});
  });

  test('a sealed group is not open, and reopen clears sealed and dead', () {
    final index = LruIndex();
    index.put(entry('a', 10));
    index.seal('g');
    expect(index.isSealed('g'), isTrue);
    expect(index.isOpen('g'), isFalse);
    expect(index.isDead('g'), isFalse);
    expect(index.entry('g', 'a'), isNotNull);

    index.kill('g');
    index.reopen('g');
    expect(index.isOpen('g'), isTrue);
    expect(index.isDead('g'), isFalse);
    expect(index.isSealed('g'), isFalse);
  });

  test('sealed pairs count on the sealed side only once trimmed', () {
    final index = LruIndex();
    index.put(entry('a', 100, at: 1));
    index.put(entry('b', 100, at: 2));
    index.put(entry('live', 100, group: 'open', at: 0));
    index.seal('g');

    expect(index.evict(1000, sealedCap: 50), isEmpty);

    index.markTrimmed('g');
    final gone = index.evict(1000, sealedCap: 150);
    expect(gone.map((e) => e.item), ['a']);
    expect(index.entry('open', 'live'), isNotNull);
  });

  test('each side has its own cap', () {
    final index = LruIndex();
    index.put(entry('s1', 100, at: 1));
    index.put(entry('l1', 100, group: 'open', at: 1));
    index.put(entry('l2', 100, group: 'open', at: 2));
    index.markOwned('open');
    index.seal('g');
    index.markTrimmed('g');

    final gone = index.evict(150, sealedCap: 100);

    expect(gone.map((e) => e.item), ['l1']);
  });

  test('a folder no live row is known to own counts on no side', () {
    final index = LruIndex();
    index.put(entry('a', 100, at: 1));
    index.put(entry('b', 100, at: 2));

    expect(index.evict(10, sealedCap: 10), isEmpty);

    index.markOwned('g');
    expect(index.evict(150), isNotEmpty);
  });

  test('sealing a folder takes it off the live side for good', () {
    final index = LruIndex();
    index.put(entry('a', 100));
    index.markOwned('g');
    index.seal('g');
    index.markOwned('g');

    expect(index.isOwned('g'), isFalse);
    expect(index.evict(1), isEmpty);
    index.reopen('g');
    expect(index.isOwned('g'), isTrue);
  });
}
