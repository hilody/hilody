import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/data/online/source_run.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';

String _fail(SourceFailed<Never> f) =>
    '${f.kind.name}${f.retryAfter == null ? '' : '@${f.retryAfter!.inSeconds}'}';

String _enc(RunDecision d) => switch (d) {
  DecisionData(:final sticky) => 'data/${sticky == null ? '-' : _fail(sticky)}',
  DecisionFailed(:final failure) => _fail(failure),
  DecisionSkipped(:final reason) => 'skip:${reason.name}',
  DecisionAbandoned() => 'abandoned',
};

FetchFailureInfo _f(FetchFailureKind k, [Duration? retry]) =>
    FetchFailureInfo(kind: k, retryAfter: retry);

const _net = FetchFailureKind.network;
const _blocked = FetchFailureKind.blockedHost;
const _consent = FetchFailureKind.notConsented;
const _badReq = FetchFailureKind.invalidRequest;
const _badResp = FetchFailureKind.invalidResponse;

/// The fetch states a script error / failed run is tried with, in the order
/// of the expected rows.
final _fetches = <FetchFailureInfo?>[null, _f(_net), _f(_blocked), _f(_badReq)];

void main() {
  group('RunOk: the failure kept for an empty answer', () {
    String sticky(RunOk ok) => _enc(decideRun(ok));

    test('no fetch failure, no rate limit', () {
      expect(sticky(const RunOk('[]')), 'data/-');
    });

    test('a rate limit seen wins over a fetch failure', () {
      const seen = Duration(seconds: 60);
      expect(
        sticky(const RunOk('[]', rateLimitSeen: seen)),
        'data/rateLimited@60',
      );
      expect(
        sticky(RunOk('[]', rateLimitSeen: seen, fetchFailure: _f(_net))),
        'data/rateLimited@60',
      );
    });

    test('each fetch failure kind', () {
      final rows = <FetchFailureInfo, String>{
        _f(_net): 'data/network',
        _f(_blocked): 'data/server',
        _f(_consent): 'data/server',
        _f(_badReq): 'data/server',
        _f(_badResp): 'data/invalid',
        _f(FetchFailureKind.rateLimited, const Duration(seconds: 7)):
            'data/rateLimited@7',
      };
      for (final e in rows.entries) {
        expect(
          sticky(RunOk('[]', fetchFailure: e.key)),
          e.value,
          reason: '${e.key.kind}',
        );
      }
    });

    // The host never leaves an abandoned fetch on a successful run.
    test('unreachable: an abandoned fetch', () {
      expect(
        sticky(RunOk('[]', fetchFailure: _f(FetchFailureKind.abandoned))),
        'data/network',
      );
    });
  });

  group('RunScriptError: the script\'s own kind', () {
    // Expected per fetch in the order of [_fetches]: none, network,
    // blockedHost, invalidRequest.
    final rows = <RunErrorKind, List<String>>{
      RunErrorKind.rateLimited: List.filled(4, 'rateLimited@30'),
      RunErrorKind.quota: List.filled(4, 'rateLimited@30'),
      RunErrorKind.network: ['server', 'network', 'server', 'server'],
      RunErrorKind.server: ['server', 'network', 'server', 'server'],
      RunErrorKind.invalidResponse: ['invalid', 'network', 'server', 'invalid'],
      RunErrorKind.auth: List.filled(4, 'server'),
      RunErrorKind.unavailable: List.filled(4, 'server'),
      RunErrorKind.unsupported: List.filled(4, 'server'),
      RunErrorKind.restricted: List.filled(4, 'server'),
      RunErrorKind.live: List.filled(4, 'server'),
    };
    test('the table has every kind', () {
      expect(rows.keys.toSet(), RunErrorKind.values.toSet());
    });

    for (final e in rows.entries) {
      test('${e.key.name} x fetch', () {
        for (var i = 0; i < _fetches.length; i++) {
          final o = RunScriptError(
            e.key,
            'x',
            retryAfter: const Duration(seconds: 30),
            fetchFailure: _fetches[i],
          );
          expect(
            _enc(decideRun(o)),
            e.value[i],
            reason: '${_fetches[i]?.kind}',
          );
        }
      });
    }

    test('a quota stays a rate limit whatever fetch failed', () {
      for (final k in FetchFailureKind.values) {
        final o = RunScriptError(
          RunErrorKind.quota,
          'x',
          retryAfter: const Duration(seconds: 30),
          fetchFailure: _f(k, const Duration(seconds: 9)),
        );
        expect(_enc(decideRun(o)), 'rateLimited@30', reason: '$k');
      }
    });

    test('a script server error with a rateLimited fetch stays server', () {
      final o = RunScriptError(
        RunErrorKind.server,
        'x',
        fetchFailure: _f(FetchFailureKind.rateLimited),
      );
      expect(_enc(decideRun(o)), 'server');
    });

    // The host cannot leave an abandoned fetch on a script error.
    test('unreachable: network with an abandoned fetch', () {
      final o = RunScriptError(
        RunErrorKind.network,
        'x',
        fetchFailure: _f(FetchFailureKind.abandoned),
      );
      expect(_enc(decideRun(o)), 'server');
    });
  });

  group('RunFailed: reason x fetch', () {
    final rows = <RunFailReason, String>{
      RunFailReason.timeout: 'network',
      RunFailReason.memory: 'invalid',
      RunFailReason.stack: 'invalid',
      RunFailReason.outputTooLarge: 'invalid',
      RunFailReason.internal: 'server',
    };
    test('the table has every reason', () {
      expect(rows.keys.toSet(), RunFailReason.values.toSet());
    });

    for (final e in rows.entries) {
      test(e.key.name, () {
        for (final fetch in [..._fetches, _f(_badResp)]) {
          expect(
            _enc(decideRun(RunFailed(e.key, fetchFailure: fetch))),
            e.value,
            reason: '${fetch?.kind}',
          );
        }
      });
    }

    // The one reachable abandoned result: the host's deadline.
    test('timeout with an abandoned fetch', () {
      final o = RunFailed(
        RunFailReason.timeout,
        fetchFailure: _f(FetchFailureKind.abandoned),
      );
      expect(_enc(decideRun(o)), 'network');
    });
  });

  test('skip and cancel arms', () {
    expect(_enc(decideRun(const RunBusy())), 'skip:busy');
    expect(
      _enc(decideRun(const RunCancelled(RunCancelReason.caller))),
      'abandoned',
    );
    expect(
      _enc(decideRun(const RunCancelled(RunCancelReason.pluginChanged))),
      'skip:pluginChanged',
    );
  });
}
