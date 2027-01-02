import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/plugins/data/install/held_token_store.dart';

void main() {
  late DateTime now;
  late HeldTokenStore<String> store;
  setUp(() {
    now = DateTime(2027);
    store = HeldTokenStore(clock: () => now);
  });

  test('a kept package outlives its time until it is discarded', () {
    store.put('a', 'A');
    expect(store.keep('a'), isTrue);
    now = now.add(const Duration(minutes: 30));
    expect(store.peek('a'), 'A');
    store.discard('a');
    expect(store.length, 0);
  });

  test('a kept package can still be taken for installing', () {
    store.put('a', 'A');
    store.keep('a');
    now = now.add(const Duration(minutes: 30));
    expect(store.take('a'), 'A');
    expect(store.length, 0);
  });

  test('a newer package pushes out the unkept one, not the kept one', () {
    store.put('a', 'A');
    store.put('b', 'B');
    store.keep('a');
    store.put('c', 'C');
    expect(store.peek('a'), 'A');
    expect(store.peek('b'), isNull);
    expect(store.peek('c'), 'C');
  });

  test('a new package is held even when all the others are kept', () {
    store.put('a', 'A');
    store.put('b', 'B');
    store.keep('a');
    store.keep('b');
    store.put('c', 'C');
    expect(store.length, 3);
    expect(store.peek('c'), 'C');
  });

  test('a package that is gone cannot be kept', () {
    store.put('a', 'A');
    now = now.add(heldTokenTtl);
    expect(store.keep('a'), isFalse);
    expect(store.keep('never'), isFalse);
    expect(store.length, 0);
  });
}
