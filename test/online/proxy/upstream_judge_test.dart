import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/data/proxy/upstream_judge.dart';
import 'package:kanaru/src/online/data/proxy/upstream_request.dart';

import 'support/proxy_harness.dart';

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
  group('judgeUpstreamUrl', () {
    test('allows a declared and consented host', () {
      expect(
        judgeUpstreamUrl('https://stream.example.test/a.mp3', testSite),
        isNotNull,
      );
    });

    test('refuses an undeclared host', () {
      expect(judgeUpstreamUrl('https://evil.example.test/a', testSite), isNull);
    });

    test('refuses a declared host the user did not consent to', () {
      const site = UpstreamSite(
        installId: 'i',
        sourceName: 'n',
        manifestHosts: declaredHosts,
        consentedHosts: {'cdn.example.test'},
      );
      expect(judgeUpstreamUrl('https://stream.example.test/a', site), isNull);
      expect(judgeUpstreamUrl('https://cdn.example.test/a', site), isNotNull);
    });

    test('refuses an IP literal, a spelled port, http and user info', () {
      for (final raw in [
        'https://93.184.216.34/a',
        'https://stream.example.test:443/a',
        'https://stream.example.test:8443/a',
        'http://stream.example.test/a',
        'https://user:pw@stream.example.test/a',
      ]) {
        expect(judgeUpstreamUrl(raw, testSite), isNull, reason: raw);
      }
    });

    test('a relative location resolves against the current URL', () {
      final target = judgeRedirectTarget(
        '/next?x=1',
        Uri.parse('https://cdn.example.test/a'),
        testSite,
      );
      expect(target.toString(), 'https://cdn.example.test/next?x=1');
    });

    test('an absolute location that spells a port is refused', () {
      final current = Uri.parse('https://cdn.example.test/a');
      for (final location in [
        'https://cdn.example.test:443/b',
        '//cdn.example.test:443/b',
      ]) {
        expect(judgeRedirectTarget(location, current, testSite), isNull);
      }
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
