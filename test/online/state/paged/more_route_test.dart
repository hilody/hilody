import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/state/paged/more_route.dart';
import 'package:kanaru/src/online/state/paged/paged_key.dart';

MoreRoute _route({
  String script = 'more',
  String input = 'tok',
  String title = 'Top Songs',
  bool grid = false,
  String? ownArtist,
}) => MoreRoute(
  script: DeclaredScript(script),
  input: input,
  title: title,
  grid: grid,
  ownArtist: ownArtist,
);

/// What the router hands over: [toQuery] through a URI and back.
Map<String, String> _viaUri(MoreRoute r) =>
    Uri.parse('/p?${Uri(queryParameters: r.toQuery()).query}').queryParameters;

void main() {
  group('round trip', () {
    test('keeps every field', () {
      final r = _route(grid: true, ownArtist: 'UC1');
      expect(moreRouteOf(_viaUri(r)), r);
    });

    test('an 8 KiB input with reserved characters survives', () {
      const chunk = '+ % & " { } # = ? ';
      final input = (chunk * 500).substring(0, 8192);
      final r = _route(input: input);
      expect(moreRouteOf(_viaUri(r))?.input, input);
    });

    test('a missing input is empty', () {
      final r = moreRouteOf({'sc': 'more', 't': 'Hot'});
      expect(r?.input, '');
    });
  });

  group('rejected', () {
    final ok = {'sc': 'more', 'in': 'x', 't': 'Hot'};

    for (final sc in [
      '../x',
      'a' * 65,
      '',
      'genre',
      'stream',
      'search',
      'artist',
    ]) {
      test('script "$sc"', () {
        expect(moreRouteOf({...ok, 'sc': sc}), isNull);
      });
    }

    test('no script', () => expect(moreRouteOf({'t': 'Hot'}), isNull));

    test('an input over 8 KiB', () {
      expect(moreRouteOf({...ok, 'in': 'x' * 8193}), isNull);
      expect(moreRouteOf({...ok, 'in': 'x' * 8192}), isNotNull);
    });

    test('an empty or missing title', () {
      expect(moreRouteOf({...ok, 't': '  '}), isNull);
      expect(moreRouteOf({'sc': 'more'}), isNull);
    });

    test('a title over 100 characters', () {
      expect(moreRouteOf({...ok, 't': 'é' * 101}), isNull);
      expect(moreRouteOf({...ok, 't': 'é' * 100}), isNotNull);
    });

    test('a grid hint other than 1', () {
      expect(moreRouteOf({...ok, 'g': '0'}), isNull);
      expect(moreRouteOf({...ok, 'g': 'true'}), isNull);
    });

    test('a bad artist id', () {
      expect(moreRouteOf({...ok, 'ar': ''}), isNull);
      expect(moreRouteOf({...ok, 'ar': 'https://x.test/a'}), isNull);
    });
  });

  test('the title is trimmed', () {
    expect(moreRouteOf({'sc': 'more', 't': '  Hot  '})?.title, 'Hot');
  });
}
