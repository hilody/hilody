import 'dart:async';

import 'package:drift/drift.dart'
    show ApplyInterceptor, QueryExecutor, QueryInterceptor;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/app_database.dart';
import 'package:kanaru/src/extension/domain/license.dart';
import 'package:kanaru/src/media/domain/remote_sources.dart';
import 'package:kanaru/src/plugins/data/install/plugin_activity.dart';
import 'package:kanaru/src/plugins/data/store/plugin_row_types.dart';
import 'package:kanaru/src/plugins/state/plugin_actions_provider.dart';
import 'package:kanaru/src/plugins/state/plugin_store_providers.dart';
import 'package:kanaru/src/plugins/state/remote_sources_provider.dart';
import 'package:kanaru/src/plugins/state/streaming_slot_preference.dart';

import '../../online/tracks/tracks_test_support.dart'
    show repoSource, streamingWith;
import '../../support/async_settle.dart';
import '../data/store_test_support.dart';
import 'remote_sources_support.dart';

/// Records every statement the database runs.
class _Statements extends QueryInterceptor {
  final seen = <String>[];

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    seen.add(statement);
    return super.runSelect(executor, statement, args);
  }

  @override
  Future<int> runUpdate(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    seen.add(statement);
    return super.runUpdate(executor, statement, args);
  }

  @override
  Future<int> runDelete(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    seen.add(statement);
    return super.runDelete(executor, statement, args);
  }

  @override
  Future<int> runInsert(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    seen.add(statement);
    return super.runInsert(executor, statement, args);
  }
}

final _a = testInstallId(1);
final _b = testInstallId(2);
final _c = testInstallId(3);

