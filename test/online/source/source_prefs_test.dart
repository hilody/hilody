import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/source/source_prefs.dart';

void main() {
  final now = DateTime(2026, 11, 29, 10);
  final ms = now.millisecondsSinceEpoch;

  test('round trip keeps current, last use and pins', () {
    final prefs = OnlineSourcePrefs(
      current: 'a',
      usedAtMs: {'a': 5, 'b': 7},
      pins: const ['b'],
    );
    final back = OnlineSourcePrefs.decode(prefs.encode());
    expect(back.current, 'a');
    expect(back.usedAtMs, {'a': 5, 'b': 7});
    expect(back.pins, ['b']);
  });

  test('unknown keys are ignored, a missing key is empty', () {
    final p = OnlineSourcePrefs.decode({'extra': 1});
    expect(p.current, isNull);
    expect(p.usedAtMs, isEmpty);
    expect(p.pins, isEmpty);
  });

  test('a value of the wrong shape throws FormatException', () {
    for (final bad in <Object?>[
      'x',
      {'current': 1},
      {'used': []},
      {
        'used': {'a': 'x'},
      },
      {'pins': 'a'},
      {
        'pins': [1],
      },
    ]) {
      expect(
        () => OnlineSourcePrefs.decode(bad),
        throwsA(isA<FormatException>()),
        reason: '$bad',
      );
    }
  });

  test('pick stamps both the shown current and the new one', () {
    final p = const OnlineSourcePrefs().pick(from: 'a', to: 'b', now: now);
    expect(p.current, 'b');
    expect(p.usedAtMs, {'a': ms, 'b': ms});
  });

  test('pick without a shown current stamps only the new one', () {
    final p = const OnlineSourcePrefs().pick(to: 'b', now: now);
    expect(p.usedAtMs, {'b': ms});
  });

  test('togglePin adds then removes', () {
    final on = const OnlineSourcePrefs().togglePin('a');
    expect(on.pins, ['a']);
    expect(on.togglePin('a').pins, isEmpty);
  });

  test('prunedTo drops used and pins of other ids but never current', () {
    final p = OnlineSourcePrefs(
      current: 'gone',
      usedAtMs: {'a': 1, 'gone': 2},
      pins: const ['gone', 'a'],
    ).prunedTo({'a'});
    expect(p.current, 'gone');
    expect(p.usedAtMs, {'a': 1});
    expect(p.pins, ['a']);
  });

  test('equal values compare equal and collections are unmodifiable', () {
    final a = const OnlineSourcePrefs().pick(to: 'a', now: now);
    final b = const OnlineSourcePrefs().pick(to: 'a', now: now);
    expect(a, b);
    expect(a.hashCode, b.hashCode);
    expect(a.togglePin('x'), isNot(a));
    expect(OnlineSourcePrefs.decode(a.encode()), a);
    expect(() => a.usedAtMs['z'] = 1, throwsUnsupportedError);
    expect(() => a.togglePin('x').pins.add('y'), throwsUnsupportedError);
  });
}
