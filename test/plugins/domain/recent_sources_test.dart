import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/plugins/domain/install/recent_sources.dart';

void main() {
  group('decodeRecentSources', () {
    test('null is empty', () => expect(decodeRecentSources(null), isEmpty));

    test('the older plain string is a one-element list', () {
      expect(decodeRecentSources('a'), ['a']);
    });

    test('a list keeps its order and drops repeats', () {
      expect(decodeRecentSources(['a', 'b', 'a', 'c']), ['a', 'b', 'c']);
    });

    test('a long list is cut at the cap', () {
      final ids = [for (var i = 0; i < 12; i++) 'p$i'];
      expect(decodeRecentSources(ids), ids.take(recentSourcesCap));
      expect(recentSourcesCap, 8);
    });

    test('other shapes and non-string elements throw', () {
      for (final bad in <Object>[
        1,
        true,
        {'a': 1},
        [1],
        ['a', null],
        ['a', 2],
      ]) {
        expect(
          () => decodeRecentSources(bad),
          throwsFormatException,
          reason: '$bad',
        );
      }
    });

    test('the result cannot be changed', () {
      expect(() => decodeRecentSources(['a']).add('b'), throwsUnsupportedError);
      expect(() => decodeRecentSources('a').add('b'), throwsUnsupportedError);
    });
  });

  group('recentAfterPick', () {
    test('puts the target then the source first', () {
      expect(recentAfterPick(['a', 'b'], from: 'b', to: 'c'), ['c', 'b', 'a']);
    });

    test('moves a listed id up without a repeat', () {
      expect(recentAfterPick(['a', 'b', 'c'], from: 'a', to: 'c'), [
        'c',
        'a',
        'b',
      ]);
    });

    test('no source: only the target goes first', () {
      expect(recentAfterPick(['a'], to: 'b'), ['b', 'a']);
    });

    test('is cut at the cap', () {
      final old = [for (var i = 0; i < 8; i++) 'p$i'];
      final next = recentAfterPick(old, from: 'x', to: 'y');
      expect(next.length, 8);
      expect(next.take(3), ['y', 'x', 'p0']);
    });
  });
}
