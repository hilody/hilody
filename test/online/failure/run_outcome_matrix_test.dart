import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody/src/online/domain/failure/run_outcome_failures.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';

String _fail(OnlineFailure f) =>
    '${f.kind.name}${f.retryAfter == null ? '' : '@${f.retryAfter!.inSeconds}'}';

String _enc(RunOutcome o, [OnlineScriptRole role = OnlineScriptRole.page]) =>
    switch (decideOnlineRun(o, role: role)) {
      OnlineRunData(:final sticky) =>
        'data/${sticky == null ? '-' : _fail(sticky)}',
      OnlineRunFailed(:final failure) => _fail(failure),
      OnlineRunAbandoned() => 'abandoned',
    };

FetchFailureInfo _f(FetchFailureKind k, [Duration? retry]) =>
    FetchFailureInfo(kind: k, retryAfter: retry);

const _net = FetchFailureKind.network;
const _blocked = FetchFailureKind.blockedHost;
const _consent = FetchFailureKind.notConsented;
const _badReq = FetchFailureKind.invalidRequest;
const _badResp = FetchFailureKind.invalidResponse;

/// Order of the expected rows: none, network, blockedHost, notConsented,
/// invalidRequest, invalidResponse.
final _fetches = <FetchFailureInfo?>[
  null,
  _f(_net),
  _f(_blocked),
  _f(_consent),
  _f(_badReq),
  _f(_badResp),
];

void main() {
  group('RunOk: the failure kept for an empty answer', () {
    String sticky(RunOk ok) => _enc(ok);

    test('nothing seen', () {
      expect(sticky(const RunOk('[]')), 'data/-');
    });

    test('a rate limit seen wins over a fetch failure', () {
      const seen = Duration(seconds: 60);
      expect(
        sticky(RunOk('[]', rateLimitSeen: seen, fetchFailure: _f(_net))),
        'data/rateLimited@60',
      );
    });

    test('each fetch failure kind', () {
      final rows = <FetchFailureInfo, String>{
        _f(_net): 'data/network',
        _f(_blocked): 'data/blockedHost',
        _f(_consent): 'data/server',
        _f(_badReq): 'data/server',
        _f(_badResp): 'data/invalidOutput',
        _f(FetchFailureKind.rateLimited, const Duration(seconds: 7)):
            'data/rateLimited@7',
      };
      for (final e in rows.entries) {
        expect(sticky(RunOk('[]', fetchFailure: e.key)), e.value);
      }
    });

    // The host never leaves an abandoned fetch on a successful run.
    test('unreachable: an abandoned fetch', () {
      expect(
        sticky(RunOk('[]', fetchFailure: _f(FetchFailureKind.abandoned))),
        'data/timeout',
      );
    });
  });

  group('RunScriptError: the script\'s own kind', () {
    final rows = <RunErrorKind, List<String>>{
      RunErrorKind.rateLimited: List.filled(6, 'rateLimited@30'),
      RunErrorKind.quota: List.filled(6, 'rateLimited@30'),
      RunErrorKind.network: [
        'server',
        'network',
        'blockedHost',
        'server',
        'server',
        'server',
      ],
      RunErrorKind.server: [
        'server',
        'network',
        'blockedHost',
        'server',
        'server',
        'server',
      ],
      RunErrorKind.invalidResponse: [
        'invalidOutput',
        'network',
        'blockedHost',
        'invalidOutput',
        'invalidOutput',
        'invalidOutput',
      ],
      RunErrorKind.unavailable: List.filled(6, 'gone'),
      RunErrorKind.unsupported: List.filled(6, 'unsupported'),
      RunErrorKind.restricted: List.filled(6, 'restricted'),
      RunErrorKind.live: List.filled(6, 'live'),
    };

    for (final e in rows.entries) {
      test('${e.key.name} x fetch', () {
        for (var i = 0; i < _fetches.length; i++) {
          final o = RunScriptError(
            e.key,
            'x',
            retryAfter: const Duration(seconds: 30),
            fetchFailure: _fetches[i],
          );
          expect(_enc(o), e.value[i], reason: '${_fetches[i]?.kind}');
        }
      });
    }

    test('auth reads by the script role', () {
      for (final f in _fetches) {
        final o = RunScriptError(RunErrorKind.auth, 'x', fetchFailure: f);
        expect(_enc(o), 'authFailed');
        expect(_enc(o, OnlineScriptRole.stream), 'authRequired');
      }
    });

    // The host produces no rateLimited fetch: the script's own kind decides.
    test('unreachable: a rateLimited fetch inside a script error', () {
      final seen = _f(FetchFailureKind.rateLimited, const Duration(seconds: 9));
      expect(
        _enc(RunScriptError(RunErrorKind.server, 'x', fetchFailure: seen)),
        'server',
      );
      expect(
        _enc(
          RunScriptError(
            RunErrorKind.quota,
            'x',
            retryAfter: const Duration(seconds: 30),
            fetchFailure: seen,
          ),
        ),
        'rateLimited@30',
      );
    });

    // The host cannot leave an abandoned fetch on a script error.
    test('unreachable: an abandoned fetch inside a script error', () {
      final o = RunScriptError(
        RunErrorKind.network,
        'x',
        fetchFailure: _f(FetchFailureKind.abandoned),
      );
      expect(_enc(o), 'server');
    });
  });

  group('RunFailed: reason x fetch', () {
    // Only a network fetch turns a timeout into "network".
    final timeout = [
      'timeout',
      'network',
      'timeout',
      'timeout',
      'timeout',
      'timeout',
    ];
    final rows = <RunFailReason, List<String>>{
      RunFailReason.timeout: timeout,
      RunFailReason.memory: List.filled(6, 'invalidOutput'),
      RunFailReason.stack: List.filled(6, 'invalidOutput'),
      RunFailReason.outputTooLarge: List.filled(6, 'invalidOutput'),
      RunFailReason.internal: List.filled(6, 'internal'),
    };
    test('the table has every reason', () {
      expect(rows.keys.toSet(), RunFailReason.values.toSet());
    });

    for (final e in rows.entries) {
      test(e.key.name, () {
        for (var i = 0; i < _fetches.length; i++) {
          expect(
            _enc(RunFailed(e.key, fetchFailure: _fetches[i])),
            e.value[i],
            reason: '${_fetches[i]?.kind}',
          );
        }
      });
    }

    // The one reachable abandoned result: the host's deadline.
    test('timeout with an abandoned fetch stays a timeout', () {
      final o = RunFailed(
        RunFailReason.timeout,
        fetchFailure: _f(FetchFailureKind.abandoned),
      );
      expect(_enc(o), 'timeout');
    });
  });
}
