import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/data/cache/cover_failures.dart';
import 'package:kanaru/src/online/data/cache/cover_fetch.dart';

void main() {
  var now = DateTime.utc(2026, 12, 5);
  late CoverFailureMemory memory;
  setUp(() {
    now = DateTime.utc(2026, 12, 5);
    memory = CoverFailureMemory(now: () => now);
  });

  test('the 513th entry drops the oldest', () {
    for (var i = 0; i < 513; i++) {
      memory.record(
        'i',
        'item-$i',
        'https://a.example.test/x',
        CoverFetchFailure.gone,
      );
    }
    expect(memory.length, 512);
    expect(memory.blocks('item-0', 'https://a.example.test/x'), isNull);
    expect(memory.blocks('item-1', 'https://a.example.test/x'), isNotNull);
    expect(memory.blocks('item-512', 'https://a.example.test/x'), isNotNull);
  });

  test('a temporary failure expires after the pause', () {
    memory.record('i', 'a', 'u', CoverFetchFailure.network);
    final block = memory.blocks('a', 'u');
    expect(block!.retryAt, now.add(const Duration(seconds: 60)));
    now = now.add(const Duration(seconds: 59));
    expect(memory.blocks('a', 'u'), isNotNull);
    now = now.add(const Duration(seconds: 2));
    expect(memory.blocks('a', 'u'), isNull);
    expect(memory.length, 0);
  });

  test('a definite failure stays for the run, with no retry time', () {
    memory.record('i', 'a', 'u', CoverFetchFailure.badImage);
    now = now.add(const Duration(days: 1));
    expect(memory.blocks('a', 'u')!.retryAt, isNull);
  });

  test('the same item with another link is not blocked', () {
    memory.record(
      'i',
      'a',
      'https://a.example.test/old',
      CoverFetchFailure.gone,
    );
    expect(memory.blocks('a', 'https://a.example.test/new'), isNull);
    expect(memory.blocks('b', 'https://a.example.test/old'), isNull);
  });

  test('a cancel is never stored', () {
    memory.record('i', 'a', 'u', CoverFetchFailure.cancelled);
    expect(memory.length, 0);
    expect(memory.blocks('a', 'u'), isNull);
  });

  test('a removed install is forgotten, others stay', () {
    memory.record('one', 'a', 'u', CoverFetchFailure.gone);
    memory.record('two', 'b', 'u', CoverFetchFailure.gone);
    memory.forgetInstall('one');
    expect(memory.blocks('a', 'u'), isNull);
    expect(memory.blocks('b', 'u'), isNotNull);
  });
}
