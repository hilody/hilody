import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/plugins/data/install/plugin_activity.dart';
import 'package:hilody/src/plugins/data/install/restore_reinstall.dart';
import 'package:hilody/src/plugins/data/install/sweep_and_restore.dart';
import 'package:hilody/src/plugins/data/logs/plugin_run_log.dart';
import 'package:hilody/src/plugins/data/store/plugin_row_types.dart';
import 'package:hilody/src/plugins/state/plugin_actions_provider.dart';
import 'package:hilody/src/plugins/state/plugin_services_provider.dart';

import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody/src/plugins/state/web_session_provider.dart';

import '../state/remote_sources_support.dart';
import '../data/store_test_support.dart' show testInstallId;

class _FailingLog extends PluginRunLog {
  _FailingLog(super.directory);

  @override
  Future<int> deleteOrphans(Set<String> liveIds) =>
      Future.error(StateError('disk'));
}

class _BlockedLog extends PluginRunLog {
  _BlockedLog(super.directory, this._release);

  final Future<int> _release;

  @override
  Future<int> deleteOrphans(Set<String> liveIds) => _release;
}

/// What the activity does with the scan of the first queue job: no value
/// before it, no lost state, no stale or late write.
void main() {
  late SourceWorld w;
  final a = testInstallId(1);
  final b = testInstallId(2);
  final c = testInstallId(3);

  setUp(() {
    w = SourceWorld();
    addTearDown(w.dispose);
  });

  Future<RestoreCandidate> candidate(
    String id, {
    RestoreAction action = RestoreAction.download,
  }) async => RestoreCandidate(
    await w.install(id, source: PluginSource.repo('https://r.example/p', id)),
    action,
  );

  /// An activity fed by [scan], and the events it published.
  (PluginActivity, List<PluginActivitySnapshot>) watched(
    Future<List<RestoreCandidate>> scan,
  ) {
    final activity = PluginActivity()..awaitStartupScan(scan);
    addTearDown(activity.dispose);
    final events = <PluginActivitySnapshot>[];
    activity.watch().listen(events.add);
    return (activity, events);
  }

  group('first value', () {
    test(
      'none before the scan; what was set meanwhile arrives with it',
      () async {
        final scan = Completer<List<RestoreCandidate>>();
        final (activity, events) = watched(scan.future);
        final running = Completer<void>();
        unawaited(activity.track('u', () => running.future));
        activity.setUpdateAll(const UpdateAllState(running: true, total: 3));
        await pumpEventQueue();
        expect(events, isEmpty, reason: 'nobody saw "nothing is missing"');

        scan.complete([await candidate(a)]);
        await pumpEventQueue();

        expect(events, hasLength(1));
        expect(events.single.missing.keys, [a]);
        expect(events.single.updating, {'u'});
        expect(events.single.updateAll.total, 3);

        var late = 0;
        activity.watch().listen((_) => late++);
        await pumpEventQueue();
        expect(late, 1, reason: 'a listener after the scan gets the value');
        running.complete();
      },
    );

    test('a scan that fails opens the activity with nothing missing', () async {
      final scan = Completer<List<RestoreCandidate>>();
      final (_, events) = watched(scan.future);
      scan.completeError(StateError('disk'));
      await pumpEventQueue();
      expect(events.single.missing, isEmpty);
    });

    test('dispose before the scan ends: nothing is written', () async {
      final scan = Completer<List<RestoreCandidate>>();
      final activity = PluginActivity()..awaitStartupScan(scan.future);
      activity.dispose();
      scan.complete([await candidate(a)]);
      await pumpEventQueue();
      expect(activity.snapshot.missing, isEmpty);
    });
  });

  group('races with the scan', () {
    test('a plugin cleared between the scan and its delivery is not '
        'missing', () async {
      final scan = Completer<List<RestoreCandidate>>();
      final (activity, events) = watched(scan.future);
      final list = [await candidate(a), await candidate(b)];

      activity.clearFor(a);
      scan.complete(list);
      await pumpEventQueue();

      expect(events.single.missing.keys, [b]);
    });

    test('a newer scan wins over the startup list', () async {
      final scan = Completer<List<RestoreCandidate>>();
      final (activity, events) = watched(scan.future);
      final list = [await candidate(a), await candidate(b)];
      final newer = await candidate(c);

      activity.setMissing([newer]);
      scan.complete(list);
      await pumpEventQueue();

      expect(activity.snapshot.missing.keys, [c]);
      expect(events.every((e) => e.missing.keys.single == c), isTrue);
    });

    test('what the gate saw first is not undone by the startup list', () async {
      final scan = Completer<List<RestoreCandidate>>();
      final (activity, events) = watched(scan.future);
      final list = [await candidate(a), await candidate(b)];

      activity.adoptFolderState(activity.stamp, {a: null});
      scan.complete(list);
      await pumpEventQueue();

      expect(events.single.missing.keys, [b]);
    });

    test('a clear after the delivery works as before', () async {
      final scan = Completer<List<RestoreCandidate>>();
      final (activity, _) = watched(scan.future);
      scan.complete([await candidate(a), await candidate(b)]);
      await pumpEventQueue();

      activity.clearFor(a);
      expect(activity.snapshot.missing.keys, [b]);
    });
  });

  group('adopting what the gate saw', () {
    Future<(PluginActivity, List<PluginActivitySnapshot>)> ready() async {
      final scan = Completer<List<RestoreCandidate>>();
      final (activity, events) = watched(scan.future);
      scan.complete([
        await candidate(a),
        await candidate(b, action: RestoreAction.pickFile),
      ]);
      await pumpEventQueue();
      events.clear();
      return (activity, events);
    }

    test('only the plugins it looked at change', () async {
      final (activity, events) = await ready();

      activity.adoptFolderState(activity.stamp, {
        a: null,
        c: RestoreAction.download,
      });

      expect(activity.snapshot.missing.keys.toSet(), {b, c});
      await pumpEventQueue();
      expect(events, hasLength(1));
    });

    test('the same facts are no event', () async {
      final (activity, events) = await ready();
      final stamp = activity.stamp;

      activity.adoptFolderState(stamp, {
        a: RestoreAction.download,
        b: RestoreAction.pickFile,
        c: null,
      });

      await pumpEventQueue();
      expect(events, isEmpty);
      expect(activity.stamp, stamp);
    });

    test('a plugin being written is not judged by a look', () async {
      final (activity, events) = await ready();
      final running = Completer<void>();
      unawaited(activity.track(c, () => running.future));
      await pumpEventQueue();
      events.clear();

      // The look crossed an update: the old folder is gone and the look
      // does not know the new one.
      activity.adoptFolderState(activity.stamp, {c: RestoreAction.download});
      await pumpEventQueue();
      expect(events, isEmpty, reason: 'no false "missing" event');
      expect(activity.snapshot.missing.keys.toSet(), {a, b});

      running.complete();
      activity.clearFor(c);
      await pumpEventQueue();
      expect(activity.snapshot.missing.keys.toSet(), {a, b});
    });

    test('a look that began before a write is dropped', () async {
      final (activity, events) = await ready();
      final stamp = activity.stamp;

      activity.clearFor(a);
      await pumpEventQueue();
      events.clear();
      activity.adoptFolderState(stamp, {a: RestoreAction.download});

      await pumpEventQueue();
      expect(activity.snapshot.missing.keys, [b]);
      expect(events, isEmpty);
    });
  });

  group('the startup list of the services', () {
    test('a sweep that fails still gives the scan', () async {
      final lost = SourceWorld(
        more: [pluginRunLogProvider.overrideWith((ref) => _FailingLog(w.dir))],
      );
      addTearDown(lost.dispose);
      await lost.container.read(pluginServicesProvider).queue.startup;
      await lost.install(a);
      await lost.loseFolder(a);
      await lost.restart();

      final activity = lost.container.read(pluginActionsProvider).activity;
      final list = await lost.container
          .read(pluginServicesProvider)
          .startupRestore;
      await pumpEventQueue();

      expect([for (final c in list) c.installId], [a]);
      expect(activity.snapshot.missing, {a: RestoreAction.download});
    });

    test('the scan ends before the sweep does', () async {
      final release = Completer<int>();
      final slow = SourceWorld(
        more: [
          pluginRunLogProvider.overrideWith(
            (ref) => _BlockedLog(w.dir, release.future),
          ),
        ],
      );
      addTearDown(slow.dispose);
      final services = slow.container.read(pluginServicesProvider);
      await services.startupRestore;
      var swept = false;
      unawaited(services.queue.startup.then((_) => swept = true));
      await pumpEventQueue();
      expect(swept, isFalse, reason: 'the sweep still waits');

      release.complete(0);
      await services.queue.startup;
    });

    test('a failed later scan keeps what is known', () async {
      final activity = PluginActivity()..setMissing([await candidate(a)]);
      addTearDown(activity.dispose);
      final restorer = PluginRestorer(
        startup: Future.value(const []),
        scan: () async => null,
        repairer: w.container.read(pluginActionsProvider).repairer,
        activity: activity,
        forgetSession: (_) async {},
      );

      expect(await restorer.restoreMissing(), isEmpty);
      expect(activity.snapshot.missing.keys, [a]);
    });

    test('a restored plugin loses the web sign-in', () async {
      final activity = PluginActivity();
      addTearDown(activity.dispose);
      final missing = [await candidate(a)];
      final forgotten = <String>[];
      final restorer = PluginRestorer(
        startup: Future.value(const []),
        scan: () async => missing,
        repairer: w.container.read(pluginActionsProvider).repairer,
        activity: activity,
        forgetSession: (id) async => forgotten.add(id),
      );

      await restorer.restoreMissing();
      expect(forgotten, [a]);
    });

    test('the app forgets the stored permission on a restore', () async {
      await w.install(a);
      final row = (await w.container.read(pluginRowsProvider).byId(a))!;
      await w.container.read(webSessionProvider.notifier).allow(a, (
        installedAt: row.installedAt,
        host: 'music.example.com',
      ));
      await w.loseFolder(a);
      await w.restart();

      await w.container.read(pluginActionsProvider).restorer.restoreMissing();

      expect(w.container.read(webSessionProvider), isEmpty);
    });

    test(
      'a closed queue or a disposed container still ends the list',
      () async {
        final services = w.container.read(pluginServicesProvider);
        services.queue.close();
        w.container.dispose();
        expect(await services.startupRestore, isEmpty);
      },
    );
  });
}
