import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart'
    show cloudServicesOverride;
import 'package:hilody/src/library/state/cloud/cloud_accounts_providers.dart';
import 'package:hilody/src/platform/data/network_cost/network_cost_holder.dart';
import 'package:hilody/src/platform/domain/network_cost.dart';
import 'package:hilody/src/platform/state/network_cost_provider.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/storage/data/net/host_limiter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/library/data/cloud/cloud_account_repository.dart';
import 'package:hilody/src/library/data/cloud/enrich_runner.dart';
import 'package:hilody/src/library/domain/cloud/network_rules.dart';
import 'package:hilody/src/library/domain/cloud/sync_schedule.dart';
import 'package:hilody/src/library/domain/scan/tag_read.dart';
import 'package:hilody/src/library/state/cloud/cloud_sync_controller.dart';
import 'package:hilody/src/storage/domain/cloud/remote_entry.dart';
import 'package:hilody/src/storage/domain/cloud/scan_batch.dart';
import 'package:hilody/src/storage/domain/cloud/scan_cursor.dart';
import 'package:hilody/src/storage/domain/cloud/scan_probe.dart';
import 'package:hilody/src/storage/domain/cloud/scan_scope.dart';
import 'package:hilody/src/storage/domain/cloud/scan_state_reader.dart';
import 'package:hilody/src/storage/domain/cloud/source_error.dart';

import '../../support/memory_settings_store.dart';
import 'fixture.dart';

class _Cost extends NetworkCostHolder {
  @override
  Future<void> stopWatching() async {}
}

class CountingFixture extends Fixture {
  int listings = 0;
  @override
  Stream<ScanBatch> listAll(
    LibraryFolders scope, {
    ScanCursor? resume,
    required ScanStateReader state,
    required CancelToken cancel,
  }) async* {
    listings++;
    yield ScanBatch(
      entries: files['']!,
      completeScope: scope,
      cursor: ScanCursor(
        caps: caps,
        folders: {'': FolderCursor(gen: listings, fullAt: DateTime.now())},
      ),
    );
  }
}

class Slow extends Fixture {
  final entered = Completer<void>();
  final released = Completer<void>();
  @override
  Stream<ScanBatch> listAll(
    LibraryFolders scope, {
    ScanCursor? resume,
    required ScanStateReader state,
    required CancelToken cancel,
  }) async* {
    entered.complete();
    await released.future;
    yield ScanBatch(entries: files['']!);
  }
}

class _CancellingSync implements AccountSync {
  _CancellingSync(this.inner, this.onExclusive);
  final AccountSync inner;
  final void Function() onExclusive;
  @override
  Future<T> exclusive<T>(String uid, Future<T> Function() change) {
    final future = inner.exclusive(uid, change);
    onExclusive();
    return future;
  }

  @override
  void clearAuthFailed(String uid) => inner.clearAuthFailed(uid);
  @override
  void requestFull(String uid, {Set<String>? keys}) =>
      inner.requestFull(uid, keys: keys);
}

