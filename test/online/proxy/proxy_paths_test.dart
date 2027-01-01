import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/data/proxy/proxy_paths.dart';

const _token = 'tok_en-0123456789012345678901234567890123456';
const _install = 'plugin-0123456789abcdef0123456789abcdef';

ProxyTarget? _match(String url) {
  final uri = Uri.parse(url);
  return matchProxyPath(uri.pathSegments, uri.path, token: _token);
}

void main() {
  final ids = [
    'a b',
    '100%',
    'ü',
    "'()*!~",
    'a/b',
    '?x=1',
    // The longest id a card may have, in code points of four bytes each.
    List.filled(256, '😀').join(),
  ];

  group('round trip', () {
    for (final id in ids) {
      test('item "${id.length > 12 ? '256 runes' : id}"', () {
        final url = buildProxyUrl(4321, _token, _install, 1700000000000, id);
        expect(canonicalProxyUrl(url), url);
        final target = _match(url);
        expect(target, isNotNull);
        expect(target!.installId, _install);
        expect(target.gen, 1700000000000);
        expect(target.itemId, id);
      });
    }

    test('shape', () {
      expect(
        buildProxyUrl(8080, _token, _install, 5, 'x'),
        'http://127.0.0.1:8080/$_token/source-plugin/$_install/5/x',
      );
    });
  });

  group('refusals', () {
    List<String> segs(List<String> tail) => [_token, ...tail];
    String path(List<String> s) => '/${s.join('/')}';

    test('wrong segment count', () {
      final four = segs(['source-plugin', _install, '1']);
      expect(matchProxyPath(four, path(four), token: _token), isNull);
      final six = segs(['source-plugin', _install, '1', 'a', 'b']);
      expect(matchProxyPath(six, path(six), token: _token), isNull);
    });

    test('another kind', () {
      final s = segs(['other', _install, '1', 'x']);
      expect(matchProxyPath(s, path(s), token: _token), isNull);
    });

    test('gen that is not plain decimal', () {
      for (final gen in ['a1', '', '-1', '1.5', '07', '12345678901234567890']) {
        final s = segs(['source-plugin', _install, gen, 'x']);
        expect(matchProxyPath(s, path(s), token: _token), isNull, reason: gen);
      }
    });

    test('install id of the wrong shape', () {
      for (final id in [
        'plugin-xyz',
        'PLUGIN-${_install.substring(7)}',
        '..',
      ]) {
        final s = segs(['source-plugin', id, '1', 'x']);
        expect(matchProxyPath(s, path(s), token: _token), isNull, reason: id);
      }
    });

    test('empty item', () {
      final s = segs(['source-plugin', _install, '1', '']);
      expect(matchProxyPath(s, path(s), token: _token), isNull);
    });

    test('a raw path whose decoded segments re-encode differently', () {
      final raw = '/$_token/source-plugin/$_install/1';
      expect(
        matchProxyPath(
          [_token, 'source-plugin', _install, '1', 'a~b'],
          '$raw/a%7eb',
          token: _token,
        ),
        isNull,
      );
      expect(
        matchProxyPath(
          [_token, 'source-plugin', _install, '1', 'a/b'],
          '$raw/a%2fb',
          token: _token,
        ),
        isNull,
      );
      expect(
        matchProxyPath(
          [_token, 'source-plugin', _install, '1', 'a/b'],
          '$raw/a%2Fb',
          token: _token,
        ),
        isNotNull,
      );
    });

    test('the spelling dart:io hands over (via Uri.parse) is accepted', () {
      final uri = Uri.parse(
        'http://127.0.0.1:1/$_token/source-plugin/$_install/1/a%7eb%2fc',
      );
      final target = matchProxyPath(uri.pathSegments, uri.path, token: _token);
      expect(target?.itemId, 'a~b/c');
    });

    test('another token', () {
      final s = segs(['source-plugin', _install, '1', 'x']);
      expect(matchProxyPath(s, path(s), token: 'different'), isNull);
    });
  });

  test('buildProxyUrl refuses dot segments', () {
    for (final id in ['.', '..']) {
      expect(
        () => buildProxyUrl(1, _token, _install, 1, id),
        throwsArgumentError,
      );
    }
  });

  test('canonicalProxyUrl is null for a malformed URL', () {
    expect(canonicalProxyUrl('http://[::1'), isNull);
  });
}
