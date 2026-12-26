import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/online/data/proxy/upstream_fetch.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';

import 'support/follow_rig.dart';
import 'support/proxy_harness.dart';

void main() {
  final rig = FollowRig()..install();
  final (follow, codeOf) = (rig.follow, rig.codeOf);
  group('openFollowing', () {
    test(
      'trusts only the test certificate: another name fails as network',
      () async {
        final result = await follow('https://nocert.example.test/a');
        final failure = (result as Err<UpstreamOpen, RemoteFailure?>).error;
        expect(failure?.kind, RemoteFailureKind.offline);
        expect(rig.h.fixture.requests, isEmpty);
      },
    );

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

    test('follows a 302 to a declared host with the same range', () async {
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

    test('follows redirects through undeclared hosts without keys', () async {
      rig.h.fixture.redirect('/a', 'https://cdn.example.test/b');
      rig.h.fixture.redirect('/b', 'https://other.example.test/c');
      final open = rig.opened(
        await follow(
          'https://stream.example.test/a',
          headers: pluginSecrets,
          site: streamOnlySite,
        ),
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
      final open = rig.opened(
        await follow('https://stream.example.test/a', site: streamOnlySite),
      );
      expect(open.finalUrl.host, 'lan.example.test');
      expect(rig.h.fixture.requests, hasLength(2));
      await open.handle.close();
    });

    test('a redirect to plain http sends nothing more', () async {
      rig.h.fixture.redirect('/a', 'http://cdn.example.test/b');
      expect(
        codeOf(await follow('https://stream.example.test/a')),
        'redirect-blocked',
      );
      expect(rig.h.fixture.requests, hasLength(1));
    });

    test('a first URL that is refused is blocked-host', () async {
      expect(
        codeOf(await follow('https://evil.example.test/a')),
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