void main() {
  late Fixture f;
  late String uid;
  late CloudSyncController sync;
  late CloudAccountRepository repo;
  var created = 0, read = 0, maintenance = 0, made = 0;
  var metered = false;
  late ReadCloudTags reader;
  Future<void> setup(Fixture fixture, {String kind = 'webdav'}) async {
    f = fixture;
    addTearDown(f.db.close);
    uid = await f.add(kind);
    f.probes[''] = const ScanProbe(caps: caps);
    f.files[''] = [
      for (var i = 0; i < 8; i++)
        RemoteEntry(locator: 'song$i', name: 'song$i'),
    ];
    created = read = maintenance = made = 0;
    metered = false;
    reader = (t, _) async => TagRead(path: t.locator);
    sync = CloudSyncController(
      f.db,
      (kind, address, user, {password, storedAuth}) {
        created++;
        expect(password, isNull);
        expect(storedAuth, {'password': 'secret'});
        return f;
      },
      (p) {
        made++;
        return EnrichRunner(f.db, (t, c) {
          read++;
          return reader(t, c);
        });
      },
      network: () => CloudNetwork(metered: metered, useMeteredData: false),
      interval: () => const Duration(days: 1),
      maintenance: () async {
        maintenance++;
      },
    );
    repo = CloudAccountRepository(f.db, sync.factory, sync, f);
    addTearDown(sync.dispose);
  }

  test('cloud services follow platform network cost without a UI override', () {
    final cost = _Cost();
    addTearDown(cost.dispose);
    final container = ProviderContainer(
      overrides: [
        networkCostProvider.overrideWithValue(cost),
        cloudServicesOverride(
          limiter: HostLimiter(),
          decode: (_, _) => throw UnimplementedError(),
          saveCover: (_) => throw UnimplementedError(),
        ),
      ],
    );
    addTearDown(container.dispose);
    final services = container.read(cloudServicesProvider);
    expect(services.metered(), isTrue);
    cost.update(NetworkCostLevel.unmetered);
    expect(services.metered(), isFalse);
    cost.update(NetworkCostLevel.metered);
    expect(services.metered(), isTrue);
  });

  test(
    'rebuilding services preserves the account controller and queue',
    () async {
      final fixture = Fixture();
      addTearDown(fixture.db.close);
      CloudServices services() => (
        factory: fixture.repo.factory,
        decode: (locator, _) async => TagRead(path: locator),
        saveCover: (_) async => 'key',
        metered: () => false,
      );
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(fixture.db),
          cloudServicesProvider.overrideWithValue(services()),
        ],
      );
      addTearDown(container.dispose);
      final first = container.read(cloudSyncProvider);
      first.reportAuthFailed('account');
      container.updateOverrides([
        appDatabaseProvider.overrideWithValue(fixture.db),
        cloudServicesProvider.overrideWithValue(services()),
      ]);
      expect(container.read(cloudSyncProvider), same(first));
      expect(
        container.read(cloudSyncProvider).status('account').phase,
        SyncPhase.needsLogin,
      );
      await pumpEventQueue();
    },
  );
  test(
    'saved remote work runs without listing after the last root is removed',
    () async {
      await setup(Fixture());
      await f.repo.addLibraryFolder(uid, '');
      await sync.trigger(uid);
      await f.db.customStatement(
        "UPDATE tracks SET in_library=1,tags_version=0 WHERE locator='song0'",
      );
      await f.repo.removeLibraryFolder(uid, '');
      read = 0;
      final checks = f.checks;
      await sync.trigger(uid);
      expect(read, 1);
      expect(f.checks, checks);
      expect(sync.status(uid).pending, 0);
    },
  );
  test('scheduled errors leave other accounts running', () async {
    await setup(Fixture());
    await f.repo.addLibraryFolder(uid, '');
    final bad = await f.add('webdav', 'https://bad');
    await f.repo.addLibraryFolder(bad, '');
    await f.db.customStatement(
      "UPDATE sources SET root='invalid' WHERE uid=?",
      [bad],
    );
    await sync.scheduled();
    expect(sync.status(bad).phase, SyncPhase.failed);
    expect(sync.status(uid).count, 8);
  });
  test('manual exceptions publish failure before rethrowing', () async {
    await setup(Fixture());
    await f.repo.addLibraryFolder(uid, '');
    reader = (_, _) async => throw Exception('decoder');
    await expectLater(sync.trigger(uid), throwsException);
    expect(sync.status(uid).phase, SyncPhase.failed);
  });
  test('removed accounts lose their blocked session', () async {
    await setup(Fixture());
    sync.reportAuthFailed(uid);
    await repo.remove(uid);
    expect(sync.status(uid).phase, SyncPhase.idle);
  });
  test('Subsonic never constructs a runner', () async {
    await setup(Fixture(), kind: 'subsonic');
    await sync.scheduled();
    await expectLater(sync.trigger(uid), throwsStateError);
    await expectLater(sync.fullRescan(uid), throwsStateError);
    await expectLater(sync.pauseEnrich(uid), throwsStateError);
    expect(created, 0);
    expect(made, 0);
    expect(sync.status(uid).count, isNull);
  });
  test(
    'file denial never blocks the account and retries follow new tracks',
    () async {
      await setup(Fixture());
      await f.repo.addLibraryFolder(uid, '');
      final calls = <String>[];
      reader = (t, _) async {
        calls.add(t.locator);
        if (t.locator == 'song0') throw SourceError.fromStatus(403);
        return TagRead(path: t.locator);
      };
      await sync.trigger(uid);
      expect(sync.status(uid).phase, SyncPhase.idle);
      expect(calls, hasLength(8));
      calls.clear();
      f.files['']!.add(const RemoteEntry(locator: 'new', name: 'new'));
      await sync.trigger(uid);
      expect(calls, ['new', 'song0']);
    },
  );
  test('listing authentication failure blocks retries until cleared', () async {
    await setup(Fixture());
    await f.repo.addLibraryFolder(uid, '');
    f.probeError = SourceError.fromStatus(401);
    await sync.trigger(uid);
    expect(sync.status(uid).phase, SyncPhase.needsLogin);
    f.probeError = null;
    await sync.scheduled();
    expect(created, 1);
    sync.clearAuthFailed(uid);
    await sync.trigger(uid);
    expect(read, 8);
  });
  test('four workers stop at first 401 and remain blocked across scheduled and manual work', () async {
    await setup(Fixture());
    await f.repo.addLibraryFolder(uid, '');
    var denied = 0;
    final started = Completer<void>();
    reader = (t, c) async {
      if (read > 4) throw StateError("Unexpected read after denial");
      if (read == 4) started.complete();
      if (t.locator == 'song0') {
        await started.future;
        denied++;
        throw SourceError.fromStatus(401);
      }
      final stopped = Completer<void>();
      c.listen(stopped.complete);
      await stopped.future;
      return TagRead(path: t.locator);
    };
    await sync.trigger(uid);
    expect(sync.status(uid).phase, SyncPhase.needsLogin);
    expect(read, 4);
    expect(denied, 1);
    await sync.scheduled();
    await sync.fullRescan(uid);
    expect(created, 1);
    expect(read, 4);
    sync.clearAuthFailed(uid);
    reader = (t, _) async => TagRead(path: t.locator);
    await sync.trigger(uid);
    expect(read, 12);
    expect(sync.status(uid).count, 8);
    expect(maintenance, 1);
  });
  test(
    'removal waits for the cancelled listing before retiring songs',
    () async {
      final slow = Slow();
      await setup(slow);
      await f.repo.addLibraryFolder(uid, '');
      final scan = sync.trigger(uid);
      await slow.entered.future;
      var removedDone = false;
      final removed = repo.removeLibraryFolder(uid, '')
        ..then((_) => removedDone = true);
      await pumpEventQueue();
      expect(removedDone, isFalse);
      expect(await repo.libraryFolders(uid).first, hasLength(1));
      slow.released.complete();
      await Future.wait([scan, removed]);
      expect(await repo.libraryFolders(uid).first, isEmpty);
      expect(sync.status(uid).phase, SyncPhase.noLibraryFolders);
      expect(await f.db.select(f.db.tracks).get(), isEmpty);
    },
  );
  test(
    'cancelling a queued edit restores sync status from busy to idle',
    () async {
      final slow = Slow();
      await setup(slow);
      await f.repo.addLibraryFolder(uid, '');
      final scan = sync.trigger(uid);
      await slow.entered.future;
      expect(sync.status(uid).phase, SyncPhase.checking);

      final token = CancelToken();
      final edit = repo.edit(uid, username: 'other', cancel: token);
      await pumpEventQueue();
      token.cancel();
      slow.released.complete();

      await expectLater(
        edit,
        throwsA(
          isA<SourceError>().having(
            (e) => e.kind,
            'kind',
            SourceErrorKind.cancelled,
          ),
        ),
      );
      await scan;
      expect((await f.repo.accounts.live(uid)).source.account, 'u');
      expect(sync.status(uid).phase, SyncPhase.idle);
    },
  );
  test('reconcile failure during interrupted busy change does not mask original error', () async {
    final slow = Slow();
    await setup(slow);
    await f.repo.addLibraryFolder(uid, '');
    final scan = sync.trigger(uid);
    await slow.entered.future;
    expect(sync.status(uid).phase, SyncPhase.checking);

    final change = sync.exclusive<void>(uid, () async {
      await f.db.close();
      throw StateError('original exclusive error');
    });
    await pumpEventQueue();
    slow.released.complete();

    await expectLater(
      change,
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          'original exclusive error',
        ),
      ),
    );
    await scan;
  });
  test('cancelling a queued edit preserves an auth block', () async {
    final slow = Slow();
    await setup(slow);
    await f.repo.addLibraryFolder(uid, '');
    final scan = sync.trigger(uid);
    await slow.entered.future;
    sync.reportAuthFailed(uid);
    expect(sync.status(uid).phase, SyncPhase.needsLogin);

    final token = CancelToken();
    final edit = repo.edit(uid, username: 'other', cancel: token);
    await pumpEventQueue();
    token.cancel();
    slow.released.complete();

    await expectLater(
      edit,
      throwsA(
        isA<SourceError>().having(
          (e) => e.kind,
          'kind',
          SourceErrorKind.cancelled,
        ),
      ),
    );
    await scan;
    expect((await f.repo.accounts.live(uid)).source.account, 'u');
    expect(sync.status(uid).phase, SyncPhase.needsLogin);
  });
  test('cancelling a queued edit preserves paused scan status', () async {
    await setup(Fixture());
    await f.repo.addLibraryFolder(uid, '');
    await sync.pauseEnrich(uid);
    await sync.trigger(uid);
    expect(sync.status(uid).phase, SyncPhase.enrichPaused);
    expect(sync.status(uid).pending, 8);

    final token = CancelToken();
    final cancellingRepo = CloudAccountRepository(
      f.db,
      sync.factory,
      _CancellingSync(sync, token.cancel),
      f,
    );
    await expectLater(
      cancellingRepo.edit(uid, username: 'other', cancel: token),
      throwsA(
        isA<SourceError>().having(
          (e) => e.kind,
          'kind',
          SourceErrorKind.cancelled,
        ),
      ),
    );
    expect((await f.repo.accounts.live(uid)).source.account, 'u');
    expect(sync.status(uid).phase, SyncPhase.enrichPaused);
    expect(sync.status(uid).pending, 8);
  });
  test(
    'cancelling a queued edit preserves rate-limited backoff status',
    () async {
      await setup(Fixture());
      await f.repo.addLibraryFolder(uid, '');
      f.probeError = SourceError.fromStatus(503);
      await sync.trigger(uid);
      f.probeError = null;
      expect(sync.status(uid).phase, SyncPhase.rateLimited);

      final token = CancelToken();
      final cancellingRepo = CloudAccountRepository(
        f.db,
        sync.factory,
        _CancellingSync(sync, token.cancel),
        f,
      );
      await expectLater(
        cancellingRepo.edit(uid, username: 'other', cancel: token),
        throwsA(
          isA<SourceError>().having(
            (e) => e.kind,
            'kind',
            SourceErrorKind.cancelled,
          ),
        ),
      );
      expect((await f.repo.accounts.live(uid)).source.account, 'u');
      expect(sync.status(uid).phase, SyncPhase.rateLimited);
      expect(sync.status(uid).error?.kind, SourceErrorKind.rateLimited);
    },
  );
  test(
    'metered override lasts one scan and pause preserves pending work',
    () async {
      await setup(Fixture());
      await sync.trigger(uid);
      expect(sync.status(uid).phase, SyncPhase.noLibraryFolders);
      await f.repo.addLibraryFolder(uid, '');
      metered = true;
      await sync.trigger(uid);
      expect(sync.status(uid).phase, SyncPhase.waitingUnmetered);
      expect(created, 0);
      await sync.pauseEnrich(uid);
      await sync.fullRescan(uid, allowMetered: true);
      expect(sync.status(uid).phase, SyncPhase.enrichPaused);
      expect(sync.status(uid).pending, 8);
      expect(read, 0);
      await sync.resumeEnrich(uid);
      expect(read, 0);
      metered = false;
      await sync.resumeEnrich(uid);
      expect(read, 8);
      expect(f.checks, 1);
    },
  );
  test(
    'metered full request survives until one unmetered scheduled pass',
    () async {
      final fixture = CountingFixture();
      await setup(fixture);
      await f.repo.addLibraryFolder(uid, '');
      await sync.trigger(uid);
      expect(fixture.listings, 1);
      metered = true;
      await sync.fullRescan(uid);
      await sync.scheduled();
      expect(sync.status(uid).phase, SyncPhase.waitingUnmetered);
      expect(fixture.listings, 1);
      metered = false;
      await sync.scheduled();
      expect(fixture.listings, 2);
      await sync.scheduled();
      expect(fixture.listings, 2);
    },
  );
  CloudSyncController startProvider(_Cost cost) {
    addTearDown(cost.dispose);
    final container = ProviderContainer(
      overrides: [
        networkCostProvider.overrideWithValue(cost),
        appDatabaseProvider.overrideWithValue(f.db),
        settingsStoreProvider.overrideWithValue(
          MemorySettingsStore()..write('cloud.fullRescanInterval', 'launch'),
        ),
        cloudServicesProvider.overrideWithValue((
          factory: sync.factory,
          decode: (locator, _) async => TagRead(path: locator),
          saveCover: (_) async => 'key',
          metered: () => cost.current != NetworkCostLevel.unmetered,
        )),
      ],
    );
    addTearDown(container.dispose);
    return container.read(cloudSyncProvider);
  }

  Future<void> waitFor(CloudSyncController controller, SyncPhase phase) async {
    await controller
        .watch(uid)
        .firstWhere((s) => s.phase == phase)
        .timeout(const Duration(seconds: 3));
  }

  test('Wi-Fi resumes startup and deferred scans only while waiting', () async {
    final fixture = CountingFixture();
    await setup(fixture);
    f.files[''] = [];
    await f.repo.addLibraryFolder(uid, '');
    final cost = _Cost();
    final controller = startProvider(cost);
    await waitFor(controller, SyncPhase.waitingUnmetered);
    cost.update(NetworkCostLevel.unmetered);
    await waitFor(controller, SyncPhase.checking);
    await waitFor(controller, SyncPhase.idle);
    expect(fixture.listings, 1);
    cost.update(NetworkCostLevel.metered);
    await controller.fullRescan(uid);
    expect(controller.status(uid).phase, SyncPhase.waitingUnmetered);
    cost.update(NetworkCostLevel.unmetered);
    await waitFor(controller, SyncPhase.checking);
    await waitFor(controller, SyncPhase.idle);
    expect(fixture.listings, 2);
    final before = created;
    cost.update(NetworkCostLevel.metered);
    cost.update(NetworkCostLevel.unmetered);
    await pumpEventQueue();
    expect(created, before);
  });

  test('cancelling a queued edit preserves waiting-for-Wi-Fi status and Wi-Fi arrival still resumes', () async {
    final fixture = CountingFixture();
    await setup(fixture);
    f.files[''] = [];
    await f.repo.addLibraryFolder(uid, '');
    final cost = _Cost();
    final controller = startProvider(cost);
    await waitFor(controller, SyncPhase.waitingUnmetered);
    await controller.fullRescan(uid);
    expect(controller.status(uid).phase, SyncPhase.waitingUnmetered);
    expect(fixture.listings, 0);

    final token = CancelToken();
    final cancellingRepo = CloudAccountRepository(
      f.db,
      controller.factory,
      _CancellingSync(controller, token.cancel),
      f,
    );
    await expectLater(
      cancellingRepo.edit(uid, username: 'other', cancel: token),
      throwsA(
        isA<SourceError>().having(
          (e) => e.kind,
          'kind',
          SourceErrorKind.cancelled,
        ),
      ),
    );
    expect((await f.repo.accounts.live(uid)).source.account, 'u');
    expect(controller.status(uid).phase, SyncPhase.waitingUnmetered);

    cost.update(NetworkCostLevel.unmetered);
    await waitFor(controller, SyncPhase.checking);
    await waitFor(controller, SyncPhase.idle);
    expect(fixture.listings, 1);
  });

  test(
    'launch interval refreshes a recent cursor once per container',
    () async {
      final fixture = CountingFixture();
      await setup(fixture);
      f.files[''] = [];
      await f.repo.addLibraryFolder(uid, '');
      await sync.trigger(uid);
      expect(fixture.listings, 1);
      final controller = startProvider(
        _Cost()..update(NetworkCostLevel.unmetered),
      );
      await waitFor(controller, SyncPhase.checking);
      await waitFor(controller, SyncPhase.idle);
      expect(fixture.listings, 2);
      await controller.scheduled();
      expect(fixture.listings, 2);
    },
  );

  test('scheduler wakes more often than the shortest interval', () async {
    await setup(Fixture());
    Duration? period;
    runZoned(
      sync.startSchedule,
      zoneSpecification: ZoneSpecification(
        createPeriodicTimer: (self, parent, zone, duration, callback) {
          period = duration;
          return parent.createPeriodicTimer(zone, duration, callback);
        },
      ),
    );
    expect(period, const Duration(minutes: 5));
    await pumpEventQueue();
  });
  test('scan settings map to elapsed time including the current launch', () {
    final start = DateTime.utc(2026);
    final now = start.add(const Duration(hours: 2));
    expect(
      fullScanInterval('launch', launchedAt: start, now: now),
      const Duration(hours: 2),
    );
    expect(fullScanInterval('15m'), const Duration(minutes: 15));
    expect(fullScanInterval('1h'), const Duration(hours: 1));
    expect(fullScanInterval('6h'), const Duration(hours: 6));
    expect(fullScanInterval('1d'), const Duration(days: 1));
    expect(fullScanInterval('7d'), const Duration(days: 7));
  });
  test('busy backs off without blocking other accounts', () async {
    await setup(Fixture());
    await f.repo.addLibraryFolder(uid, '');
    sync.reportError(uid, SourceError.fromStatus(503));
    await sync.trigger(uid);
    expect(sync.status(uid).phase, SyncPhase.rateLimited);
    expect(created, 0);
    final other = await f.add('webdav', 'https://other');
    await f.repo.addLibraryFolder(other, '');
    await sync.trigger(other);
    expect(created, 1);
    expect(sync.status(other).count, 8);
  });
  test('schedule considers the oldest root and missing keys', () {
    final now = DateTime.utc(2026, 2, 1);
    final cursor = ScanCursor(
      caps: caps,
      folders: {
        'a': FolderCursor(gen: 1, fullAt: now),
        'b': FolderCursor(
          gen: 1,
          fullAt: now.subtract(const Duration(days: 2)),
        ),
      },
    );
    final interval = fullScanInterval('1d');
    expect(needsFullScan(cursor, ['a'], now, interval), isFalse);
    expect(needsFullScan(cursor, ['a', 'b'], now, interval), isTrue);
    expect(needsFullScan(cursor, ['a', 'c'], now, interval), isTrue);
  });
}
