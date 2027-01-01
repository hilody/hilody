import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/data/translation/translate_runner.dart';
import 'package:hilody/src/lyrics/domain/translation/translation_failure.dart';
import 'package:hilody/src/plugins/data/run/plugin_pauses.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';

import '../../support/fake_plugin_runner.dart';

const _id = 'plugin-a';
final _now = DateTime.utc(2026, 11, 24, 12);

FetchFailureInfo _f(FetchFailureKind k, [Duration? retry]) =>
    FetchFailureInfo(kind: k, retryAfter: retry);

const _net = FetchFailureKind.network;
const _blocked = FetchFailureKind.blockedHost;
const _consent = FetchFailureKind.notConsented;
const _badReq = FetchFailureKind.invalidRequest;
const _badResp = FetchFailureKind.invalidResponse;

final _fetches = <FetchFailureInfo?>[null, _f(_net), _f(_blocked), _f(_badReq)];

String _fail(TranslationFailure f) => switch (f) {
  RateLimited(:final until) =>
    'rateLimited@${until.difference(_now).inSeconds}',
  NetworkFailure() => 'network',
  ServerFailure() => 'server',
  InvalidResponse() => 'invalidResponse',
  BadKey() => 'badKey',
  Quota() => 'quota',
  _ => f.runtimeType.toString(),
};

String _enc(ChunkResult r) => switch (r) {
  ChunkFailed(:final failure) => _fail(failure),
  ChunkDone() => 'done',
  ChunkCancelled() => 'cancelled',
  ChunkRequeue(:final reason) => 'requeue:${reason.name}',
};

void main() {
  late FakePluginRunner fake;
  late PluginPauses pauses;
  late TranslateRunner runner;

  setUp(() {
    fake = FakePluginRunner();
    pauses = PluginPauses(now: () => _now);
    runner = TranslateRunner(fake, pauses, now: () => _now);
  });
  tearDown(() => pauses.dispose());

  Future<String> enc(RunOutcome o) async {
    fake.answer(_id, 'translate.lines', o);
    return _enc(
      await runner.runChunk(
        installId: _id,
        lines: const ['a', 'b'],
        to: 'vi',
        timeout: const Duration(seconds: 20),
      ),
    );
  }

  // An answer the reader rejects, so the failure kept inside the run shows.
  const rejected = 'null';

  group('RunOk with a rejected answer: the failure kept inside the run', () {
    test('no fetch failure: invalidResponse', () async {
      expect(await enc(const RunOk(rejected)), 'invalidResponse');
    });

    test('a rate limit seen wins over a fetch failure', () async {
      const seen = Duration(seconds: 60);
      expect(
        await enc(const RunOk(rejected, rateLimitSeen: seen)),
        'rateLimited@60',
      );
      expect(
        await enc(RunOk(rejected, rateLimitSeen: seen, fetchFailure: _f(_net))),
        'rateLimited@60',
      );
    });

    test('each fetch failure kind', () async {
      final rows = <FetchFailureInfo, String>{
        _f(_net): 'network',
        _f(_blocked): 'server',
        _f(_consent): 'server',
        _f(_badReq): 'server',
        _f(_badResp): 'invalidResponse',
        _f(FetchFailureKind.rateLimited, const Duration(seconds: 7)):
            'rateLimited@7',
      };
      for (final e in rows.entries) {
        expect(
          await enc(RunOk(rejected, fetchFailure: e.key)),
          e.value,
          reason: '${e.key.kind}',
        );
      }
    });

    // The host never leaves an abandoned fetch on a successful run.
    test('unreachable: an abandoned fetch', () async {
      expect(
        await enc(
          RunOk(rejected, fetchFailure: _f(FetchFailureKind.abandoned)),
        ),
        'network',
      );
    });
  });

  group('RunScriptError: the script\'s own kind', () {
    // Per fetch in the order of [_fetches]: none, network, blockedHost,
    // invalidRequest.
    final rows = <RunErrorKind, List<String>>{
      RunErrorKind.rateLimited: List.filled(4, 'rateLimited@30'),
      RunErrorKind.quota: List.filled(4, 'quota'),
      RunErrorKind.network: ['server', 'network', 'server', 'server'],
      RunErrorKind.server: ['server', 'network', 'server', 'server'],
      RunErrorKind.invalidResponse: [
        'invalidResponse',
        'network',
        'server',
        'invalidResponse',
      ],
      RunErrorKind.auth: List.filled(4, 'badKey'),
      RunErrorKind.unavailable: List.filled(4, 'server'),
      RunErrorKind.unsupported: List.filled(4, 'server'),
      RunErrorKind.restricted: List.filled(4, 'server'),
      RunErrorKind.live: List.filled(4, 'server'),
    };
    test('the table has every kind', () {
      expect(rows.keys.toSet(), RunErrorKind.values.toSet());
    });

    for (final e in rows.entries) {
      test('${e.key.name} x fetch', () async {
        for (var i = 0; i < _fetches.length; i++) {
          final o = RunScriptError(
            e.key,
            'x',
            retryAfter: const Duration(seconds: 30),
            fetchFailure: _fetches[i],
          );
          expect(await enc(o), e.value[i], reason: '${_fetches[i]?.kind}');
        }
      });
    }

    test('a quota stays a quota whatever fetch failed', () async {
      for (final k in FetchFailureKind.values) {
        final o = RunScriptError(
          RunErrorKind.quota,
          'x',
          fetchFailure: _f(k, const Duration(seconds: 9)),
        );
        expect(await enc(o), 'quota', reason: '$k');
      }
    });

    test(
      'a script server error with a rateLimited fetch stays server',
      () async {
        final o = RunScriptError(
          RunErrorKind.server,
          'x',
          fetchFailure: _f(FetchFailureKind.rateLimited),
        );
        expect(await enc(o), 'server');
      },
    );

    // The host cannot leave an abandoned fetch on a script error.
    test('unreachable: network with an abandoned fetch', () async {
      final o = RunScriptError(
        RunErrorKind.network,
        'x',
        fetchFailure: _f(FetchFailureKind.abandoned),
      );
      expect(await enc(o), 'server');
    });
  });

  group('RunFailed: reason x fetch', () {
    final rows = <RunFailReason, String>{
      RunFailReason.timeout: 'network',
      RunFailReason.memory: 'invalidResponse',
      RunFailReason.stack: 'invalidResponse',
      RunFailReason.outputTooLarge: 'invalidResponse',
      RunFailReason.internal: 'server',
    };
    test('the table has every reason', () {
      expect(rows.keys.toSet(), RunFailReason.values.toSet());
    });

    for (final e in rows.entries) {
      test(e.key.name, () async {
        for (final fetch in [..._fetches, _f(_badResp)]) {
          expect(
            await enc(RunFailed(e.key, fetchFailure: fetch)),
            e.value,
            reason: '${fetch?.kind}',
          );
        }
      });
    }

    // The one reachable abandoned result: the host's deadline.
    test('timeout with an abandoned fetch', () async {
      final o = RunFailed(
        RunFailReason.timeout,
        fetchFailure: _f(FetchFailureKind.abandoned),
      );
      expect(await enc(o), 'network');
    });
  });
}
