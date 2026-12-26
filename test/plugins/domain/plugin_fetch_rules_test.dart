import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/plugins/domain/net/address_class.dart';
import 'package:hilody/src/plugins/domain/net/plugin_fetch_rules.dart';

List<int> ip(String text) => Uri.parseIPv4Address(text);

bool _isPublic(List<List<int>> addresses) =>
    classifyAddresses(addresses) == AddressClass.public;

void main() {
  group('judgeRequestUrl', () {
    test('any host and port over http or https', () {
      for (final url in [
        'https://anything.example.org/a',
        'https://api.example.com:8443/',
        'https://93.184.216.34/',
        'http://192.168.1.20:4533/rest',
        'http://localhost:8765/x.json',
        'http://[::1]/',
        'http://nas.lan/',
        'http://example.com/',
      ]) {
        expect(
          judgeRequestUrl(url).verdict,
          PluginUrlVerdict.allowed,
          reason: url,
        );
      }
    });

    test('user info, another scheme and a bad port are blocked', () {
      for (final url in [
        'https://u:p@example.com/',
        'ftp://example.com/',
        'https://example.com:0/',
        'https://example.com:65536/',
      ]) {
        expect(
          judgeRequestUrl(url).verdict,
          PluginUrlVerdict.blocked,
          reason: url,
        );
      }
    });

    test('not a URL is invalid; the fragment is dropped', () {
      for (final url in ['not a url', '/relative', 'https://']) {
        expect(judgeRequestUrl(url).verdict, PluginUrlVerdict.invalid);
      }
      expect(
        judgeRequestUrl('https://example.com/a#b').uri.toString(),
        'https://example.com/a',
      );
    });
  });

  test('publicHttpsUrl takes https public names only', () {
    expect(publicHttpsUrl('https://a.example.com/x#y')?.host, 'a.example.com');
    for (final url in [
      'http://a.example.com/',
      'https://93.184.216.34/',
      'https://localhost/',
      'https://nas.lan/',
      'https://u@a.example.com/',
      'not a url',
    ]) {
      expect(publicHttpsUrl(url), isNull, reason: url);
    }
  });

  group('pluginRequestHeaders', () {
    PluginRequestHeaders? headers(Map<String, String> m) =>
        pluginRequestHeaders([...m.entries.map((e) => (e.key, e.value))]);

    test('names are lower-cased, the last of equal names wins', () {
      expect(headers({'X-Token': 'a', 'Referer': 'https://x/'})!.headers, {
        'x-token': 'a',
        'referer': 'https://x/',
      });
      expect(
        pluginRequestHeaders([('X-A', '1'), ('x-a', '2')])!.headers['x-a'],
        '2',
      );
    });

    test('user-agent and accept pass; accept is not added', () {
      expect(headers({'User-Agent': 'Mozilla/5.0 X'})!.headers, {
        'user-agent': 'Mozilla/5.0 X',
      });
    });

    test('every dropped name is removed in any case', () {
      const dropped = [
        'host',
        'connection',
        'content-length',
        'transfer-encoding',
        'te',
        'upgrade',
        'keep-alive',
        'proxy-authorization',
        'proxy-connection',
        'proxy-x-anything',
        'trailer',
        'expect',
        'accept-encoding',
      ];
      for (final name in dropped) {
        expect(headers({name.toUpperCase(): 'x', 'x-ok': '1'})!.headers, {
          'x-ok': '1',
        }, reason: name);
      }
    });

    test('a bad value is invalid, even on a dropped name', () {
      for (final value in [
        'a\r\nX: b',
        'a\nb',
        'a\rb',
        'a\u0000b',
        'a\u007fb',
        'café',
      ]) {
        expect(headers({'x-a': value}), isNull, reason: value);
        expect(headers({'host': value}), isNull, reason: value);
      }
    });

    test('tab is allowed in a value', () {
      expect(headers({'x-a': 'a\tb c'})!.headers['x-a'], 'a\tb c');
    });

    test('a name that is not a token is invalid, even a dropped one', () {
      for (final name in ['', 'a b', 'a:b', 'a\nb', 'hé', 'user agent']) {
        expect(headers({name: 'x'}), isNull, reason: name);
      }
    });

    test('short values are not masked', () {
      final r = headers({
        'X-Token-Version': '2',
        'X-Key-Id': 'a',
        'Authorization': 'Bot abc',
      })!;
      expect(r.secrets, isEmpty);
    });

    test('secret values go to the mask set, sent ones only', () {
      final r = headers({
        'Authorization': 'Bearer abc123xyz',
        'Cookie': 'sid=secretsecret',
        'X-Api-Key': 'k-12345678',
        'X-Auth-Token': 't-12345678',
        'Accept': 'text/html',
        'Proxy-Authorization': 'Basic dropped-secret',
      })!;
      expect(
        r.secrets,
        containsAll([
          'Bearer abc123xyz',
          'abc123xyz',
          'sid=secretsecret',
          'k-12345678',
          't-12345678',
        ]),
      );
      expect(r.secrets, isNot(contains('text/html')));
      expect(r.secrets, isNot(contains('Basic dropped-secret')));
    });
  });

  group('setCookieSecrets', () {
    test('the line and its pair, only when long enough', () {
      expect(
        setCookieSecrets('sid=abcdef123; Path=/; HttpOnly'),
        containsAll(['sid=abcdef123; Path=/; HttpOnly', 'sid=abcdef123']),
      );
      expect(setCookieSecrets('a=b'), isEmpty);
    });
  });

  group('public address class', () {
    test('public addresses pass', () {
      expect(_isPublic([ip('93.184.216.34')]), isTrue);
      expect(_isPublic([ip('93.184.216.34'), ip('8.8.8.8')]), isTrue);
    });

    test('private, loopback, link-local, mixed and empty fail', () {
      for (final a in ['10.0.0.1', '127.0.0.1', '192.168.1.1', '169.254.1.1']) {
        expect(_isPublic([ip(a)]), isFalse, reason: a);
      }
      expect(_isPublic([ip('93.184.216.34'), ip('10.0.0.1')]), isFalse);
      expect(_isPublic(const []), isFalse);
    });

    test('198.18.0.0/15 counts as public (fake-ip proxies)', () {
      expect(_isPublic([ip('198.18.0.5')]), isTrue);
      expect(_isPublic([ip('198.19.255.1')]), isTrue);
    });

    test('IPv4-mapped and NAT64 take the class of the IPv4 they carry', () {
      List<int> v6(String text) => Uri.parseIPv6Address(text);
      expect(_isPublic([v6('::ffff:127.0.0.1')]), isFalse);
      expect(_isPublic([v6('::ffff:10.0.0.1')]), isFalse);
      expect(_isPublic([v6('64:ff9b::192.168.0.1')]), isFalse);
      expect(_isPublic([v6('::ffff:93.184.216.34')]), isTrue);
      expect(_isPublic([v6('64:ff9b::93.184.216.34')]), isTrue);
      expect(_isPublic([v6('::1')]), isFalse);
      expect(_isPublic([v6('fe80::1')]), isFalse);
    });
  });

  group('parseRetryAfter', () {
    final now = DateTime.utc(1994, 11, 6, 8, 49, 37);

    test('seconds', () {
      expect(parseRetryAfter('30'), const Duration(seconds: 30));
      expect(parseRetryAfter(' 120 '), const Duration(seconds: 120));
    });

    test('HTTP date', () {
      expect(
        parseRetryAfter('Sun, 06 Nov 1994 08:50:37 GMT', now: now),
        const Duration(seconds: 60),
      );
      expect(
        parseRetryAfter('Sun, 06 Nov 1994 08:49:57 GMT', now: now),
        const Duration(seconds: 20),
      );
    });

    test('clamped to 1 s .. 15 min', () {
      expect(parseRetryAfter('0'), const Duration(seconds: 1));
      expect(parseRetryAfter('5000'), const Duration(minutes: 15));
      expect(parseRetryAfter('99999999999999999999999'), maxRetryAfter);
      expect(
        parseRetryAfter('Sun, 06 Nov 1994 08:00:00 GMT', now: now),
        const Duration(seconds: 1),
      );
      expect(
        parseRetryAfter('Mon, 07 Nov 1994 08:49:37 GMT', now: now),
        const Duration(minutes: 15),
      );
    });

    test('a date that does not exist is unreadable', () {
      for (final v in [
        'Sun, 99 Nov 1994 99:99:99 GMT',
        'Mon, 31 Feb 1994 08:00:00 GMT',
        'Mon, 06 Nov 1994 24:00:00 GMT',
        'Mon, 06 Nov 1994 08:60:00 GMT',
      ]) {
        expect(
          parseRetryAfter(v, now: now),
          const Duration(seconds: 60),
          reason: v,
        );
      }
    });

    test('missing or unreadable gives 60 s', () {
      for (final v in [null, '', '  ', 'soon', '-5', '1.5', 'Sunday']) {
        expect(parseRetryAfter(v), const Duration(seconds: 60), reason: '$v');
      }
    });
  });
}
