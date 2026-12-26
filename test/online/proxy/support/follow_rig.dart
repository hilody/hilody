import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/playback/data/stream_proxy/proxy_limits.dart';
import 'package:hilody/src/online/data/proxy/upstream_fetch.dart';
import 'package:hilody/src/online/data/proxy/upstream_judge.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';

import 'proxy_harness.dart';

/// Headers a plugin might send: keys and credentials plus the allow-list.
const pluginSecrets = {
  'x-api-key': 'key-value-1',
  'x-auth-token': 'token-value-1',
  'api_key': 'key-value-2',
  'authorization': 'Bearer secret-value',
  'cookie': 'sid=secret-cookie',
  'user-agent': 'TestAgent/1',
  'accept': 'audio/*',
  'accept-language': 'en',
};

/// A fixture and a pinned client for tests of [openFollowing]. Call
/// [install] once in `main`.
class FollowRig {
  late ProxyHarness h;

  void install() {
    setUp(() async => h = await ProxyHarness.start());
    tearDown(() async {
      if (h.fixture.holdHead?.isCompleted == false) {
        h.fixture.holdHead!.complete();
      }
      await h.close();
    });
  }

  Future<UpstreamResult<UpstreamOpen>> follow(
    String url, {
    Map<String, String> headers = const {},
    Duration deadline = const Duration(seconds: 5),
    CancelToken? cancel,
    UpstreamSite site = testSite,
  }) => followWith(
    url,
    headers: headers,
    deadline: deadline,
    cancel: cancel,
    site: site,
  );

  Future<UpstreamResult<UpstreamOpen>> followWith(
    String url, {
    Map<String, String> headers = const {},
    Duration deadline = const Duration(seconds: 5),
    CancelToken? cancel,
    bool Function()? takeRequest,
    UpstreamSite site = testSite,
  }) => openFollowing(
    Uri.parse(url),
    headers,
    (start: 0, end: 99),
    site: site,
    headerOrigin: 'https://stream.example.test',
    client: h.client,
    limits: const ProxyLimits(),
    deadline: deadline,
    cancel: cancel ?? CancelToken(),
    takeRequest: takeRequest,
  );

  /// The failure code, null for a cancel, `ok` for an open handle.
  String? codeOf(UpstreamResult<UpstreamOpen> r) => switch (r) {
    Err(:final error) => error?.code,
    Ok() => 'ok',
  };

  UpstreamOpen opened(UpstreamResult<UpstreamOpen> r) =>
      (r as Ok<UpstreamOpen, Object?>).value;
}
