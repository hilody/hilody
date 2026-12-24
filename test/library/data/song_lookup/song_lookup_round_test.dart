import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/plugins/data/run/run_cancel.dart';
import 'package:hilody/src/library/data/song_lookup/song_lookup_client.dart';
import 'package:hilody/src/library/domain/song_lookup/song_match.dart';
import 'package:hilody/src/library/state/song_lookup/song_lookup_providers.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/plugins/data/run/plugin_runner.dart';
import 'package:hilody/src/plugins/data/store/plugin_rows.dart';
import 'package:hilody/src/plugins/domain/package/manifest_parser.dart';
import 'package:hilody/src/plugins/domain/package/plugin_kind.dart';
import 'package:hilody/src/plugins/domain/package/plugin_manifest.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';
import 'package:hilody/src/plugins/domain/run/run_request.dart';
import 'package:hilody/src/plugins/state/plugin_run_provider.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';

import '../../../support/memory_settings_store.dart';

/// Each run answers when the test says so, cancelled or not.
class _Runner implements PluginRunner {
  final requests = <PluginRunRequest>[];
  final cancels = <RunCancel>[];
  final _answers = <Completer<RunOutcome>>[];

  List<String> get asked => [for (final r in requests) r.installId];
  int get open => _answers.where((a) => !a.isCompleted).length;

  void answer(String id, [RunOutcome outcome = _found]) {
    for (var i = 0; i < requests.length; i++) {
      if (requests[i].installId == id && !_answers[i].isCompleted) {
        _answers[i].complete(outcome);
        return;
      }
    }
    fail('$id is not being asked');
  }

  @override
  Future<RunOutcome> run(PluginRunRequest request, {RunCancel? cancel}) {
    requests.add(request);
    cancels.add(cancel!);
    _answers.add(Completer());
    return _answers.last.future;
  }

  @override
  void reportRejectedOutput(String installId, String script, String reason) {}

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

PluginRow _plugin(String id, {int updatedAt = 1}) => PluginRow(
  installId: id,
  kind: PluginKind.metadata.wire,
  name: id,
  version: 3,
  apiVersion: 1,
  manifestJson: jsonEncode({
    'metadata': {
      'apiVersion': 1,
      'type': 'metadata',
      'name': id,
      'version': 3,
      'hosts': ['musicbrainz.org'],
    },
    'script': {'song': 'song.js'},
  }),
  packageSha256: 'x',
  origin: 'file',
  consentedHostsJson: '[]',
  installedAt: 7,
  updatedAt: updatedAt,
);

const _query = SongQuery(title: 'Hello', artist: 'Band');
const _found = RunOk('[{"id":"1","title":"Hello","artists":["Band"]}]');
final _ids = [for (var i = 0; i < 10; i++) 'p$i'];

class _Setup {
  _Setup(this.tester);

  final WidgetTester tester;
  final runner = _Runner();
  final rows = StreamController<List<PluginRow>>();
  late final ProviderContainer container;

  SongLookupClient get client => container.read(songLookupClientProvider);

  Future<void> start() async {
    container = ProviderContainer(
      overrides: [
        settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
        pluginRunnerProvider.overrideWithValue(runner),
        pluginRowsProvider.overrideWithValue(_Rows()),
        installedPluginsProvider.overrideWith((ref) => rows.stream),
        songLookupPacerProvider.overrideWithValue(
          SongLookupPacer(now: tester.binding.clock.now),
        ),
      ],
    );
    addTearDown(container.dispose);
    rows.add([for (final id in _ids) _plugin(id)]);
  }

  Future<void> settle() async {
    await tester.pump();
    await tester.pump();
  }

