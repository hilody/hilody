import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/online/data/proxy/upstream_fetch.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';

import 'package:hilody/src/playback/data/stream_proxy/proxy_limits.dart';
import 'package:hilody/src/plugins/data/net/plugin_http.dart';

import 'package:hilody_source_api/testing.dart' show proxyTrustContext;

import '../../plugins/net/net_test_support.dart';
import '../../support/async_settle.dart';
import 'support/follow_rig.dart';
import 'support/proxy_harness.dart';
import 'support/proxy_net.dart';

void main() {
  final rig = FollowRig()..install();
  final follow = rig.follow;
  group('openFollowing deadline, cancel and headers', () {
    test(
      'one deadline covers the chain and the stalled hop is closed',
      () async {
        rig.h.fixture.redirect('/a', '/b');
        rig.h.fixture.holdHead = Completer<void>();
        rig.h.fixture.holdFromIndex = 1;
        final watch = Stopwatch()..start();
        final pending = follow(
          'https://stream.example.test/a',
          deadline: const Duration(seconds: 3),
        );
        // The second hop must be held at the fixture before the deadline.
        await until(
          () => rig.h.fixture.requests.length >= 2,
          timeout: const Duration(seconds: 3),
          what: 'the second hop to be held at the fixture',
        );
        final result = await pending;
        final failure = (result as Err<UpstreamOpen, RemoteFailure?>).error;
        expect(failure?.kind, RemoteFailureKind.busy);
        expect(failure?.code, 'timeout');
        expect(watch.elapsed, greaterThanOrEqualTo(const Duration(seconds: 3)));
        expect(watch.elapsed, lessThan(const Duration(seconds: 8)));
        expect(rig.h.fixture.requests, hasLength(2));
        expect(await rig.h.settledSockets(), 0);
      },
    );

    test('cancel mid-chain returns no handle and drops the socket', () async {
      rig.h.fixture.redirect('/a', '/b');
      rig.h.fixture.holdHead = Completer<void>();
      rig.h.fixture.holdFromIndex = 1;
      final cancel = CancelToken();
      final pending = follow('https://stream.example.test/a', cancel: cancel);
      await until(
        () => rig.h.fixture.requests.length >= 2,
        what: 'the second hop to be held at the fixture',
      );
      cancel.cancel();
      final result = await pending;
      expect((result as Err<UpstreamOpen, RemoteFailure?>).error, isNull);
      expect(await rig.h.settledSockets(), 0);
    });

    test('a token cancelled before the call sends nothing', () async {
      final cancel = CancelToken()..cancel();
      final result = await follow(
        'https://stream.example.test/a',
        cancel: cancel,
      );
      expect((result as Err<UpstreamOpen, RemoteFailure?>).error, isNull);
      expect(rig.h.fixture.requests, isEmpty);
    });

    test('a cross-host hop strips plugin keys at the fixture', () async {
      rig.h.fixture.redirect('/a', 'https://cdn.example.test/b');
      final open = rig.opened(
        await follow('https://stream.example.test/a', headers: pluginSecrets),
      );
      final first = rig.h.fixture.requests[0].headers;
      final second = rig.h.fixture.requests[1].headers;
      expect(first['x-api-key'], 'key-value-1');
      for (final name in [
        'x-api-key',
        'x-auth-token',
        'api_key',
        'authorization',
        'cookie',
      ]) {
        expect(second.containsKey(name), isFalse, reason: name);
      }
      expect(second['accept-language'], 'en');
      expect(open.headersUsed.containsKey('cookie'), isFalse);
      await open.handle.close();
    });

    test('a chain that returns to the first host stays stripped', () async {
      rig.h.fixture.redirect('/a', 'https://cdn.example.test/b');
      rig.h.fixture.redirect('/b', 'https://stream.example.test/c');
      final open = rig.opened(
        await follow('https://stream.example.test/a', headers: pluginSecrets),
      );
      expect(rig.h.fixture.requests, hasLength(3));
      expect(
        rig.h.fixture.requests[2].headers.containsKey('x-api-key'),
        isFalse,
      );
      expect(
        rig.h.fixture.requests[2].headers.containsKey('authorization'),
        isFalse,
      );
      await open.handle.close();
    });

    test('the same host on another port is another origin', () async {
      rig.h.fixture.redirect('/a', 'https://stream.example.test:9000/b');
      final open = rig.opened(
        await follow('https://stream.example.test/a', headers: pluginSecrets),
      );
      final second = rig.h.fixture.requests[1].headers;
      expect(second.containsKey('authorization'), isFalse);
      expect(second.containsKey('cookie'), isFalse);
      await open.handle.close();
    });

    test('a same-host redirect keeps every header', () async {
      rig.h.fixture.redirect('/a', '/b');
      final open = rig.opened(
        await follow('https://stream.example.test/a', headers: pluginSecrets),
      );
      expect(rig.h.fixture.requests[1].headers['x-api-key'], 'key-value-1');
      expect(rig.h.fixture.requests[1].headers['cookie'], 'sid=secret-cookie');
      await open.handle.close();
    });

    test(
      'a connected upstream that sends no head is busy, not offline',
      () async {
        rig.h.fixture.holdHead = Completer<void>();
        final result = await follow(
          'https://stream.example.test/a',
          deadline: const Duration(milliseconds: 1500),
        );
        final failure = (result as Err<UpstreamOpen, RemoteFailure?>).error;
        expect(failure?.kind, RemoteFailureKind.busy);
      },
    );

    test('a spent request budget refuses before any request', () async {
      final result = await rig.followWith(
        'https://stream.example.test/a',
        takeRequest: () => false,
      );
      expect(rig.codeOf(result), 'bad-answer');
      expect(rig.h.fixture.requests, isEmpty);
    });

    test('a redirect target that is not allowed is refused', () async {
      for (final to in [
        'http://cdn.example.test/b',
        'http://192.168.1.5/b',
        'https://u:p@cdn.example.test/b',
        'ftp://cdn.example.test/b',
        'https://cdn.example.test:0/b',
      ]) {
        rig.h.fixture.redirect('/a', to);
        expect(
          rig.codeOf(await follow('https://stream.example.test/a')),
          'redirect-blocked',
          reason: to,
        );
      }
    });

    test('a connect timeout is offline', () async {
      final client = PluginHttpClient(
        resolver: FakeResolver(proxyHosts).call,
        dialer: HangingDialer().call,
        context: proxyTrustContext(),
        connectLimit: const Duration(milliseconds: 200),
      );
      final result = await openFollowing(
        Uri.parse('https://stream.example.test/a'),
        const {},
        (start: 0, end: 99),
        site: testSite,
        headerOrigin: 'https://stream.example.test',
        client: client,
        limits: const ProxyLimits(),
        deadline: const Duration(seconds: 5),
        cancel: CancelToken(),
      );
      final failure = (result as Err<UpstreamOpen, RemoteFailure?>).error;
      expect(failure?.kind, RemoteFailureKind.offline);
    });
  });
}
