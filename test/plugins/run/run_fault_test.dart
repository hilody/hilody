import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/plugins/domain/run/run_fault.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';

FetchFailureInfo _f(FetchFailureKind k, [Duration? retry]) =>
    FetchFailureInfo(kind: k, retryAfter: retry);

String _enc(RunFault? f) => f == null
    ? 'none'
    : '${f.kind.name}${f.retryAfter == null ? '' : '@${f.retryAfter!.inSeconds}'}';

String _of(RunOutcome o, {bool fetchWins = false}) =>
    _enc(classifyFault(o, fetchWinsOnFailed: fetchWins));

void main() {
  group('fetch failure kind', () {
    test('each kind has its own fault', () {
      final rows = <FetchFailureKind, String>{
        FetchFailureKind.network: 'network',
        FetchFailureKind.tls: 'server',
        FetchFailureKind.abandoned: 'timeout',
        FetchFailureKind.blockedHost: 'blockedHost',
        FetchFailureKind.notConsented: 'notConsented',
        FetchFailureKind.invalidRequest: 'invalidRequest',
        FetchFailureKind.invalidResponse: 'invalidOutput',
        FetchFailureKind.rateLimited: 'rateLimited@7',
      };
      expect(rows.keys.toSet(), FetchFailureKind.values.toSet());
      for (final e in rows.entries) {
        final fault = fetchFault(_f(e.key, const Duration(seconds: 7)));
        expect(_enc(fault), e.value, reason: '${e.key}');
        expect(fault.fetch?.kind, e.key);
      }
    });
  });

  group('RunOk', () {
    test('a clean run is no fault', () {
      expect(_of(const RunOk('[]')), 'none');
    });

    test('a rate limit seen wins over a fetch failure', () {
      expect(
        _of(
          RunOk(
            '[]',
            rateLimitSeen: const Duration(seconds: 60),
            fetchFailure: _f(FetchFailureKind.network),
          ),
        ),
        'rateLimited@60',
      );
    });

    test('a fetch failure is its own fault and rides along', () {
      final fault = classifyFault(
        RunOk('[]', fetchFailure: _f(FetchFailureKind.blockedHost)),
      )!;
      expect(fault.kind, RunFaultKind.blockedHost);
      expect(fault.fetch?.kind, FetchFailureKind.blockedHost);
    });
  });

  group('RunScriptError', () {
    // Per fetch: none, network, blockedHost, invalidRequest.
    final fetches = <FetchFailureInfo?>[
      null,
      _f(FetchFailureKind.network),
      _f(FetchFailureKind.blockedHost),
      _f(FetchFailureKind.invalidRequest),
    ];
    final rows = <RunErrorKind, List<String>>{
      RunErrorKind.rateLimited: List.filled(4, 'rateLimited@30'),
      RunErrorKind.quota: List.filled(4, 'quota@30'),
      RunErrorKind.network: [
        'server@0',
        'network@0',
        'blockedHost@0',
        'server@0',
      ],
      RunErrorKind.server: [
        'server@0',
        'network@0',
        'blockedHost@0',
        'server@0',
      ],
      RunErrorKind.invalidResponse: [
        'invalidOutput@0',
        'network@0',
        'blockedHost@0',
        'invalidOutput@0',
      ],
      RunErrorKind.auth: List.filled(4, 'auth@0'),
      RunErrorKind.unavailable: List.filled(4, 'gone@0'),
      RunErrorKind.unsupported: List.filled(4, 'unsupported@0'),
      RunErrorKind.restricted: List.filled(4, 'restricted@0'),
      RunErrorKind.live: List.filled(4, 'live@0'),
    };

    test('the table has every kind', () {
      expect(rows.keys.toSet(), RunErrorKind.values.toSet());
    });

    for (final e in rows.entries) {
      test('${e.key.name} x fetch', () {
        final waits =
            e.key == RunErrorKind.rateLimited || e.key == RunErrorKind.quota;
        for (var i = 0; i < fetches.length; i++) {
          final fault = classifyFault(
            RunScriptError(
              e.key,
              'x',
              retryAfter: waits ? const Duration(seconds: 30) : null,
              fetchFailure: fetches[i],
            ),
          )!;
          final enc = '${fault.kind.name}@${fault.retryAfter?.inSeconds ?? 0}';
          expect(enc, e.value[i], reason: '${fetches[i]?.kind}');
        }
      });
    }

    test(
      'no fetch overrides a rate limit, quota, auth, gone or unsupported',
      () {
        for (final k in FetchFailureKind.values) {
          for (final kind in [
            RunErrorKind.rateLimited,
            RunErrorKind.quota,
            RunErrorKind.auth,
            RunErrorKind.unavailable,
            RunErrorKind.unsupported,
          ]) {
            final fault = classifyFault(
              RunScriptError(kind, 'x', fetchFailure: _f(k)),
            )!;
            expect(fault.kind, switch (kind) {
              RunErrorKind.rateLimited => RunFaultKind.rateLimited,
              RunErrorKind.quota => RunFaultKind.quota,
              RunErrorKind.auth => RunFaultKind.auth,
              RunErrorKind.unavailable => RunFaultKind.gone,
              _ => RunFaultKind.unsupported,
            }, reason: '$kind $k');
          }
        }
      },
    );

    test('a script server error with a rateLimited fetch stays server', () {
      expect(
        _of(
          RunScriptError(
            RunErrorKind.server,
            'x',
            fetchFailure: _f(FetchFailureKind.rateLimited),
          ),
        ),
        'server',
      );
    });
  });

  group('RunFailed', () {
    final fetches = <FetchFailureInfo?>[
      null,
      _f(FetchFailureKind.network),
      _f(FetchFailureKind.blockedHost),
      _f(FetchFailureKind.notConsented),
      _f(FetchFailureKind.invalidRequest),
      _f(FetchFailureKind.invalidResponse),
    ];

    test('default: only a socket failure turns a timeout into network', () {
      const expected = [
        'timeout',
        'network',
        'timeout',
        'timeout',
        'timeout',
        'timeout',
      ];
      for (var i = 0; i < fetches.length; i++) {
        expect(
          _of(RunFailed(RunFailReason.timeout, fetchFailure: fetches[i])),
          expected[i],
        );
      }
    });

    test('default: an abandoned fetch stays a timeout', () {
      expect(
        _of(
          RunFailed(
            RunFailReason.timeout,
            fetchFailure: _f(FetchFailureKind.abandoned),
          ),
        ),
        'timeout',
      );
    });

    test('default: the other reasons ignore the fetch', () {
      for (final f in fetches) {
        for (final e in {
          RunFailReason.memory: 'invalidOutput',
          RunFailReason.stack: 'invalidOutput',
          RunFailReason.outputTooLarge: 'invalidOutput',
          RunFailReason.internal: 'internal',
        }.entries) {
          expect(_of(RunFailed(e.key, fetchFailure: f)), e.value);
        }
      }
    });

    test('fetchWinsOnFailed: the fetch decides, whatever the reason', () {
      const expected = [
        'network',
        'network',
        'blockedHost',
        'notConsented',
        'invalidRequest',
        'invalidOutput',
      ];
      for (final reason in RunFailReason.values) {
        for (var i = 1; i < fetches.length; i++) {
          expect(
            _of(RunFailed(reason, fetchFailure: fetches[i]), fetchWins: true),
            expected[i],
            reason: '$reason ${fetches[i]?.kind}',
          );
        }
      }
    });

    test('fetchWinsOnFailed: an abandoned fetch is a timeout', () {
      expect(
        _of(
          RunFailed(
            RunFailReason.timeout,
            fetchFailure: _f(FetchFailureKind.abandoned),
          ),
          fetchWins: true,
        ),
        'timeout',
      );
    });

    test('fetchWinsOnFailed: without a fetch the default applies', () {
      expect(
        _of(const RunFailed(RunFailReason.timeout), fetchWins: true),
        'timeout',
      );
      expect(
        _of(const RunFailed(RunFailReason.memory), fetchWins: true),
        'invalidOutput',
      );
      expect(
        _of(const RunFailed(RunFailReason.internal), fetchWins: true),
        'internal',
      );
    });
  });

  test('cancel and skip outcomes are no fault', () {
    for (final o in <RunOutcome>[
      const RunCancelled(RunCancelReason.caller),
      const RunCancelled(RunCancelReason.pluginChanged),
      const RunBusy(),
      RunPaused(DateTime.utc(2026)),
      const RunNeedsConfig(['a']),
      const RunUnavailable(RunUnavailableReason.noScript),
    ]) {
      expect(classifyFault(o), isNull, reason: '$o');
      expect(classifyFault(o, fetchWinsOnFailed: true), isNull);
    }
  });
}