void main() {
  late SourceWorld w;
  late ProviderSubscription<RemoteSources> sub;
  late List<RemoteSources> seen;

  RemoteSources now() => sub.read();

  /// Waits for the provider to hold a value that satisfies [test].
  Future<void> waitFor(bool Function(RemoteSources s) test, String what) =>
      until(() => test(now()), what: what);

  Future<void> start([SourceWorld? world]) async {
    w = world ?? SourceWorld();
    seen = [];
    sub = w.container.listen(
      remoteSourcesProvider,
      (_, next) => seen.add(next),
    );
    addTearDown(() async {
      sub.close();
      await w.dispose();
    });
  }

  for (final (label, source) in [
    ('repository', repoSource),
    ('file', fileSource),
    ('link', linkSource),
  ]) {
    test('$label: install, remove and reinstall follow the rows', () async {
      await start();
      final first = await w.install(_a, source: source);
      final oldSong = w.songOf(first);
      await waitFor(
        (s) => s.stateOf(oldSong) == TrackSourceState.available,
        'the install to count as available',
      );

      await w.remove(_a);
      await waitFor(
        (s) => s.stateOf(oldSong) == TrackSourceState.removed,
        'the removal to show',
      );
      expect(now().nameOf(_a), 'Audius', reason: 'a tombstone keeps its name');

      final second = await w.install(_a, source: source);
      final newSong = w.songOf(second);
      await waitFor(
        (s) => s.stateOf(newSong) == TrackSourceState.available,
        'the reinstall to count as available',
      );
      // A repository reinstall is the same source: old songs play again.
      // A file or link reinstall is a new account: old songs stay removed.
      expect(
        now().stateOf(oldSong),
        source == repoSource
            ? TrackSourceState.available
            : TrackSourceState.removed,
      );
      expect(oldSong.account == newSong.account, source == repoSource);
      expect(now().returnsOnReinstall(oldSong), source == repoSource);
    });
  }

  test('an update that renames the plugin changes its name', () async {
    await start();
    final row = await w.install(_a);
    await waitFor((s) => s.nameOf(_a) == 'Audius', 'the first name');
    final json = streamingWith(name: 'Audius Music');
    final scripts = (json['script']! as Map<String, Object?>).values;
    final package = packageOf(json, {
      for (final f in scripts) 'src/$f': 'function execute(i) {}',
    });
    await w.container
        .read(pluginRowsProvider)
        .switchPackage(_a, draftOf(package));
    await waitFor((s) => s.nameOf(_a) == 'Audius Music', 'the new name');
    expect(now().stateOf(w.songOf(row)), TrackSourceState.available);
  });

  test('Free: the third plugin is locked; Pro lost and back', () async {
    await start();
    final a = await w.install(_a);
    final b = await w.install(_b, source: secondRepoSource);
    final c = await w.install(_c, source: linkSource);
    await waitFor(
      (s) => s.stateOf(w.songOf(c)) == TrackSourceState.locked,
      'the newest plugin to be locked',
    );
    expect(now().stateOf(w.songOf(a)), TrackSourceState.available);
    expect(now().stateOf(w.songOf(b)), TrackSourceState.available);

    w.license.set(LicenseStatus.granted);
    await waitFor(
      (s) => s.stateOf(w.songOf(c)) == TrackSourceState.available,
      'Pro to unlock it',
    );

    w.license.set(LicenseStatus.locked);
    await waitFor(
      (s) => s.stateOf(w.songOf(c)) == TrackSourceState.locked,
      'the lock to come back',
    );
    expect(now().stateOf(w.songOf(a)), TrackSourceState.available);
    expect(now().stateOf(w.songOf(b)), TrackSourceState.available);
  });

  test('two plugins under Free are both available', () async {
    await start();
    final a = await w.install(_a);
    final b = await w.install(_b, source: secondRepoSource);
    await waitFor(
      (s) => s.stateOf(w.songOf(b)) == TrackSourceState.available,
      'the second plugin',
    );
    expect(now().stateOf(w.songOf(a)), TrackSourceState.available);
  });

  test('the two last-used sources hold the Free slots', () async {
    await start();
    final a = await w.install(_a);
    final b = await w.install(_b, source: secondRepoSource);
    final c = await w.install(_c, source: linkSource);
    await waitFor(
      (s) => s.stateOf(w.songOf(c)) == TrackSourceState.locked,
      'the newest plugin to be locked',
    );
    await w.container
        .read(streamingSlotPreferenceNotifierProvider.notifier)
        .set([_c, _b]);
    await waitFor(
      (s) => s.stateOf(w.songOf(a)) == TrackSourceState.locked,
      'the last-used plugins to take the slots',
    );
    expect(now().stateOf(w.songOf(b)), TrackSourceState.available);
    expect(now().stateOf(w.songOf(c)), TrackSourceState.available);
  });

  test('a plugin with a missing folder gives the slot away', () async {
    await start();
    final a = await w.install(_a);
    final b = await w.install(_b, source: secondRepoSource);
    final c = await w.install(_c, source: linkSource);
    await waitFor(
      (s) => s.stateOf(w.songOf(c)) == TrackSourceState.locked,
      'the newest plugin to be locked',
    );
    await w.loseFolder(_a);
    expect(await w.scan(), {_a}, reason: 'the scan finds the lost folder');
    await waitFor(
      (s) => s.stateOf(w.songOf(a)) == TrackSourceState.locked,
      'the plugin without a folder to be locked',
    );
    expect(now().stateOf(w.songOf(b)), TrackSourceState.available);
    expect(now().stateOf(w.songOf(c)), TrackSourceState.available);
  });

  test('removed wins over locked', () async {
    await start();
    await w.install(_a);
    await w.install(_b, source: secondRepoSource);
    final c = await w.install(_c, source: linkSource);
    await waitFor(
      (s) => s.stateOf(w.songOf(c)) == TrackSourceState.locked,
      'the newest plugin to be locked',
    );
    await w.remove(_c);
    await waitFor(
      (s) => s.stateOf(w.songOf(c)) == TrackSourceState.removed,
      'the removal to win',
    );
  });

  test('before the first value the state is unknown', () async {
    w = SourceWorld();
    addTearDown(w.dispose);
    final first = w.container.listen(remoteSourcesProvider, (_, _) {});
    addTearDown(first.close);
    expect(first.read(), RemoteSources.unknown);
    await w.install(_a);
    await until(
      () => first.read() != RemoteSources.unknown,
      what: 'the first rows',
    );
  });

  test('removal needs no read of the tracks table', () async {
    final statements = _Statements();
    final db = AppDatabase(
      NativeDatabase.memory(setup: configureConnection)
          .interceptWith(statements),
    );
    await start(SourceWorld(db: db));
    final row = await w.install(_a);
    await waitFor(
      (s) => s.stateOf(w.songOf(row)) == TrackSourceState.available,
      'the install',
    );
    statements.seen.clear();

    await w.remove(_a);
    await waitFor(
      (s) => s.stateOf(w.songOf(row)) == TrackSourceState.removed,
      'the removal',
    );
    expect(
      statements.seen.where((s) => s.contains('plugins')),
      isNotEmpty,
      reason: 'the recorder sees the plugin reads and writes',
    );
    expect(statements.seen.where((s) => s.contains('tracks')), isEmpty);
  });

  group('notifications', () {
    test('a write that changes no fact tells no listener', () async {
      await start();
      final row = await w.install(_a);
      await waitFor(
        (s) => s.stateOf(w.songOf(row)) == TrackSourceState.available,
        'the install',
      );
      final rawEmissions = <List<StreamingPluginRow>>[];
      final raw = w.container.listen(
        streamingPluginRowsProvider,
        (_, next) => rawEmissions.add(next.requireValue),
      );
      addTearDown(raw.close);
      final notified = seen.length;

      // Same name, same install: the package is switched, `updated_at` moves.
      final json = streamingWith();
      final scripts = (json['script']! as Map<String, Object?>).values;
      final package = packageOf(json, {
        for (final f in scripts) 'src/$f': 'function execute(i) { return 1; }',
      });
      await w.container
          .read(pluginRowsProvider)
          .switchPackage(_a, draftOf(package, 'v3-2000'));
      await pumpEventQueue(times: 50);
      expect(seen.length, notified);
      expect(
        w.container
            .read(pluginRowsProvider)
            .manifestOf((await w.container.read(pluginRowsProvider).byId(_a))!),
        isNotNull,
      );
      // The rows stream did emit for that write: the equality of the facts
      // is what kept the listener quiet.
      expect(rawEmissions, isNotEmpty);
    });

    test('a config write tells no listener', () async {
      await start();
      final json = streamingWith(
        config: {
          'quality': {'title': 'Quality', 'mode': 'input', 'format': 'text'},
        },
      );
      final scripts = (json['script']! as Map<String, Object?>).values;
      final package = packageOf(json, {
        for (final f in scripts) 'src/$f': 'function execute(i) {}',
      });
      final folder = await w.container
          .read(pluginFilesProvider)
          .write(_a, package);
      final (_, row) = await w.container
          .read(pluginRowsProvider)
          .installOrRevive(_a, draftOf(package, folder), repoSource);
      await waitFor(
        (s) => s.stateOf(w.songOf(row)) == TrackSourceState.available,
        'the install',
      );
      final notified = seen.length;
      final write = await w.container
          .read(pluginConfigStoreProvider)
          .setValue(_a, 'quality', 'high');
      expect(write.name, 'written', reason: 'the config write really happened');
      await pumpEventQueue(times: 50);
      expect(seen.length, notified);
    });

    test('a real change notifies once', () async {
      await start();
      final row = await w.install(_a);
      await waitFor(
        (s) => s.stateOf(w.songOf(row)) == TrackSourceState.available,
        'the install',
      );
      final notified = seen.length;
      await w.remove(_a);
      await waitFor(
        (s) => s.stateOf(w.songOf(row)) == TrackSourceState.removed,
        'the removal',
      );
      expect(seen.length, notified + 1);
    });
  });

  group('read errors', () {
    late List<StreamController<List<StreamingPluginRow>>> reads;
    late ProviderContainer container;

    StreamingPluginRow row(String name) => StreamingPluginRow(
      installId: _a,
      name: name,
      origin: 'repo',
      installedAt: 1,
      removedAt: null,
    );

    setUp(() {
      reads = [];
      container = ProviderContainer(
        overrides: [
          streamingPluginRowsProvider.overrideWith((ref) {
            final c = StreamController<List<StreamingPluginRow>>();
            reads.add(c);
            ref.onDispose(c.close);
            return c.stream;
          }),
          pluginStreamingUnlockedProvider.overrideWithValue(true),
          streamingSlotPreferenceProvider.overrideWithValue(const <String>[]),
          pluginActivityProvider.overrideWith(
            (ref) => Stream.value(const PluginActivitySnapshot()),
          ),
        ],
      );
      addTearDown(container.dispose);
    });

    Future<void> wait(bool Function() done, String what) =>
        until(done, what: what);

    test('an error before the first value stays unknown', () async {
      container.listen(remoteSourcesProvider, (_, _) {});
      await wait(() => reads.isNotEmpty, 'the first read');
      reads.first.addError(Exception('disk'));
      await pumpEventQueue(times: 50);
      expect(container.read(remoteSourcesProvider), RemoteSources.unknown);

      // The retry reads again; a value then loads it.
      await wait(() => reads.length == 2, 'the retry');
      expect(container.read(remoteSourcesProvider), RemoteSources.unknown);
      reads.last.add([row('Audius')]);
      await wait(
        () => container.read(remoteSourcesProvider).nameOf(_a) == 'Audius',
        'the value after the retry',
      );
    });

    test('an error after a value keeps it, also during the retry', () async {
      container.listen(remoteSourcesProvider, (_, _) {});
      await wait(() => reads.isNotEmpty, 'the first read');
      reads.first.add([row('Audius')]);
      await wait(
        () => container.read(remoteSourcesProvider).nameOf(_a) == 'Audius',
        'the first value',
      );

      reads.first.addError(Exception('disk'));
      await wait(
        () => container.read(streamingPluginRowsProvider).hasError,
        'the error',
      );
      expect(container.read(remoteSourcesProvider).nameOf(_a), 'Audius');

      // The retry reads again and has not answered yet.
      await wait(() => reads.length == 2, 'the retry');
      expect(container.read(streamingPluginRowsProvider).isLoading, isTrue);
      expect(container.read(remoteSourcesProvider).nameOf(_a), 'Audius');

      reads.last.add([row('Audius Music')]);
      await wait(
        () =>
            container.read(remoteSourcesProvider).nameOf(_a) == 'Audius Music',
        'the value after the retry',
      );
    });
  });
}
