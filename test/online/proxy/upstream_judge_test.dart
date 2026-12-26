import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/data/proxy/upstream_judge.dart';
import 'package:hilody/src/online/data/proxy/upstream_request.dart';

const _range = (start: 0, end: 99);
const _secrets = {
  'x-api-key': 'key-value-1',
  'x-auth-token': 'token-value-1',
  'api_key': 'key-value-2',
  'authorization': 'Bearer secret-value',
  'cookie': 'sid=secret-cookie',
  'user-agent': 'TestAgent/1',
  'accept': 'audio/*',
  'accept-language': 'en',
};

void main() {
  group('judgeRedirectTarget', () {
    final current = Uri.parse('https://cdn.example.test/a');

    test('a relative location resolves against the current URL', () {
      final target = judgeRedirectTarget('/next?x=1', current);
      expect(target.toString(), 'https://cdn.example.test/next?x=1');
    });

    test('any host, port or address over https is followed', () {
      for (final location in [
        'https://cdn.example.test:8443/b',
        'https://192.168.1.5/b',
        'https://localhost/b',
        '//nas.local:443/b',
      ]) {
        expect(
          judgeRedirectTarget(location, current),
          isNotNull,
          reason: location,
        );
      }
    });

    test('leaving https, user info and other schemes are refused', () {
      for (final location in [
        'http://cdn.example.test/b',
        'https://u:p@cdn.example.test/b',
        'file:///etc/passwd',
      ]) {
        expect(
          judgeRedirectTarget(location, current),
          isNull,
          reason: location,
        );
      }
    });

    test('http may go on to http', () {
      expect(
        judgeRedirectTarget(
          'http://10.0.0.3/b',
          Uri.parse('http://10.0.0.2/a'),
        ),
        isNotNull,
      );
    });
  });

  group('requestHeadersFor', () {
    test('a same-host request keeps every header and adds the range', () {
      final headers = requestHeadersFor(
        {..._secrets, 'range': 'bytes=5-', 'if-range': 'x'},
        _range,
        crossHost: false,
      );
      expect(headers['range'], 'bytes=0-99');
      expect(headers['accept-encoding'], 'identity');
      expect(headers['x-api-key'], 'key-value-1');
      expect(headers.containsKey('if-range'), isFalse);
    });

    test('a cross-host request keeps only the allow-list', () {
      final headers = requestHeadersFor(_secrets, _range, crossHost: true);
      expect(headers.keys.toSet(), {
        'user-agent',
        'accept',
        'accept-language',
        'range',
        'accept-encoding',
      });
    });
  });
}
