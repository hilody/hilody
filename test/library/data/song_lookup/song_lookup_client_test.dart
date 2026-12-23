import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/library/data/song_lookup/song_lookup_client.dart';
import 'package:hilody/src/library/domain/song_lookup/song_match.dart';
import 'package:hilody/src/library/state/song_lookup/song_lookup_providers.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/plugins/data/run/plugin_runner.dart';
import 'package:hilody/src/plugins/data/run/run_cancel.dart';
import 'package:hilody/src/plugins/data/store/plugin_rows.dart';
import 'package:hilody/src/plugins/domain/package/manifest_parser.dart';
import 'package:hilody/src/plugins/domain/package/plugin_kind.dart';
import 'package:hilody/src/plugins/domain/package/plugin_manifest.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';
import 'package:hilody/src/plugins/domain/run/run_request.dart';
import 'package:hilody/src/plugins/state/plugin_run_provider.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';

import '../../../support/memory_settings_store.dart';

/// Answers when the test says so, cancelled or not.
class _Runner implements PluginRunner {
  final requests = <PluginRunRequest>[];
  final cancels = <RunCancel>[];
  final rejected = <String>[];
  final _answers = <Completer<RunOutcome>>[];

  void answer(RunOutcome outcome) => _answers.last.complete(outcome);

  @override
  Future<RunOutcome> run(PluginRunRequest request, {RunCancel? cancel}) {
    requests.add(request);
    cancels.add(cancel!);
    _answers.add(Completer());
    return _answers.last.future;
  }

