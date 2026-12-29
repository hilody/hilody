import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/domain/source/source_prefs.dart';

void main() {
  final now = DateTime(2026, 11, 29, 10);
  final ms = now.millisecondsSinceEpoch;

  test('round trip keeps last use and pins', () {
    final prefs = OnlineSourcePrefs(
      usedAtMs: {'a': 5, 'b': 7},
      pins: const ['b'],
    );
    final back = OnlineSourcePrefs.decode(prefs.encode());
    expect(back.usedAtMs, {'a': 5, 'b': 7});
    expect(back.pins, ['b']);
  });

  test('unknown keys are ignored, a missing key is empty', () {
    final p = OnlineSourcePrefs.decode({'extra': 1});
    expect(p.usedAtMs, isEmpty);
    expect(p.pins, isEmpty);
  });

  test('a value of the wrong shape throws FormatException', () {
    for (final bad in <Object?>[
      'x',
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

  test('pick stamps both the shown source and the new one', () {
    final p = const OnlineSourcePrefs().pick(from: 'a', to: 'b', now: now);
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

  test('prunedTo drops used and pins of other ids', () {
    final p = OnlineSourcePrefs(
      usedAtMs: {'a': 1, 'gone': 2},
      pins: const ['gone', 'a'],
    ).prunedTo({'a'});
    expect(p.usedAtMs, {'a': 1});
    expect(p.pins, ['a']);
  });

  test('pins of cloud kinds are kept, next to the old pins of sources', () {
    final stored = OnlineSourcePrefs.decode({
      'pins': ['a', 'gone'],
    }).togglePin(cloudPinId('subsonic'));
    expect(stored.prunedTo({'a'}).pins, ['a', 'cloud:subsonic']);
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
