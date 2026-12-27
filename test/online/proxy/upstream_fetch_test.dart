import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/playback/data/stream_proxy/proxy_limits.dart';
import 'package:hilody/src/plugins/data/net/plugin_http.dart';
import 'package:hilody/src/online/data/proxy/upstream_fetch.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';

import '../../plugins/net/net_test_support.dart';
import 'support/follow_rig.dart';
import 'support/proxy_harness.dart';

void main() {
  final rig = FollowRig()..install();
  final (follow, codeOf) = (rig.follow, rig.codeOf);
  group('openFollowing', () {
    test('trusts only the test certificate: another name fails as tls, not offline', () async {
      final result = await follow('https://nocert.example.test/a');
      final failure = (result as Err<UpstreamOpen, RemoteFailure?>).error;
      expect(failure?.kind, RemoteFailureKind.track);
      expect(failure?.code, 'tls');
      expect(rig.h.fixture.requests, isEmpty);
    });

    test('opens without a redirect and sends a closed range', () async {
      final result = await follow('https://stream.example.test/a');
      final open = (result as Ok<UpstreamOpen, Object?>).value;
      expect(open.handle.status, 206);
      expect(open.finalUrl.path, '/a');
      expect(rig.h.fixture.requests.single.range, 'bytes=0-99');
      expect(
        rig.h.fixture.requests.single.headers['accept-encoding'],
        'identity',
      );
      await open.handle.close();
    });

    test('follows a 302 to another host with the same range', () async {
      rig.h.fixture.redirect('/a', 'https://cdn.example.test/b');
      final open = rig.opened(await follow('https://stream.example.test/a'));
      expect(open.finalUrl.host, 'cdn.example.test');
      expect(rig.h.fixture.requests.map((r) => r.range), [
        'bytes=0-99',
        'bytes=0-99',
      ]);
      expect(rig.h.dialer.dialed, hasLength(2));
      await open.handle.close();
    });

    test('follows a 307 with a relative location', () async {
      rig.h.fixture.redirect('/a', '/b?x=1', 307);
      final open = rig.opened(await follow('https://stream.example.test/a'));
      expect(open.finalUrl.toString(), 'https://stream.example.test/b?x=1');
      await open.handle.close();
    });

    test('follows redirects through other hosts without keys', () async {
      rig.h.fixture.redirect('/a', 'https://cdn.example.test/b');
      rig.h.fixture.redirect('/b', 'https://other.example.test/c');
      final open = rig.opened(
        await follow('https://stream.example.test/a', headers: pluginSecrets),
      );
      expect(open.finalUrl.toString(), 'https://other.example.test/c');
      for (final hop in rig.h.fixture.requests.skip(1)) {
        expect(hop.headers.containsKey('x-api-key'), isFalse);
        expect(hop.headers.containsKey('authorization'), isFalse);
        expect(hop.headers.containsKey('cookie'), isFalse);
      }
      await open.handle.close();
    });

    test('follows a redirect to a private address over https', () async {
      rig.h.fixture.redirect('/a', 'https://lan.example.test/b');
      final open = rig.opened(await follow('https://stream.example.test/a'));
      expect(open.finalUrl.host, 'lan.example.test');
      expect(rig.h.fixture.requests, hasLength(2));
      await open.handle.close();
    });

    test('a redirect from https to plain http is never dialed', () async {
      for (final to in ['http://cdn.example.test/b', 'http://192.168.1.5/b']) {
        rig.h.fixture.redirect('/a', to);
        final before = rig.h.dialer.dialed.length;
        expect(
          codeOf(await follow('https://stream.example.test/a')),
          'redirect-blocked',
          reason: to,
        );
        expect(rig.h.dialer.dialed.length, before + 1, reason: to);
      }
    });

    test('a redirect between two home http servers is followed', () async {
      final plain = await TestServer.start();
      addTearDown(plain.close);
      plain.handler = (r) async {
        if (r.uri.path == '/a') {
          r.response
            ..statusCode = 302
            ..headers.set('location', 'http://10.0.0.3:8096/b');
        }
        await r.response.close();
      };
      final result = await openFollowing(
        Uri.parse('http://10.0.0.2:8096/a'),
        const {},
        (start: 0, end: 99),
        site: testSite,
        headerOrigin: 'http://10.0.0.2:8096',
        client: PluginHttpClient(
          dialer: RecordingDialer((_, _) => plain.port).call,
        ),
        limits: const ProxyLimits(),
        deadline: const Duration(seconds: 5),
        cancel: CancelToken(),
      );
      final open = rig.opened(result);
      expect(open.finalUrl.toString(), 'http://10.0.0.3:8096/b');
      await open.handle.close();
    });

    test('any host is requested; a public one not over plain http', () async {
      final open = rig.opened(await follow('https://other.example.test/a'));
      await open.handle.close();
      expect(
        codeOf(await follow('http://stream.example.test/a')),
        'blocked-address',
      );
      expect(rig.h.dialer.dialed, hasLength(1));
    });

    test('a first URL that is refused is blocked-host', () async {
      expect(
        codeOf(await follow('https://u:p@stream.example.test/a')),
        'blocked-host',
      );
      expect(rig.h.fixture.requests, isEmpty);
    });

    test('a fourth redirect is a bad answer', () async {
      rig.h.fixture.redirect('/a', '/b');
      rig.h.fixture.redirect('/b', '/c');
      rig.h.fixture.redirect('/c', '/d');
      rig.h.fixture.redirect('/d', '/e');
      expect(
        codeOf(await follow('https://stream.example.test/a')),
        'bad-answer',
      );
      expect(rig.h.fixture.requests, hasLength(4));
    });

    test('three redirects are followed', () async {
      rig.h.fixture.redirect('/a', '/b');
      rig.h.fixture.redirect('/b', '/c');
      rig.h.fixture.redirect('/c', '/d');
      final open = rig.opened(await follow('https://stream.example.test/a'));
      expect(open.finalUrl.path, '/d');
      await open.handle.close();
    });

    test('a redirect without a location is a bad answer', () async {
      rig.h.fixture.status(0, 302);
      expect(
        codeOf(await follow('https://stream.example.test/a')),
        'bad-answer',
      );
    });

    test('an unparsable location is a bad answer', () async {
      rig.h.fixture.status(0, 302, {'location': 'https://[bad'});
      expect(
        codeOf(await follow('https://stream.example.test/a')),
        'bad-answer',
      );
    });
  });
}