  Future<SongLookupRound> ask(
    List<String> ids, [
    SongQuery query = _query,
  ]) async {
    final round = client.ask(query, ids);
    await settle();
    return round;
  }
}

String _state(SongSourceState? s) => switch (s) {
  null => '-',
  SongSourceWaiting() => 'waiting',
  SongSourceAsking() => 'asking',
  SongSourceDone(:final result) => switch (result) {
    SongLookupFound() => 'found',
    SongLookupNoConnection() => 'offline',
    SongLookupAppBusy() => 'busy',
    SongLookupPluginRemoved() => 'removed',
    SongLookupPluginUpdated() => 'updated',
    _ => 'failed',
  },
};

void main() {
  testWidgets('ten sources, never more than three runs, in the order given', (
    tester,
  ) async {
    final s = _Setup(tester);
    await s.start();
    final order = _ids.reversed.toList();
    final round = await s.ask(order);
    for (var done = 0; done < 10; done++) {
      expect(s.runner.open, done < 8 ? 3 : 10 - done);
      expect(s.runner.asked, order.take(done + 3));
      expect(
        round.states.value.values.map(_state).where((v) => v == 'asking'),
        hasLength(s.runner.open),
      );
      s.runner.answer(order[done]);
      await s.settle();
    }
    expect(round.states.value.keys, order);
    expect(round.states.value.values.map(_state).toSet(), {'found'});
    round.cancel();
  });

  testWidgets('only the two texts are sent, capped, and nothing is kept', (
    tester,
  ) async {
    final s = _Setup(tester);
    await s.start();
    final round = await s.ask([
      'p0',
    ], SongQuery(title: 'é' * 400, artist: 'Band'));
    final r = s.runner.requests.single;
    expect(r.input, {'title': 'é' * 300, 'artist': 'Band'});
    expect(round.query.title, 'é' * 300);
    expect([r.script, r.urgent, r.timeout], ['song', true, songLookupTimeout]);
    expect([r.logInput, r.persistStorage, r.logText], [false, false, false]);
    expect([r.expectedVersion, r.expectedInstalledAt], [3, 7]);
    round.cancel();
    final none = await s.ask(['p1'], const SongQuery(title: '  '));
    expect(none.states.value, isEmpty);
    expect(s.runner.requests, hasLength(1));
    none.cancel();
  });

  testWidgets('a hung, a failing and a busy source hold up nobody', (
    tester,
  ) async {
    final s = _Setup(tester);
    await s.start();
    final round = await s.ask(['p0', 'p1', 'p2', 'p3', 'p4']);
    s.runner.answer(
      'p1',
      const RunOk(
        '[]',
        fetchFailure: FetchFailureInfo(kind: FetchFailureKind.network),
      ),
    );
    await s.settle();
    s.runner.answer('p2', const RunBusy());
    await s.settle();
    s.runner.answer('p3');
    await s.settle();
    s.runner.answer('p4');
    await s.settle();
    expect(round.states.value.values.map(_state), [
      'asking',
      'offline',
      'busy',
      'found',
      'found',
    ]);
    round.cancel();
  });

  testWidgets('cancel: nothing more is sent and no state changes', (
    tester,
  ) async {
    final s = _Setup(tester);
    await s.start();
    final round = await s.ask(_ids);
    var changes = 0;
    round.states.addListener(() => changes++);
    round.cancel();
    round.ask('p9');
    expect(s.runner.cancels.map((c) => c.isCancelled), [true, true, true]);
    for (final id in ['p0', 'p1', 'p2']) {
      s.runner.answer(id);
    }
    s.rows.add([]);
    await s.settle();
    await tester.pump(songLookupGap);
    expect(s.runner.requests, hasLength(3));
    expect(changes, 0);
  });

  testWidgets('a new round cancels the one before and takes its slots', (
    tester,
  ) async {
    final s = _Setup(tester);
    await s.start();
    await s.ask(_ids);
    final second = await s.ask(['p5']);
    expect(s.runner.cancels.take(3).map((c) => c.isCancelled), [
      true,
      true,
      true,
    ]);
    // The runner has not come back yet: still three.
    expect(s.runner.open, 3);
    s.runner.answer('p0', const RunCancelled(RunCancelReason.caller));
    await s.settle();
    expect(s.runner.asked.last, 'p5');
    second.cancel();
  });

  testWidgets('removing or updating a plugin stops only its own lookup', (
    tester,
  ) async {
    final s = _Setup(tester);
    await s.start();
    final round = await s.ask(['p0', 'p1', 'p2', 'p3', 'p4']);
    // p0 and p3 go while being asked and while waiting; p1 and p4 change.
    s.rows.add([_plugin('p1', updatedAt: 2), _plugin('p2'), _plugin('p4')]);
    await s.settle();
    expect(round.states.value.values.map(_state), [
      'removed',
      'updated',
      'asking',
      'removed',
      'waiting',
    ]);
    expect(s.runner.cancels.map((c) => c.isCancelled).take(3), [
      true,
      true,
      false,
    ]);
    // A dropped answer changes nothing.
    s.runner.answer('p0');
    await s.settle();
    expect(_state(round.states.value['p0']), 'removed');
    // Its slot goes to p4; p3 was never sent.
    expect(_state(round.states.value['p4']), 'asking');
    expect(s.runner.asked, ['p0', 'p1', 'p2', 'p4']);
    round.cancel();
  });

  testWidgets('one more source, or a retry, joins the open round', (
    tester,
  ) async {
    final s = _Setup(tester);
    await s.start();
    final round = await s.ask(['p0']);
    round.ask('p7');
    round.ask('p0');
    await s.settle();
    expect(s.runner.asked, ['p0', 'p7']);
    s.runner.answer('p0', const RunBusy());
    await s.settle();
    round.ask('p0');
    round.ask('gone');
    await s.settle();
    await tester.pump(songLookupGap);
    expect(s.runner.asked, ['p0', 'p7', 'p0']);
    expect(_state(round.states.value['gone']), 'removed');
    expect(_state(round.states.value['p7']), 'asking');
    round.cancel();
  });

  testWidgets('the second between two runs is per plugin', (tester) async {
    final s = _Setup(tester);
    await s.start();
    (await s.ask(['p0'])).cancel();
    s.runner.answer('p0');
    final round = await s.ask(['p0', 'p1']);
    expect(s.runner.asked, ['p0', 'p1']);
    await tester.pump(const Duration(milliseconds: 999));
    expect(s.runner.asked, ['p0', 'p1']);
    await tester.pump(const Duration(milliseconds: 1));
    expect(s.runner.asked, ['p0', 'p1', 'p0']);
    round.cancel();
  });

  testWidgets('sources waiting out their gap hold no slot', (tester) async {
    final s = _Setup(tester);
    await s.start();
    (await s.ask(['p0', 'p1', 'p2'])).cancel();
    for (final id in ['p0', 'p1', 'p2']) {
      s.runner.answer(id);
    }
    final round = await s.ask(_ids);
    expect(s.runner.asked.skip(3), ['p3', 'p4', 'p5']);
    round.cancel();
    await tester.pump(songLookupGap);
  });

  for (final removed in [false, true]) {
    testWidgets('stopped just as its slot comes, removed $removed', (
      tester,
    ) async {
      final s = _Setup(tester);
      await s.start();
      final round = await s.ask(['p0', 'p1', 'p2', 'p3']);
      var changes = 0;
      var stopped = false;
      round.states.addListener(() {
        changes++;
        if (stopped || round.states.value['p0'] is! SongSourceDone) return;
        stopped = true;
        removed ? s.rows.add([_plugin('p0')]) : round.cancel();
      });
      s.runner.answer('p0');
      await s.settle();
      // A removal may arrive after p3 was sent; a cancel cannot.
      if (!removed) expect(s.runner.asked, ['p0', 'p1', 'p2']);
      expect(_state(round.states.value['p3']), removed ? 'removed' : 'waiting');
      if (!removed) expect(changes, 1);
      round.cancel();
    });
  }
}