  @override
  void reportRejectedOutput(String installId, String script, String reason) =>
      rejected.add('$installId $script $reason');

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Rows implements PluginRows {
  @override
  PluginManifest? manifestOf(PluginRow row) =>
      parseManifest(row.manifestJson).fold((manifest) => manifest, (_) => null);

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

PluginRow _plugin(
  String id, {
  PluginKind kind = PluginKind.metadata,
  Map<String, String> scripts = const {'song': 'song.js'},
  int updatedAt = 1,
}) => PluginRow(
  installId: id,
  kind: kind.wire,
  name: id,
  version: 3,
  apiVersion: 1,
  manifestJson: jsonEncode({
    'metadata': {
      'apiVersion': 1,
      'type': kind.wire,
      'name': id,
      'version': 3,
      'hosts': ['musicbrainz.org'],
    },
    'script': {
      ...scripts,
      for (final s in kind.requiredScripts)
        if (s != 'song') s: '$s.js',
    },
  }),
  packageSha256: 'x',
  origin: 'file',
  consentedHostsJson: '[]',
  installedAt: 7,
  updatedAt: updatedAt,
);

const _query = SongQuery(title: 'Hello', artist: 'Band');
const _found = RunOk('[{"id":"1","title":"Hello","artists":["Band"]}]');

class _Setup {
  _Setup(this.tester);

  final WidgetTester tester;
  final runner = _Runner();
  final store = MemorySettingsStore();
  final rows = StreamController<List<PluginRow>>();
  late final ProviderContainer container;

  SongLookupClient get client => container.read(songLookupClientProvider);

  /// [onPluginsIdle] runs when the plugin list loses its last listener.
  Future<void> start({
    List<PluginRow>? plugins,
    bool enabled = true,
    void Function()? onPluginsIdle,
  }) async {
    container = ProviderContainer(
      overrides: [
        settingsStoreProvider.overrideWithValue(store),
        pluginRunnerProvider.overrideWithValue(runner),
        pluginRowsProvider.overrideWithValue(_Rows()),
        installedPluginsProvider.overrideWith((ref) {
          if (onPluginsIdle != null) ref.onCancel(onPluginsIdle);
          return rows.stream;
        }),
        songLookupPacerProvider.overrideWithValue(
          SongLookupPacer(now: tester.binding.clock.now),
        ),
      ],
    );
    addTearDown(container.dispose);
    if (enabled) await enable(true);
    rows.add(plugins ?? [_plugin('mb')]);
  }

  Future<void> enable(bool on) =>
      container.read(songLookupEnabledProvider.notifier).set(on);

  /// Starts a lookup and runs what needs no time to pass. The list holds the
  /// result once there is one.
  Future<List<SongLookupResult>> search({RunCancel? cancel}) async {
    final got = <SongLookupResult>[];
    unawaited(client.search(_query, cancel: cancel).then(got.add));
    await tester.pump();
    await tester.pump();
    return got;
  }

  Future<SongLookupResult> answered(RunOutcome outcome) async {
    final got = await search();
    runner.answer(outcome);
    await tester.pump();
    final result = got.single;
    // Past the gap, for the next one.
    await tester.pump(songLookupGap);
    return result;
  }
}

void main() {
  testWidgets('nothing runs while the setting is off; it starts off', (
    tester,
  ) async {
    final s = _Setup(tester);
    await s.start(enabled: false);
    expect(s.container.read(songLookupEnabledProvider), isFalse);
    await s.enable(true);
    expect(s.store.read('library.song_lookup'), isTrue);
    await s.enable(false);
    expect((await s.search()).single, isA<SongLookupOff>());
    // Again, with the plugin list already loaded: no change event helps.
    expect((await s.search()).single, isA<SongLookupOff>());
    expect(s.runner.requests, isEmpty);
  });

  testWidgets('the run sends two texts and keeps nothing', (tester) async {
    final s = _Setup(tester);
    await s.start();
    await s.search();
    final r = s.runner.requests.single;
    expect(r.input, {'title': 'Hello', 'artist': 'Band'});
    expect(r.installId, 'mb');
    expect(r.script, 'song');
    expect(r.kinds, {PluginKind.metadata});
    expect(r.urgent, isTrue);
    expect(r.timeout, const Duration(seconds: 30));
    expect([r.logInput, r.persistStorage, r.logText], [false, false, false]);
    expect([r.expectedVersion, r.expectedInstalledAt], [3, 7]);
    s.runner.answer(_found);
  });

  testWidgets('the oldest metadata plugin with a song script is used', (
    tester,
  ) async {
    final s = _Setup(tester);
    await s.start(
      plugins: [
        _plugin('lyrics', kind: PluginKind.lyrics),
        _plugin('no-song', scripts: const {}),
        _plugin('first'),
        _plugin('second'),
      ],
    );
    await s.search();
    expect(s.runner.requests.single.installId, 'first');
    final sub = s.container.listen(songLookupPluginProvider, (_, _) {});
    await tester.pump();
    expect(sub.read()?.installId, 'first');
    s.runner.answer(_found);
  });

  testWidgets('without such a plugin nothing runs', (tester) async {
    final s = _Setup(tester);
    await s.start(plugins: [_plugin('no-song', scripts: const {})]);
    expect((await s.search()).single, isA<SongLookupNoPlugin>());
    expect(s.runner.requests, isEmpty);
  });

  for (final (what, change, expected)
      in <
        (
          String,
          Future<void> Function(_Setup, RunCancel),
          TypeMatcher<SongLookupResult>,
        )
      >[
        (
          'the setting is turned off',
          (s, _) => s.enable(false),
          isA<SongLookupOff>(),
        ),
        (
          'the sheet is closed',
          (_, c) async => c.cancel(),
          isA<SongLookupCancelled>(),
        ),
        (
          'the plugin is removed',
          (s, _) async => s.rows.add([]),
          isA<SongLookupPluginRemoved>(),
        ),
        (
          'the plugin is installed over',
          (s, _) async => s.rows.add([_plugin('mb', updatedAt: 2)]),
          isA<SongLookupPluginUpdated>(),
        ),
      ]) {
    testWidgets('$what mid-run: cancelled, the answer dropped', (tester) async {
      final s = _Setup(tester);
      await s.start();
      final cancel = RunCancel();
      final got = await s.search(cancel: cancel);
      await change(s, cancel);
      await tester.pump();
      expect(s.runner.cancels.single.isCancelled, isTrue);
      s.runner.answer(_found);
      await tester.pump();
      expect(got.single, expected);
    });
  }

  testWidgets('another plugin changing does not stop a lookup', (tester) async {
    final s = _Setup(tester);
    await s.start();
    final got = await s.search();
    s.rows.add([_plugin('mb'), _plugin('other')]);
    await tester.pump();
    expect(s.runner.cancels.single.isCancelled, isFalse);
    s.runner.answer(_found);
    await tester.pump();
    final found = got.single as SongLookupFound;
    expect(found.query, _query);
    expect(found.candidates.single.title, 'Hello');
  });

  testWidgets('a new lookup cancels the one before; the next run waits a '
      'second from the cancel', (tester) async {
    final s = _Setup(tester);
    await s.start();
    final cancel = RunCancel();
    final first = await s.search(cancel: cancel);
    await tester.pump(const Duration(milliseconds: 3100));
    cancel.cancel();
    // The runner takes its time to come back.
    await tester.pump(const Duration(milliseconds: 400));
    s.runner.answer(const RunCancelled(RunCancelReason.caller));
    await tester.pump();
    expect(first.single, isA<SongLookupCancelled>());

    await s.search();
    await tester.pump(const Duration(milliseconds: 599));
    expect(s.runner.requests, hasLength(1));
    await tester.pump(const Duration(milliseconds: 1));
    expect(s.runner.requests, hasLength(2));

    final third = await s.search();
    expect(s.runner.cancels[1].isCancelled, isTrue);
    await tester.pump(const Duration(milliseconds: 999));
    expect(s.runner.requests, hasLength(2));
    await tester.pump(const Duration(milliseconds: 1));
    expect(s.runner.requests, hasLength(3));
    s.runner.answer(_found);
    await tester.pump();
    expect(third.single, isA<SongLookupFound>());
  });

  testWidgets('the gap follows a finished run, whatever the setting does', (
    tester,
  ) async {
    final s = _Setup(tester);
    await s.start();
    await s.search();
    s.runner.answer(_found);
    await tester.pump();
    await s.enable(false);
    await s.enable(true);
    s.container.invalidate(songLookupClientProvider);

    final cancel = RunCancel();
    final waiting = await s.search(cancel: cancel);
    await tester.pump(const Duration(milliseconds: 500));
    expect(s.runner.requests, hasLength(1));
    // Closed while waiting: nothing is sent, and the gap is not restarted.
    cancel.cancel();
    await tester.pump();
    expect(waiting.single, isA<SongLookupCancelled>());
    await s.search();
    await tester.pump(const Duration(milliseconds: 500));
    expect(s.runner.requests, hasLength(2));
    s.runner.answer(_found);
  });

  testWidgets('each way a run ends', (tester) async {
    final s = _Setup(tester);
    await s.start();
    const socket = FetchFailureInfo(kind: FetchFailureKind.network);
    const limited = FetchFailureInfo(
      kind: FetchFailureKind.rateLimited,
      retryAfter: Duration(seconds: 9),
    );
    const wait = Duration(seconds: 3);
    Matcher busyFor(Duration d) => isA<SongLookupServerBusy>().having(
      (r) => r.until.difference(tester.binding.clock.now()),
      'wait',
      // answered() lets the gap pass after reading the result.
      d - songLookupGap,
    );

    // A 503 seen on the way never outranks what came back.
    expect(
      await s.answered(
        RunOk(_found.outputJson, rateLimitSeen: wait, fetchFailure: limited),
      ),
      isA<SongLookupFound>(),
    );
    expect(await s.answered(const RunOk('[]')), isA<SongLookupNotFound>());
    expect(
      await s.answered(const RunOk('[]', rateLimitSeen: wait)),
      isA<SongLookupNotFound>(),
    );
    expect(
      await s.answered(const RunOk('[]', fetchFailure: socket)),
      isA<SongLookupNoConnection>().having((r) => r.timedOut, 'late', false),
    );
    expect(
      await s.answered(const RunOk('[]', fetchFailure: limited)),
      busyFor(const Duration(seconds: 9)),
    );
    expect(s.runner.rejected, isEmpty);
    expect(
      await s.answered(const RunOk('{"secret":1}', rateLimitSeen: wait)),
      isA<SongLookupPluginFailed>(),
    );
    expect(s.runner.rejected, ['mb song song output must be an array']);

    expect(
      await s.answered(
        const RunScriptError(
          RunErrorKind.rateLimited,
          'busy',
          retryAfter: Duration(seconds: 7),
        ),
      ),
      busyFor(const Duration(seconds: 7)),
    );
    expect(
      await s.answered(const RunScriptError(RunErrorKind.rateLimited, 'busy')),
      busyFor(defaultRatePause),
    );
    expect(
      await s.answered(
        const RunScriptError(RunErrorKind.server, 'x', fetchFailure: socket),
      ),
      isA<SongLookupNoConnection>(),
    );
    expect(
      await s.answered(const RunScriptError(RunErrorKind.quota, 'x')),
      isA<SongLookupPluginFailed>(),
    );
    expect(
      await s.answered(const RunFailed(RunFailReason.timeout)),
      isA<SongLookupNoConnection>().having((r) => r.timedOut, 'late', true),
    );
    expect(
      await s.answered(const RunFailed(RunFailReason.memory)),
      isA<SongLookupPluginFailed>(),
    );
    final until = DateTime(2030);
    expect(
      await s.answered(RunPaused(until)),
      isA<SongLookupServerBusy>().having((r) => r.until, 'until', until),
    );
    expect(await s.answered(const RunBusy()), isA<SongLookupAppBusy>());
    expect(
      await s.answered(const RunNeedsConfig(['Key'])),
      isA<SongLookupPluginFailed>(),
    );
    expect(
      await s.answered(const RunUnavailable(RunUnavailableReason.notInstalled)),
      isA<SongLookupPluginRemoved>(),
    );
    expect(
      await s.answered(
        const RunUnavailable(RunUnavailableReason.packageUnreadable),
      ),
      isA<SongLookupPluginFailed>(),
    );
    expect(
      await s.answered(const RunCancelled(RunCancelReason.pluginChanged)),
      isA<SongLookupPluginUpdated>(),
    );
    // Not stopped by the client: the runtime was reset, and the screen has to
    // say something.
    expect(
      await s.answered(const RunCancelled(RunCancelReason.caller)),
      isA<SongLookupPluginFailed>(),
    );
  });

  testWidgets('dropped results are reported, the rest is found', (
    tester,
  ) async {
    final s = _Setup(tester);
    await s.start();
    final result = await s.answered(
      const RunOk('[{"id":"1","title":"A","artists":["B"]},{"id":"2"}]'),
    );
    expect((result as SongLookupFound).candidates, hasLength(1));
    expect(s.runner.rejected.single, startsWith('mb song result #2: '));
  });

  testWidgets('an answer of broken items says why for each', (tester) async {
    final s = _Setup(tester);
    await s.start();
    expect(
      await s.answered(const RunOk('[{"id":"2"}]')),
      isA<SongLookupPluginFailed>(),
    );
    expect(s.runner.rejected, [
      'mb song song output has no usable result; result #1: bad "title"',
    ]);
  });

  test('the wait stays within the gap when the clock is changed', () {
    var now = DateTime(2030, 1, 1, 12);
    final pacer = SongLookupPacer(now: () => now)..ended();
    now = now.subtract(const Duration(hours: 1));
    expect(pacer.wait, songLookupGap);
    now = now.add(const Duration(hours: 2));
    expect(pacer.wait, Duration.zero);
  });

  testWidgets('no listener is left behind, on the token or on the plugins', (
    tester,
  ) async {
    final s = _Setup(tester);
    var idle = false;
    await s.start(onPluginsIdle: () => idle = true);
    final cancel = RunCancel();
    // The second one waits for its turn.
    for (var i = 0; i < 2; i++) {
      final got = await s.search(cancel: cancel);
      await tester.pump(songLookupGap);
      expect(s.runner.cancels.last.listenerCount, 0);
      s.runner.answer(_found);
      await tester.pump();
      expect(got.single, isA<SongLookupFound>());
    }
    expect(cancel.listenerCount, 0);
    expect(idle, isTrue);
  });

  testWidgets('a rebuilt client cancels its lookup, which stays harmless', (
    tester,
  ) async {
    final s = _Setup(tester);
    await s.start();
    final got = await s.search();
    final old = s.client;
    s.container.invalidate(songLookupClientProvider);
    expect(s.client, isNot(same(old)));
    await tester.pump();
    expect(s.runner.cancels.single.isCancelled, isTrue);
    // The old lookup still watches while the runner gets back.
    await s.enable(false);
    s.rows.add([]);
    await tester.pump();
    expect(tester.takeException(), isNull);
    s.runner.answer(_found);
    await tester.pump();
    expect(got.single, isA<SongLookupCancelled>());
  });

  testWidgets('the time of the last run is kept while nothing listens', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final pacer = container.read(songLookupPacerProvider);
    await tester.pump();
    expect(container.read(songLookupPacerProvider), same(pacer));
  });

  test('a lookup never throws', () async {
    final runner = _Runner();
    final client = SongLookupClient(
      runner: runner,
      pacer: SongLookupPacer(),
      enabled: () => true,
      plugins: () async => throw StateError('no database'),
      manifestOf: _Rows().manifestOf,
      watch: (_) => () {},
    );
    expect(await client.search(_query), isA<SongLookupPluginFailed>());
    expect(runner.requests, isEmpty);
  });
}
