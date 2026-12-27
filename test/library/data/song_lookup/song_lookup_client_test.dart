import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/data/song_lookup/song_lookup_client.dart';
import 'package:hilody/src/library/domain/song_lookup/song_match.dart';
import 'package:hilody/src/database/database.dart';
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
    rows.add(plugins ?? [_plugin('mb')]);
  }

  /// Asks `mb` and runs what needs no time to pass. The list holds the result
  /// once there is one.
  Future<List<SongLookupResult>> search() async {
    final got = <SongLookupResult>[];
    final round = client.ask(_query, ['mb']);
    void look() {
      if (round.states.value['mb'] case SongSourceDone(:final result)) {
        if (got.isEmpty) got.add(result);
      }
    }

    round.states.addListener(look);
    await tester.pump();
    await tester.pump();
    await tester.pump();
    await tester.pump();
    look();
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
    expect(r.webSession, isTrue);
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
    final pacer = SongLookupPacer(now: () => now)..ended('mb');
    now = now.subtract(const Duration(hours: 1));
    expect(pacer.wait('mb'), songLookupGap);
    now = now.add(const Duration(hours: 2));
    expect(pacer.wait('mb'), Duration.zero);
    expect(pacer.wait('other'), Duration.zero);
  });

  testWidgets('no listener is left behind, on the token or on the plugins', (
    tester,
  ) async {
    final s = _Setup(tester);
    var idle = false;
    await s.start(onPluginsIdle: () => idle = true);
    // The second one waits out the gap.
    for (var i = 0; i < 2; i++) {
      final got = await s.search();
      await tester.pump(songLookupGap);
      expect(s.runner.cancels.last.listenerCount, 0);
      s.runner.answer(_found);
      await tester.pump();
      expect(got.single, isA<SongLookupFound>());
      // The sheet closes the round; only then is nothing watched.
      s.client.dispose();
    }
    await tester.pump();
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
    // The old round is over, whatever the plugins do while the runner gets
    // back.
    s.rows.add([]);
    await tester.pump();
    expect(tester.takeException(), isNull);
    s.runner.answer(_found);
    await tester.pump();
    expect(got, isEmpty);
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
      plugins: () async => throw StateError('no database'),
      manifestOf: _Rows().manifestOf,
      watch: (_) => () {},
    );
    final round = client.ask(_query, ['mb']);
    await pumpEventQueue();
    expect(
      (round.states.value['mb']! as SongSourceDone).result,
      isA<SongLookupPluginFailed>(),
    );
    expect(runner.requests, isEmpty);
  });
}
