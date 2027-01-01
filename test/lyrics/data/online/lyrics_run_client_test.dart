import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/data/online/lyrics_run_client.dart';
import 'package:hilody/src/lyrics/data/online/source_run.dart';
import 'package:hilody/src/plugins/domain/package/plugin_kind.dart';
import 'package:hilody/src/lyrics/domain/online/lyrics_candidate.dart';
import 'package:hilody/src/plugins/data/run/run_cancel.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';
import 'package:hilody/src/plugins/domain/run/source_lyrics_port.dart';

import '../../support/fake_plugin_runner.dart';

const _id = 'p1';

void main() {
  late FakePluginRunner runner;
  late LyricsRunClient client;
  var isolateRuns = 0;
  setUp(() {
    isolateRuns = 0;
    runner = FakePluginRunner();
    client = LyricsRunClient(
      runner,
      run: <R>(f) async {
        isolateRuns++;
        return await f();
      },
    );
  });

  Future<SourceRun<Object?>> search([String? script]) => client.searchByTags(
    _id,
    title: 'Song',
    artist: 'Artist',
    artists: const ['Artist'],
    album: null,
    duration: const Duration(seconds: 200),
  );

  Future<SourceRun<Object?>> lyrics() => client.fetchLyrics(_id, '7');

  void expectFailed(SourceRun<Object?> run, SourceFailKind kind) {
    expect(run, isA<SourceFailed<Object?>>());
    expect((run as SourceFailed).kind, kind);
  }

  group('the lyrics column of the run contract', () {
    test('a clean answer is read', () async {
      runner.answer(_id, 'lyrics.search', searchAnswer([searchItem()]));
      expect(await search(), isA<SourceOk<Object?>>());
    });

    test('empty with a failed fetch or a rate limit is a failure', () async {
      runner.answer(
        _id,
        'lyrics.search',
        const RunOk(
          '[]',
          fetchFailure: FetchFailureInfo(kind: FetchFailureKind.network),
        ),
      );
      expectFailed(await search(), SourceFailKind.network);
      runner.answer(
        _id,
        'lyrics.search',
        const RunOk('[]', rateLimitSeen: Duration(seconds: 90)),
      );
      final limited = await search() as SourceFailed;
      expect(limited.kind, SourceFailKind.rateLimited);
      expect(limited.retryAfter, const Duration(seconds: 90));
      runner.answer(
        _id,
        'lyrics.get',
        const RunOk(
          'null',
          fetchFailure: FetchFailureInfo(
            kind: FetchFailureKind.invalidResponse,
          ),
        ),
      );
      expectFailed(await lyrics(), SourceFailKind.invalid);
    });

    test('a found result with a failed fetch inside still counts', () async {
      const sticky = FetchFailureInfo(kind: FetchFailureKind.network);
      runner.answer(
        _id,
        'lyrics.search',
        RunOk(searchAnswer([searchItem()]).outputJson, fetchFailure: sticky),
      );
      expect(((await search()) as SourceOk).partial, isTrue);
      runner.answer(
        _id,
        'lyrics.get',
        RunOk(
          lyricsAnswer(plain: 'words').outputJson,
          fetchFailure: sticky,
          rateLimitSeen: const Duration(seconds: 5),
        ),
      );
      expect(((await lyrics()) as SourceOk).partial, isTrue);
      runner.answer(_id, 'lyrics.get', lyricsAnswer(plain: 'words'));
      expect(((await lyrics()) as SourceOk).partial, isFalse);
    });

    test('script errors', () async {
      final cases = {
        RunErrorKind.rateLimited: SourceFailKind.rateLimited,
        RunErrorKind.auth: SourceFailKind.server,
        RunErrorKind.quota: SourceFailKind.rateLimited,
        RunErrorKind.server: SourceFailKind.server,
        RunErrorKind.unavailable: SourceFailKind.server,
        RunErrorKind.unsupported: SourceFailKind.server,
        // A script that says "network" with no failed socket behind it is
        // the service's problem.
        RunErrorKind.network: SourceFailKind.server,
        RunErrorKind.invalidResponse: SourceFailKind.invalid,
      };
      for (final e in cases.entries) {
        runner.answer(
          _id,
          'lyrics.search',
          RunScriptError(e.key, 'x', retryAfter: const Duration(seconds: 30)),
        );
        final run = await search();
        expectFailed(run, e.value);
      }
      runner.answer(
        _id,
        'lyrics.search',
        const RunScriptError(
          RunErrorKind.rateLimited,
          'x',
          retryAfter: Duration(seconds: 30),
        ),
      );
      expect(
        ((await search()) as SourceFailed).retryAfter,
        const Duration(seconds: 30),
      );
    });

    test('failed runs', () async {
      final cases = {
        RunFailReason.timeout: SourceFailKind.network,
        RunFailReason.memory: SourceFailKind.invalid,
        RunFailReason.stack: SourceFailKind.invalid,
        RunFailReason.outputTooLarge: SourceFailKind.invalid,
        RunFailReason.internal: SourceFailKind.server,
      };
      for (final e in cases.entries) {
        runner.answer(_id, 'lyrics.search', RunFailed(e.key));
        expectFailed(await search(), e.value);
      }
    });

    test('cancelled, busy, paused, config and unavailable are skips', () async {
      runner.answer(
        _id,
        'lyrics.search',
        const RunCancelled(RunCancelReason.caller),
      );
      expect(await search(), isA<SourceAbandoned<Object?>>());
      final skips = <RunOutcome, SourceSkip>{
        const RunCancelled(RunCancelReason.pluginChanged):
            SourceSkip.pluginChanged,
        const RunBusy(): SourceSkip.busy,
        RunPaused(DateTime.utc(2026)): SourceSkip.paused,
        const RunNeedsConfig(['Token']): SourceSkip.needsConfig,
        const RunUnavailable(RunUnavailableReason.notInstalled):
            SourceSkip.unavailable,
        const RunUnavailable(RunUnavailableReason.noScript):
            SourceSkip.unavailable,
      };
      for (final e in skips.entries) {
        runner.answer(_id, 'lyrics.search', e.key);
        final run = await search();
        expect(run, isA<SourceSkipped<Object?>>());
        expect((run as SourceSkipped).reason, e.value);
      }
      runner.answer(_id, 'lyrics.search', RunPaused(DateTime.utc(2027)));
      expect(((await search()) as SourceSkipped).until, DateTime.utc(2027));
    });
  });

  group('bad output', () {
    test('is a failure, reported by reason only, never by its text', () async {
      runner.answer(_id, 'lyrics.search', const RunOk('{"secret": "tok-123"}'));
      expectFailed(await search(), SourceFailKind.invalid);
      runner.answer(_id, 'lyrics.get', const RunOk('"tok-456"'));
      expectFailed(await lyrics(), SourceFailKind.invalid);
      expect(runner.rejectedOutputs, hasLength(2));
      for (final (_, _, reason) in runner.rejectedOutputs) {
        expect(reason, isNot(contains('tok-')));
      }
    });

    test('dropped items are reported, the valid ones used', () async {
      runner.answer(
        _id,
        'lyrics.search',
        searchAnswer([
          searchItem(),
          {'id': '2'},
        ]),
      );
      final run = await search() as SourceOk;
      expect((run.value as dynamic).candidates, hasLength(1));
      expect(runner.rejectedOutputs, hasLength(1));
      expect(runner.rejectedOutputs.single.$2, 'lyrics.search');
    });

    test('large output is parsed through the isolate runner', () async {
      runner.answer(_id, 'lyrics.get', lyricsAnswer(plain: 'x\n' * 10000));
      expect(await lyrics(), isA<SourceOk<Object?>>());
      expect(isolateRuns, 1);
      runner.answer(_id, 'lyrics.get', lyricsAnswer(plain: 'small'));
      await lyrics();
      expect(isolateRuns, 1);
    });
  });

  group('what a plugin receives', () {
    test('only tags for a lookup, a missing tag is null', () async {
      runner.answer(_id, 'lyrics.search', searchAnswer([]));
      await client.searchByTags(
        _id,
        title: 'Song',
        artist: 'Artist',
        artists: const [],
        album: null,
        duration: const Duration(seconds: 200),
      );
      final call = runner.calls.single;
      expect(call.script, 'lyrics.search');
      expect(call.input, {
        'title': 'Song',
        'artist': 'Artist',
        'artists': null,
        'album': null,
        'durationMs': 200000,
      });
      expect(call.timeout, const Duration(seconds: 30));
      expect(call.kinds, {PluginKind.lyrics});
    });

    test('the manual search sends the text only, a fetch the id', () async {
      runner.answer(_id, 'lyrics.search', searchAnswer([]));
      runner.answer(_id, 'lyrics.get', lyricsAnswer(plain: 'w'));
      await client.searchByText(_id, 'artist song');
      await client.fetchLyrics(_id, '42');
      expect(runner.calls[0].input, {'text': 'artist song'});
      expect(runner.calls[1].script, 'lyrics.get');
      expect(runner.calls[1].input, {'id': '42'});
      // Both may ask for the plugin's web sign-in.
      expect(runner.calls.map((c) => c.webSession), [true, true]);
    });
  });
  group('lyrics of a streaming plugin', () {
    late _ScriptedPort port;
    late LyricsRunClient source;
    setUp(() {
      port = _ScriptedPort();
      source = LyricsRunClient(runner, sourceLyrics: port);
    });

    Future<SourceRun<LyricsBody?>> fetch() =>
        source.fetchSourceLyrics(_id, 'track', account: 'acc');

    LyricsBody? body(SourceRun<LyricsBody?> run) =>
        (run as SourceOk<LyricsBody?>).value;

    test('the port gets the install, the item and the account', () async {
      final cancel = RunCancel();
      await source.fetchSourceLyrics(
        _id,
        'track',
        account: 'acc',
        cancel: cancel,
      );
      expect(port.asked, [(_id, 'track', 'acc', cancel)]);
      expect(runner.calls, isEmpty);
    });

    test('null is no lyrics', () async {
      port.outcome = lyricsAnswer();
      expect(body(await fetch()), isNull);
    });

    test('instrumental, lrc and txt are read', () async {
      port.outcome = lyricsAnswer(instrumental: true);
      expect(body(await fetch())!.instrumental, isTrue);
      port.outcome = lyricsAnswer(synced: '[00:01.00]hi');
      expect(body(await fetch())!.syncedLrc, contains('hi'));
      port.outcome = lyricsAnswer(plain: 'words');
      expect(body(await fetch())!.plain, 'words');
    });

    test('an output the reader rejects is invalid and reported', () async {
      port.outcome = const RunOk('{"data": 5}');
      expectFailed(await fetch(), SourceFailKind.invalid);
      expect(runner.rejectedOutputs.single.$1, _id);
      expect(runner.rejectedOutputs.single.$2, 'music.lyrics');
    });

    test(
      'null with a failed fetch inside is a failure, not no lyrics',
      () async {
        port.outcome = const RunOk(
          'null',
          fetchFailure: FetchFailureInfo(kind: FetchFailureKind.network),
        );
        expectFailed(await fetch(), SourceFailKind.network);
      },
    );

    test('unsupported, unavailable and live errors are no lyrics', () async {
      for (final kind in [
        RunErrorKind.unsupported,
        RunErrorKind.unavailable,
        RunErrorKind.live,
      ]) {
        port.outcome = RunScriptError(kind, 'x');
        final run = await fetch();
        expect(run, isA<SourceOk<LyricsBody?>>(), reason: '$kind');
        expect(body(run), isNull, reason: '$kind');
      }
    });

    test('other script errors are failures', () async {
      final cases = {
        RunErrorKind.auth: SourceFailKind.server,
        // A failure, not "no lyrics": the item may be open to the user later.
        RunErrorKind.restricted: SourceFailKind.server,
        RunErrorKind.server: SourceFailKind.server,
        RunErrorKind.rateLimited: SourceFailKind.rateLimited,
        RunErrorKind.quota: SourceFailKind.rateLimited,
        RunErrorKind.invalidResponse: SourceFailKind.invalid,
      };
      for (final e in cases.entries) {
        port.outcome = RunScriptError(e.key, 'x');
        expectFailed(await fetch(), e.value);
      }
    });

    test('a failed run is not no lyrics', () async {
      port.outcome = const RunFailed(RunFailReason.timeout);
      expectFailed(await fetch(), SourceFailKind.network);
    });

    test('skips and the caller\'s cancel', () async {
      port.outcome = const RunBusy();
      expect((await fetch() as SourceSkipped).reason, SourceSkip.busy);
      port.outcome = const RunUnavailable(RunUnavailableReason.noScript);
      expect((await fetch() as SourceSkipped).reason, SourceSkip.unavailable);
      port.outcome = const RunCancelled(RunCancelReason.caller);
      expect(await fetch(), isA<SourceAbandoned<LyricsBody?>>());
    });

    test('the default port has no lyrics to give', () async {
      final run = await client.fetchSourceLyrics(_id, 'track');
      expect((run as SourceSkipped).reason, SourceSkip.unavailable);
    });

    test(
      'lyrics plugins keep unavailable and unsupported as failures',
      () async {
        for (final kind in [
          RunErrorKind.unsupported,
          RunErrorKind.unavailable,
        ]) {
          runner.answer(_id, 'lyrics.get', RunScriptError(kind, 'x'));
          expectFailed(await lyrics(), SourceFailKind.server);
        }
      },
    );
  });
}

class _ScriptedPort implements SourceLyricsPort {
  RunOutcome outcome = const RunOk('null');
  final asked = <(String, String, String?, CancelToken?)>[];

  @override
  Future<RunOutcome> run(
    String installId,
    String itemId, {
    String? account,
    CancelToken? cancel,
  }) async {
    asked.add((installId, itemId, account, cancel));
    return outcome;
  }
}
