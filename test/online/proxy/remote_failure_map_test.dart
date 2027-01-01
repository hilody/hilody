import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/data/stream_proxy/proxy_refusal.dart';
import 'package:hilody/src/online/data/proxy/remote_failure_map.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody/src/playback/domain/playback_notice.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';
import 'package:hilody/src/plugins/data/net/plugin_http.dart';

final _now = DateTime.utc(2026, 11, 29, 12);
const _id = 'plugin-0123456789abcdef0123456789abcdef';

RemoteFailure _online(OnlineFailure f) =>
    failureOfOnline(f, installId: _id, sourceName: 'Src', now: _now);

void expectFailure(
  RemoteFailure f,
  RemoteFailureKind kind, {
  RemoteFailureCause? cause,
  String? code,
}) {
  expect(f.kind, kind);
  expect(f.cause, cause);
  expect(f.code, code);
  expect(f.installId, _id);
  expect(f.sourceName, 'Src');
}

void main() {
  group('online kinds', () {
    final table =
        <OnlineFailureKind, (RemoteFailureKind, RemoteFailureCause?, String?)>{
          OnlineFailureKind.gone: (
            RemoteFailureKind.track,
            RemoteFailureCause.gone,
            null,
          ),
          OnlineFailureKind.unsupported: (
            RemoteFailureKind.track,
            RemoteFailureCause.formatUnsupported,
            'format-unsupported',
          ),
          // One track's failure: the queue goes on, the source is not stopped.
          OnlineFailureKind.restricted: (
            RemoteFailureKind.track,
            RemoteFailureCause.restricted,
            null,
          ),
          OnlineFailureKind.live: (
            RemoteFailureKind.track,
            RemoteFailureCause.live,
            null,
          ),
          OnlineFailureKind.invalidOutput: (
            RemoteFailureKind.track,
            RemoteFailureCause.other,
            null,
          ),
          OnlineFailureKind.noScript: (
            RemoteFailureKind.track,
            RemoteFailureCause.other,
            null,
          ),
          OnlineFailureKind.blockedHost: (
            RemoteFailureKind.track,
            RemoteFailureCause.linkRefused,
            'blocked-host',
          ),
          OnlineFailureKind.pluginMissing: (
            RemoteFailureKind.sourceRemoved,
            null,
            null,
          ),
          OnlineFailureKind.needsConfig: (
            RemoteFailureKind.needsConfig,
            null,
            null,
          ),
          OnlineFailureKind.authRequired: (
            RemoteFailureKind.authRequired,
            null,
            null,
          ),
          OnlineFailureKind.authFailed: (
            RemoteFailureKind.authRequired,
            null,
            null,
          ),
          OnlineFailureKind.busy: (RemoteFailureKind.busy, null, null),
          OnlineFailureKind.timeout: (RemoteFailureKind.busy, null, null),
          OnlineFailureKind.pluginChanged: (RemoteFailureKind.busy, null, null),
          OnlineFailureKind.server: (RemoteFailureKind.busy, null, null),
          OnlineFailureKind.internal: (RemoteFailureKind.busy, null, null),
          OnlineFailureKind.network: (RemoteFailureKind.offline, null, null),
          OnlineFailureKind.insecure: (
            RemoteFailureKind.track,
            RemoteFailureCause.insecure,
            codeTls,
          ),
        };

    for (final kind in OnlineFailureKind.values) {
      if (kind == OnlineFailureKind.rateLimited ||
          kind == OnlineFailureKind.paused) {
        continue;
      }
      test(kind.name, () {
        final row = table[kind];
        expect(row, isNotNull, reason: 'table row for ${kind.name}');
        expectFailure(
          _online(OnlineFailure(kind)),
          row!.$1,
          cause: row.$2,
          code: row.$3,
        );
      });
    }

    test('rateLimited uses retryAfter, else 60 s', () {
      final a = _online(
        const OnlineFailure(
          OnlineFailureKind.rateLimited,
          retryAfter: Duration(seconds: 30),
        ),
      );
      expect(a.kind, RemoteFailureKind.rateLimited);
      expect(a.until, _now.add(const Duration(seconds: 30)));
      expect(a.pauseLength, const Duration(seconds: 30));
      final b = _online(const OnlineFailure(OnlineFailureKind.rateLimited));
      expect(b.until, _now.add(const Duration(seconds: 60)));
      expect(b.pauseLength, const Duration(seconds: 60));
    });

    test('paused keeps until, pauseLength is at least 1 s', () {
      final until = _now.add(const Duration(minutes: 5));
      final a = _online(OnlineFailure(OnlineFailureKind.paused, until: until));
      expect(a.until, until);
      expect(a.pauseLength, const Duration(minutes: 5));
      final b = _online(OnlineFailure(OnlineFailureKind.paused, until: _now));
      expect(b.pauseLength, const Duration(seconds: 1));
    });
  });

  group('http failures', () {
    RemoteFailure? http(PluginHttpFailure f, {bool hop = false}) =>
        failureOfHttp(f, installId: _id, sourceName: 'Src', onHop: hop);

    test('unreachable is offline with its own code', () {
      expectFailure(
        http(PluginHttpFailure.unreachable)!,
        RemoteFailureKind.offline,
        code: codeUnreachable,
      );
      expect(http(PluginHttpFailure.network)!.code, isNull);
    });

    test('network and a connect timeout are offline', () {
      expectFailure(
        http(PluginHttpFailure.network)!,
        RemoteFailureKind.offline,
      );
      expectFailure(
        http(PluginHttpFailure.connectTimeout)!,
        RemoteFailureKind.offline,
      );
    });

    test('a timeout after connect is busy timeout', () {
      expectFailure(
        http(PluginHttpFailure.timeout)!,
        RemoteFailureKind.busy,
        code: 'timeout',
      );
    });

    test('blocked address, on a hop too', () {
      expectFailure(
        http(PluginHttpFailure.blockedAddress)!,
        RemoteFailureKind.track,
        cause: RemoteFailureCause.linkRefused,
        code: 'blocked-address',
      );
      expectFailure(
        http(PluginHttpFailure.blockedAddress, hop: true)!,
        RemoteFailureKind.track,
        cause: RemoteFailureCause.linkRefused,
        code: 'redirect-address',
      );
    });

    test('tooLarge is a bad answer', () {
      expectFailure(
        http(PluginHttpFailure.tooLarge)!,
        RemoteFailureKind.track,
        cause: RemoteFailureCause.other,
        code: 'bad-answer',
      );
    });

    test('cancelled records nothing', () {
      expect(http(PluginHttpFailure.cancelled), isNull);
    });
  });
}
