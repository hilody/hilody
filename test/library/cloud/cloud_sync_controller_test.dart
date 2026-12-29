import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/widgets.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/remote_library_folders.dart';
import 'package:hilody/src/library/data/cloud/cloud_connections.dart';
import 'package:hilody/src/library/data/scan/track_gc_runner.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_source_api/net.dart';
import 'package:hilody_source_api/testing.dart';
import 'package:logging/logging.dart';
import 'package:hilody/src/extension/domain/cloud_source_block.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/online/online_extension.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart'
    show cloudServicesOverride, retryCloudAccount;
import 'package:hilody/src/library/state/cloud/cloud_accounts_providers.dart';
import 'package:hilody/src/platform/data/network_cost/network_cost_holder.dart';
import 'package:hilody/src/platform/state/network_cost_provider.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/data/cloud/cloud_account_repository.dart';
import 'package:hilody/src/library/data/cloud/enrich_runner.dart';
import 'package:hilody/src/library/domain/cloud/network_rules.dart';
import 'package:hilody/src/library/domain/cloud/sync_schedule.dart';
import 'package:hilody/src/library/domain/scan/tag_read.dart';
import 'package:hilody/src/library/state/cloud/cloud_sync_controller.dart';

import '../../database/support/test_db.dart' show addTrack;
import '../../support/memory_settings_store.dart';
import 'fixture.dart';
import '../../support/test_cloud_connections.dart';

class _Cost extends NetworkCostHolder {
  @override
  Future<void> stopWatching() async {}
}

class _RetryFixture extends Fixture {
  final started = Completer<void>();
  final result = Completer<Result<ConnectionResult, SourceError>>();
  @override
  Future<Result<ConnectionResult, SourceError>> connect({
    required CancelToken cancel,
  }) {
    if (restored == null || started.isCompleted) {
      return super.connect(cancel: cancel);
    }
    started.complete();
    return result.future;
  }
}

class CountingFixture extends Fixture {
  DateTime? fullAt;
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
        folders: {
          '': FolderCursor(gen: listings, fullAt: fullAt ?? DateTime.now()),
        },
      ),
    );
  }
}

/// Records the folders of each full walk. [hold] makes the next walk wait until
/// it is cancelled, and completes once that walk has begun.
class _Folders extends Fixture {
  final calls = <Set<String>>[];
  Completer<void>? hold;
  @override
  Stream<ScanBatch> listAll(
    LibraryFolders scope, {
    ScanCursor? resume,
    required ScanStateReader state,
    required CancelToken cancel,
  }) async* {
    calls.add(scope.keys.toSet());
    if (hold case final entered?) {
      hold = null;
      final cancelled = Completer<void>();
      cancel.listen(cancelled.complete);
      entered.complete();
      await cancelled.future;
    }
    yield* super.listAll(scope, state: state, cancel: cancel);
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

class _LateProgressRunner extends EnrichRunner {
  _LateProgressRunner(super.db, super.read, this.entered);
  final Completer<void> entered;
  @override
  Future<int> run(
    String uid,
    CancelToken cancel, {
    int workers = 4,
    EnrichRetry? retry,
    void Function(int done)? progress,
  }) async {
    if (!entered.isCompleted) entered.complete();
    final cancelled = Completer<void>();
    cancel.listen(() {
      if (!cancelled.isCompleted) cancelled.complete();
    });
    await cancelled.future;
    progress?.call(1);
    return 1;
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

/// A source that scans, of a kind the app knows nothing about.
class _ScanOnly implements CloudSource {
  _ScanOnly(this.provider);
  final Fixture provider;
  int opens = 0;
  CloudSourceBlock? block;

  late final connections = CloudConnections(
    http: SourceHttpClient(),
    sourceOf: (kind) => kind == this.kind ? this : null,
    blockOf: (_) => block,
  );

  @override
  String get kind => 'scan-only';
  @override
  CloudSourceTraits get traits => const CloudSourceTraits(
    browseView: CloudBrowseView.folder,
    savesCollections: false,
    scansIntoLibrary: true,
    hasFileNames: true,
    refreshesSongs: false,
    loginInKeyring: false,
    songsDirectlyInFolder: false,
  );
  @override
  Result<String, SourceAddressError> normalizeRoot(String input) => Ok(input);
  @override
  bool sameServer(String rootA, String rootB) => rootA == rootB;
  @override
  Object? browse(StorageProvider provider, String accountUid) => null;
  @override
  StorageProvider open(CloudOpenRequest request) {
    opens++;
    return provider;
  }
}

/// An account of [kind] with a mount and one library folder, the whole account.
Future<int> _account(AppDatabase db, String kind) async {
  final id = await db
      .into(db.sources)
      .insert(
        SourcesCompanion.insert(
          uid: kind,
          kind: kind,
          name: kind,
          root: const Value('root'),
          configJson: const Value('{"auth":{"token":"t"}}'),
          addedAt: 0,
          updatedAt: 0,
        ),
      );
  await db
      .into(db.sourceMounts)
      .insert(SourceMountsCompanion.insert(sourceId: Value(id), addedAt: 0));
  await addRemoteLibraryFolder(db, id, '', '', 0);
  return id;
}

void main() {
  late Fixture f;
  late String uid;
  late CloudSyncController sync;
  late CloudAccountRepository repo;
  var created = 0, read = 0, maintenance = 0, made = 0;
  var metered = false;
  late ReadCloudTags reader;
  Future<void> setup(
    Fixture fixture, {
    String kind = 'webdav',
    CloudConnections? opener,
  }) async {
    f = fixture;
    addTearDown(f.db.close);
    if (opener == null) uid = await f.add(kind);
    f.probes[''] = const ScanProbe(caps: caps);
    f.files[''] = [
      for (var i = 0; i < 8; i++)
        RemoteEntry(locator: 'song$i', name: 'song$i'),
    ];
    created = read = maintenance = made = 0;
    metered = false;
    reader = (t, _) async => TagRead(path: t.locator);
    final connections =
        opener ??
        testCloudConnections((kind, request) {
          created++;
          expect(request.password, isNull);
          expect(request.storedAuth, {'password': 'secret'});
          return f;
        });
    sync = CloudSyncController(
      f.db,
      () => connections,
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
    repo = CloudAccountRepository(f.db, sync.connections(), sync, f);
    addTearDown(sync.dispose);
  }

  for (final (scenario, lateSuccess, edit) in [
    ('failure after a password change', false, true),
    ('success after a password change and new denial', true, true),
    ('failure after a newer successful retry', false, false),
  ]) {
    testWidgets('retry ignores stale $scenario', (t) async {
      final fixture = (await t.runAsync(() async => _RetryFixture()))!;
      await t.runAsync(() => setup(fixture, kind: 'subsonic'));
      late WidgetRef ref;
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            cloudSyncProvider.overrideWithValue(sync),
            cloudAccountRepositoryProvider.overrideWithValue(f.repo),
          ],
          child: Consumer(
            builder: (_, r, _) {
              ref = r;
              return const SizedBox();
            },
          ),
        ),
      );
      await t.runAsync(() async {
        sync.reportError(uid, const SourceError(SourceErrorKind.unreachable));
        final pending = retryCloudAccount(ref, uid);
        await fixture.started.future;
        if (edit) {
          await f.repo.edit(uid, password: 'fresh');
          sync.clearAuthFailed(uid);
        } else {
          await retryCloudAccount(ref, uid);
          expect(sync.status(uid).phase, SyncPhase.idle);
        }
        if (lateSuccess) sync.reportAuthFailed(uid);
        fixture.result.complete(
          lateSuccess
              ? const Ok(ConnectionResult(auth: {}))
              : const Err(SourceError(SourceErrorKind.authFailed)),
        );
        await pending;
        expect(
          sync.status(uid).phase,
          lateSuccess ? SyncPhase.needsLogin : SyncPhase.idle,
        );
        sync.reportError(uid, const SourceError(SourceErrorKind.unreachable));
        await retryCloudAccount(ref, uid);
        expect(sync.status(uid).phase, SyncPhase.idle);
      });
    });
  }

  testWidgets('retry leaves a source this build cannot use alone', (t) async {
    final http = SourceHttpClient();
    addTearDown(http.close);
    await t.runAsync(() async {
      await setup(
        Fixture(),
        opener: CloudConnections(
          http: http,
          sourceOf: (_) => null,
          blockOf: (_) => CloudSourceBlock.notRegistered,
        ),
      );
      // Added by hand: no repository adds a kind without a source.
      uid = 'gone';
      final id = await f.db
          .into(f.db.sources)
          .insert(
            SourcesCompanion.insert(
              uid: uid,
              kind: 'nope',
              name: 'server',
              root: const Value('http://a.example'),
              addedAt: 0,
              updatedAt: 0,
            ),
          );
      await f.db
          .into(f.db.sourceMounts)
          .insert(
            SourceMountsCompanion.insert(sourceId: Value(id), addedAt: 0),
          );
    });
    late WidgetRef ref;
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          cloudSyncProvider.overrideWithValue(sync),
          cloudAccountRepositoryProvider.overrideWithValue(repo),
        ],
        child: Consumer(
          builder: (_, r, _) {
            ref = r;
            return const SizedBox();
          },
        ),
      ),
    );
    await t.runAsync(() async {
      sync.reportError(uid, const SourceError(SourceErrorKind.unreachable));
      final before = sync.status(uid);
      expect(before.phase, SyncPhase.failed);
      await retryCloudAccount(ref, uid);
      expect(f.connects, 0);
      expect(sync.status(uid), same(before));
    });
  });

  test('the factory refuses a kind no source registered', () {
    final container = ProviderContainer(
      overrides: [
        extensionRegistryProvider.overrideWithValue(
          ExtensionRegistry()..install(const [OnlineExtension()]),
        ),
        networkCostProvider.overrideWithValue(_Cost()),
        cloudServicesOverride(
          limiter: HostLimiter(),
          decode: (_, _) => throw UnimplementedError(),
          saveCover: (_) => throw UnimplementedError(),
        ),
      ],
    );
    addTearDown(container.dispose);
    final connections = container.read(cloudServicesProvider).connections;
    expect(
      () => connections.openCheck('other', root: 'http://a.example'),
      throwsA(
        isA<CloudSourceBlocked>().having(
          (e) => e.reason,
          'reason',
          CloudSourceBlock.notRegistered,
        ),
      ),
    );
  });

  test('cloud services follow platform network cost without a UI override', () {
    final cost = _Cost();
    addTearDown(cost.dispose);
    final container = ProviderContainer(
      overrides: [
        networkCostProvider.overrideWithValue(cost),
        extensionRegistryProvider.overrideWithValue(
          ExtensionRegistry()..install(const [OnlineExtension()]),
        ),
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
        connections: fixture.repo.connections,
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
  test('the schedule starts nothing for an unknown source', () async {
    await setup(Fixture());
    final id = await f.db
        .into(f.db.sources)
        .insert(
          SourcesCompanion.insert(
            uid: 'other',
            kind: 'other',
            name: 'other',
            root: const Value(''),
            addedAt: 0,
            updatedAt: 0,
          ),
        );
    await f.db
        .into(f.db.sourceMounts)
        .insert(SourceMountsCompanion.insert(sourceId: Value(id), addedAt: 0));
    await sync.scheduled();
    await sync.whenIdle();
    expect(sync.status('other').phase, SyncPhase.idle);
  });
  Future<_ScanOnly> scanOnly() async {
    final fixture = Fixture();
    final source = _ScanOnly(fixture);
    await setup(fixture, opener: source.connections);
    await _account(f.db, source.kind);
    return source;
  }

  Future<List<Track>> songs() => f.db.select(f.db.tracks).get();

  test('the schedule scans any source that scans', () async {
    await scanOnly();
    await sync.scheduled();
    await sync.whenIdle();
    expect(await songs(), hasLength(8));
    expect(sync.status('scan-only').count, 8);
  });
  test('a locked source is left alone in the background', () async {
    final source = await scanOnly();
    await sync.scheduled();
    await sync.whenIdle();
    source.block = CloudSourceBlock.locked;
    f.files['']!.add(const RemoteEntry(locator: 'new', name: 'new'));
    final before = sync.status('scan-only');
    final opens = source.opens;
    await sync.scheduled();
    sync.requestFull('scan-only');
    await sync.whenIdle();
    await sync.whenIdle('scan-only');
    expect(source.opens, opens);
    expect(sync.status('scan-only'), same(before));
    expect(await songs(), hasLength(8));
    source.block = null;
    await sync.scheduled();
    await sync.whenIdle();
    expect(await songs(), hasLength(9));
  });
  test('a manual scan of a locked source says why', () async {
    final source = await scanOnly();
    await sync.scheduled();
    await sync.whenIdle();
    source.block = CloudSourceBlock.locked;
    final before = sync.status('scan-only');
    await expectLater(
      sync.fullRescan('scan-only'),
      throwsA(isA<CloudSourceBlocked>()),
    );
    expect(sync.status('scan-only'), same(before));
  });
  test('a kind without a source keeps its songs', () async {
    await setup(Fixture());
    final id = await _account(f.db, 'gone');
    await addTrack(f.db, id, locator: 'here.mp3');
    await addTrack(f.db, id, locator: 'saved.mp3', status: TrackStatus.remote);
    await f.db.customStatement('UPDATE tracks SET in_library=1');
    final before = await songs();
    await sync.scheduled();
    await sync.whenIdle();
    await runTrackGc(f.db, now: DateTime.utc(2100).millisecondsSinceEpoch);
    expect(await songs(), before);
    expect(created, 0);
  });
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
    await sync.whenIdle();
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
    await sync.whenIdle();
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
    await sync.whenIdle();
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
    await sync.whenIdle();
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
    final logs = <LogRecord>[];
    final sub = Logger.root.onRecord.listen(logs.add);
    addTearDown(sub.cancel);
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
    final warnings = logs.where((r) => r.level >= Level.WARNING).toList();
    expect(warnings, isNotEmpty);
    expect(warnings.any((r) => r.message.contains('reconcile')), isTrue);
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
      sync.connections(),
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
        sync.connections(),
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
      await sync.whenIdle();
      expect(sync.status(uid).phase, SyncPhase.waitingUnmetered);
      expect(fixture.listings, 1);
      metered = false;
      await sync.scheduled();
      await sync.whenIdle();
      expect(fixture.listings, 2);
      await sync.scheduled();
      await sync.whenIdle();
      expect(fixture.listings, 2);
    },
  );
  CloudSyncController startProvider(_Cost cost, {bool mobileData = true}) {
    addTearDown(cost.dispose);
    final container = ProviderContainer(
      overrides: [
        networkCostProvider.overrideWithValue(cost),
        mobileDataDeviceProvider.overrideWithValue(mobileData),
        appDatabaseProvider.overrideWithValue(f.db),
        settingsStoreProvider.overrideWithValue(
          MemorySettingsStore()..write('cloud.fullRescanInterval', 'launch'),
        ),
        cloudServicesProvider.overrideWithValue((
          connections: sync.connections(),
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

  test('a metered network does not hold a scan on Linux', () async {
    final fixture = CountingFixture();
    await setup(fixture);
    f.files[''] = [];
    await f.repo.addLibraryFolder(uid, '');
    final controller = startProvider(_Cost(), mobileData: false);
    await waitFor(controller, SyncPhase.checking);
    await waitFor(controller, SyncPhase.idle);
    expect(fixture.listings, 1);
  });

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
      controller.connections(),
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
      await controller.whenIdle();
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

  test(
    'pausing mid-enrichment keeps paused status when cancellation throws',
    () async {
      await setup(Fixture());
      await f.repo.addLibraryFolder(uid, '');
      final entered = Completer<void>();
      reader = (t, c) async {
        if (!entered.isCompleted) entered.complete();
        final done = Completer<void>();
        c.listen(() {
          if (!done.isCompleted) done.complete();
        });
        await done.future;
        throw const SourceError(SourceErrorKind.cancelled);
      };
      final scan = sync.trigger(uid);
      await entered.future;
      expect(sync.status(uid).phase, SyncPhase.enriching);
      await sync.pauseEnrich(uid);
      await scan;
      expect(sync.status(uid).phase, SyncPhase.enrichPaused);
      expect(sync.status(uid).pending, 8);

      final beforeResume = read;
      reader = (t, _) async => TagRead(path: t.locator);
      await sync.resumeEnrich(uid);
      expect(sync.status(uid).phase, SyncPhase.idle);
      expect(read - beforeResume, 8);
    },
  );

  test(
    'pausing mid-enrichment ignores late progress emitted after cancel',
    () async {
      await setup(Fixture());
      await f.repo.addLibraryFolder(uid, '');
      final entered = Completer<void>();
      final lateSync = CloudSyncController(
        f.db,
        sync.connections,
        (_) => _LateProgressRunner(f.db, reader, entered),
        network: () =>
            const CloudNetwork(metered: false, useMeteredData: false),
        interval: () => const Duration(days: 1),
        maintenance: () async {},
      );
      addTearDown(lateSync.dispose);
      final scan = lateSync.trigger(uid);
      await entered.future;
      expect(lateSync.status(uid).phase, SyncPhase.enriching);
      await lateSync.pauseEnrich(uid);
      await scan;
      expect(lateSync.status(uid).phase, SyncPhase.enrichPaused);
    },
  );

  test(
    'background sync logs unexpected error type without leaking message text',
    () async {
      await setup(Fixture());
      await f.repo.addLibraryFolder(uid, '');
      final logs = <LogRecord>[];
      final sub = Logger.root.onRecord.listen(logs.add);
      addTearDown(sub.cancel);
      reader = (_, _) async =>
          throw StateError('https://secret.example/token=abc123');
      await sync.scheduled();
      await sync.whenIdle();
      expect(sync.status(uid).phase, SyncPhase.failed);
      final warnings = [
        for (final record in logs)
          if (record.level >= Level.WARNING) record.message,
      ];
      expect(warnings, [
        contains('StateError'),
        'cloud sync failed: protocol, was enriching',
      ]);
      for (final record in logs) {
        expect(
          '${record.message} ${record.error} ${record.stackTrace}',
          isNot(contains('secret.example')),
        );
        expect(
          '${record.message} ${record.error} ${record.stackTrace}',
          isNot(contains('abc123')),
        );
      }
    },
  );

  test('the log of a failed sync carries the status it has', () async {
    await setup(Fixture());
    final logs = <LogRecord>[];
    final sub = Logger.root.onRecord.listen(logs.add);
    addTearDown(sub.cancel);
    sync.reportError(
      uid,
      const SourceError(SourceErrorKind.unreachable, statusCode: 503),
    );
    expect(
      [
        for (final record in logs)
          if (record.level >= Level.WARNING) record.message,
      ],
      [startsWith('cloud sync failed: unreachable 503, was ')],
    );
  });

  test('a rate limit is logged with its wait', () async {
    await setup(Fixture());
    final logs = <LogRecord>[];
    final sub = Logger.root.onRecord.listen(logs.add);
    addTearDown(sub.cancel);
    sync.reportError(
      uid,
      const SourceError(
        SourceErrorKind.rateLimited,
        retryAfter: Duration(seconds: 420),
      ),
    );
    sync.reportError(uid, const SourceError(SourceErrorKind.rateLimited));
    expect(
      [
        for (final record in logs)
          if (record.level >= Level.WARNING) record.message,
      ],
      [
        startsWith('cloud sync rate limited: wait 420 s, was '),
        'cloud sync rate limited: wait 60 s (none given), was rateLimited',
      ],
    );
    expect(sync.status(uid).phase, SyncPhase.rateLimited);
  });

  test(
    'background sync skips absent account rows without marking them failed',
    () async {
      await setup(Fixture());
      sync.requestFull('absent-account-uid');
      await pumpEventQueue();
      expect(sync.status('absent-account-uid').phase, SyncPhase.idle);
    },
  );

  test('pausing mid-enrichment keeps a queued full rescan', () async {
    final fixture = CountingFixture();
    await setup(fixture);
    await f.repo.addLibraryFolder(uid, '');
    final entered = Completer<void>();
    reader = (t, c) async {
      if (!entered.isCompleted) entered.complete();
      final done = Completer<void>();
      c.listen(() {
        if (!done.isCompleted) done.complete();
      });
      await done.future;
      throw const SourceError(SourceErrorKind.cancelled);
    };
    final scan = sync.trigger(uid);
    await entered.future;
    expect(fixture.listings, 1);
    expect(sync.status(uid).phase, SyncPhase.enriching);

    final rescan = sync.fullRescan(uid);
    await sync.pauseEnrich(uid);
    await Future.wait([scan, rescan]);
    expect(fixture.listings, 2);
    expect(sync.status(uid).phase, SyncPhase.enrichPaused);
    expect(sync.status(uid).pending, 8);
  });

  test('scheduled passes start other accounts while one is busy and never queue the same account twice', () async {
    final slow = Slow();
    await setup(slow);
    await f.repo.addLibraryFolder(uid, '');
    final fast = await f.add('webdav', 'https://fast');
    await f.repo.addLibraryFolder(fast, '');
    // Put slow first in newest-first order so the pass reaches slow before fast.
    await f.db.customStatement(
      'UPDATE sources SET added_at = added_at + 1000 WHERE uid = ?',
      [uid],
    );
    var slowScans = 0;
    var fastScans = 0;
    final connections = testCloudConnections((kind, request) {
      if (request.root!.contains('fast')) {
        fastScans++;
        return FakeScanProvider(
          files: {'': const []},
          probes: {'': const ScanProbe(caps: caps)},
        );
      }
      slowScans++;
      return slow;
    });
    final serialSync = CloudSyncController(
      f.db,
      () => connections,
      (p) => EnrichRunner(f.db, reader),
      network: () => const CloudNetwork(metered: false, useMeteredData: false),
      interval: () => const Duration(days: 1),
      maintenance: () async {},
    );
    addTearDown(serialSync.dispose);

    await serialSync.scheduled();
    await slow.entered.future;
    await serialSync.whenIdle(fast);
    expect(fastScans, 1);

    // A second pass while slow still runs scans fast again without re-queueing slow.
    await serialSync.scheduled();
    await serialSync.whenIdle(fast);
    expect(fastScans, 2);

    slow.released.complete();
    await serialSync.whenIdle(uid);
    expect(slowScans, 1);
  });

  test(
    'scheduled passes do not queue an account that already has a pending start',
    () async {
      final fixture = CountingFixture();
      await setup(fixture);
      await f.repo.addLibraryFolder(uid, '');

      // Hold the account queue in exclusive so running stays null while starts queue.
      final gate = Completer<void>();
      final hold = sync.exclusive<void>(uid, () => gate.future);
      await sync.scheduled();
      await sync.scheduled();
      gate.complete();
      await hold;
      await sync.whenIdle(uid);
      expect(created, 1);
      expect(fixture.listings, 1);
    },
  );

  test('scheduled pass handles account stream errors cleanly', () async {
    await setup(Fixture());
    final logs = <LogRecord>[];
    final sub = Logger.root.onRecord.listen(logs.add);
    addTearDown(sub.cancel);
    await f.db.close();
    await expectLater(sync.scheduled(), completes);
    final warnings = logs.where((r) => r.level >= Level.WARNING).toList();
    expect(warnings, isNotEmpty);
  });

  test('full rescan requested during rate-limit backoff runs after backoff expires', () async {
    final fixture = CountingFixture();
    await setup(fixture);
    await f.repo.addLibraryFolder(uid, '');
    var clock = DateTime.utc(2026, 12, 18, 10);
    fixture.fullAt = clock;
    final timedSync = CloudSyncController(
      f.db,
      sync.connections,
      (p) => EnrichRunner(f.db, reader),
      network: () => const CloudNetwork(metered: false, useMeteredData: false),
      interval: () => const Duration(days: 1),
      maintenance: () async {},
      now: () => clock,
    );
    addTearDown(timedSync.dispose);

    await timedSync.trigger(uid);
    expect(fixture.listings, 1);

    timedSync.reportError(
      uid,
      SourceError.fromStatus(503, retryAfter: const Duration(minutes: 1)),
    );
    expect(timedSync.status(uid).phase, SyncPhase.rateLimited);

    clock = clock.add(const Duration(seconds: 10));
    await timedSync.fullRescan(uid);
    expect(timedSync.status(uid).phase, SyncPhase.rateLimited);
    expect(fixture.listings, 1);

    clock = clock.add(const Duration(minutes: 2));
    await timedSync.scheduled();
    await timedSync.whenIdle();
    expect(fixture.listings, 2);
    expect(timedSync.status(uid).phase, SyncPhase.idle);

    // Next scheduled pass does not repeat the full rescan.
    clock = clock.add(const Duration(minutes: 5));
    await timedSync.scheduled();
    await timedSync.whenIdle();
    expect(fixture.listings, 2);
  });

  test('successful edit while waiting for Wi-Fi keeps waiting state and resumes on Wi-Fi', () async {
    final fixture = CountingFixture();
    await setup(fixture);
    f.files[''] = [];
    await f.repo.addLibraryFolder(uid, '');
    final cost = _Cost();
    final controller = startProvider(cost);
    await waitFor(controller, SyncPhase.waitingUnmetered);
    expect(fixture.listings, 0);

    final realRepo = CloudAccountRepository(
      f.db,
      controller.connections(),
      controller,
      f,
    );
    await realRepo.edit(uid, username: 'renamed');
    expect(controller.status(uid).phase, SyncPhase.waitingUnmetered);

    cost.update(NetworkCostLevel.unmetered);
    await waitFor(controller, SyncPhase.checking);
    await waitFor(controller, SyncPhase.idle);
    expect(fixture.listings, 1);
  });

  test('stored sync count uses visible library tracks excluding hidden and including saved remote', () async {
    await setup(Fixture());
    await f.repo.addLibraryFolder(uid, '');
    await sync.trigger(uid);
    final sourceId = (await f.repo.accounts.live(uid)).source.id;
    await f.db.customStatement(
      "UPDATE tracks SET excluded_at = 1 WHERE source_id = ? AND locator IN ('song0', 'song1')",
      [sourceId],
    );
    await f.db.customStatement(
      "UPDATE tracks SET dup_hidden = 1 WHERE source_id = ? AND locator = 'song2'",
      [sourceId],
    );
    await addTrack(f.db, sourceId, locator: 'saved-1', status: 'remote');
    await addTrack(f.db, sourceId, locator: 'saved-2', status: 'remote');
    await f.db.customStatement(
      "UPDATE tracks SET in_library = 1 WHERE source_id = ? AND locator IN ('saved-1', 'saved-2')",
      [sourceId],
    );
    await addTrack(f.db, sourceId, locator: 'unsaved-1', status: 'remote');

    await sync.exclusive<void>(uid, () async {});
    // 8 present - 2 excluded - 1 duplicate-hidden + 2 saved remote = 7.
    expect(sync.status(uid).count, 7);
  });

  test('removing the last folder with saved pending tracks keeps enrichPaused with recomputed progress', () async {
    await setup(Fixture());
    await f.repo.addLibraryFolder(uid, '');
    await sync.pauseEnrich(uid);
    await sync.trigger(uid);
    expect(sync.status(uid).phase, SyncPhase.enrichPaused);
    expect(sync.status(uid).pending, 8);

    final sourceId = (await f.repo.accounts.live(uid)).source.id;
    await f.db.customStatement(
      "UPDATE tracks SET in_library = 1 WHERE source_id = ? AND locator IN ('song0', 'song1', 'song2', 'song3', 'song4')",
      [sourceId],
    );

    await repo.removeLibraryFolder(uid, '');
    expect(sync.status(uid).phase, SyncPhase.enrichPaused);
    expect(sync.status(uid).pending, 5);
    expect(sync.status(uid).done, 0);
    expect(sync.status(uid).count, 5);

    // Waiting for Wi-Fi and login failure still take precedence over pause.
    metered = true;
    await sync.trigger(uid);
    expect(sync.status(uid).phase, SyncPhase.waitingUnmetered);
    await sync.exclusive<void>(uid, () async {});
    expect(sync.status(uid).phase, SyncPhase.waitingUnmetered);

    sync.reportAuthFailed(uid);
    await sync.exclusive<void>(uid, () async {});
    expect(sync.status(uid).phase, SyncPhase.needsLogin);
  });

  Future<_Folders> folders() async {
    final fixture = _Folders();
    await setup(fixture);
    for (final key in ['old', 'a', 'b', 'c', 'd', 'e']) {
      f.probes[key] = const ScanProbe(caps: caps);
      f.files[key] = [RemoteEntry(locator: '$key/song', name: 'song')];
    }
    return fixture;
  }

  Future<void> add(List<String> keys) async {
    for (final key in keys) {
      await repo.addLibraryFolder(uid, key);
    }
    await sync.whenIdle(uid);
  }

  Future<Set<String>> located() async => {
    for (final song in await songs()) song.locator,
  };

  test('folders added in a row are each walked once, old ones not', () async {
    final fixture = await folders();
    await add(['old']);
    fixture.calls.clear();
    await add(['a', 'b', 'c', 'd', 'e']);
    expect(fixture.calls, [
      {'a', 'b', 'c', 'd', 'e'},
    ]);
    expect(await located(), hasLength(6));
  });

  test('a folder added during a walk leaves the first one owed', () async {
    final fixture = await folders();
    final entered = fixture.hold = Completer<void>();
    await repo.addLibraryFolder(uid, 'a');
    await entered.future;
    await add(['b']);
    expect(fixture.calls, [
      {'a'},
      {'a', 'b'},
    ]);
    expect(await located(), {'a/song', 'b/song'});
  });

  test('a scan of one folder takes the owed ones along', () async {
    final fixture = await folders();
    await add(['a']);
    metered = true;
    await add(['b']);
    metered = false;
    fixture.calls.clear();
    await sync.trigger(uid, keys: {'a'});
    expect(fixture.calls, [
      {'a', 'b'},
    ]);
  });

  test('a rescan of everything cut by an edit still walks it all', () async {
    final fixture = await folders();
    await add(['a', 'b']);
    fixture.calls.clear();
    final entered = fixture.hold = Completer<void>();
    final rescan = sync.fullRescan(uid);
    await entered.future;
    await add(['c']);
    await rescan;
    expect(fixture.calls.last, {'a', 'b', 'c'});
  });

  test('an owed folder that was removed is not walked', () async {
    final fixture = await folders();
    final entered = fixture.hold = Completer<void>();
    await repo.addLibraryFolder(uid, 'a');
    await entered.future;
    await repo.removeLibraryFolder(uid, 'a');
    await add(['b']);
    expect(fixture.calls.last, {'b'});
  });

  test('a removal that cuts a walk short starts it again at once', () async {
    final fixture = await folders();
    await add(['old']);
    fixture.calls.clear();
    final entered = fixture.hold = Completer<void>();
    await repo.addLibraryFolder(uid, 'a');
    await entered.future;
    await repo.removeLibraryFolder(uid, 'old');
    await pumpEventQueue();
    await sync.whenIdle(uid);
    expect(fixture.calls, [
      {'a'},
      {'a'},
    ]);
    expect(await located(), contains('a/song'));
  });

  for (final (name, folder, mobile) in [
    ('that lists', true, false),
    ('with no Library folders', false, false),
    ('kept off mobile data', true, true),
  ]) {
    test('a background pass $name keeps a lost account marked', () async {
      await setup(Fixture());
      if (folder) await f.repo.addLibraryFolder(uid, '');
      metered = mobile;
      const lost = SourceError(SourceErrorKind.unreachable);
      f.probeError = lost;
      sync.reportError(uid, lost);
      final phases = <SyncPhase>[];
      final sub = sync.watch(uid).listen((s) => phases.add(s.phase));
      // The stream ends with the controller, which is closed after this.
      addTearDown(() => unawaited(sub.cancel()));
      await Future<void>.delayed(Duration.zero);

      await sync.scheduled();
      await sync.whenIdle();
      await Future<void>.delayed(Duration.zero);
      expect(phases, everyElement(SyncPhase.failed));

      f.probeError = null;
      created = 0;
      await sync.scheduled();
      await sync.whenIdle();
      final asks = folder && !mobile;
      expect(created > 0, asks);
      expect(sync.status(uid).phase, asks ? SyncPhase.idle : SyncPhase.failed);
    });
  }

  test('Wi-Fi coming back asks a lost account at once', () async {
    await setup(Fixture());
    await f.repo.addLibraryFolder(uid, '');
    sync.reportError(uid, const SourceError(SourceErrorKind.unreachable));
    metered = true;
    await sync.scheduled();
    await sync.whenIdle();
    expect(sync.status(uid).phase, SyncPhase.failed);

    metered = false;
    sync.resumeWaiting();
    await sync.whenIdle();
    expect(sync.status(uid).phase, SyncPhase.idle);
  });

  test('a scan the user asks for shows progress on a lost account', () async {
    await setup(Fixture());
    await f.repo.addLibraryFolder(uid, '');
    const lost = SourceError(SourceErrorKind.unreachable);
    f.probeError = lost;
    sync.reportError(uid, lost);
    final phases = <SyncPhase>[];
    final sub = sync.watch(uid).listen((s) => phases.add(s.phase));
    addTearDown(() => unawaited(sub.cancel()));
    await Future<void>.delayed(Duration.zero);

    await sync.trigger(uid);
    await Future<void>.delayed(Duration.zero);
    expect(phases, contains(SyncPhase.checking));
    expect(phases.last, SyncPhase.failed);
  });

  test('a failed walk leaves its folder owed', () async {
    final fixture = await folders();
    await add(['old']);
    fixture.calls.clear();
    f.probeError = const SourceError(SourceErrorKind.unreachable);
    await add(['a']);
    expect(sync.status(uid).phase, SyncPhase.failed);
    f.probeError = null;
    await add(['b']);
    expect(fixture.calls, [
      {'a', 'b'},
    ]);
  });

  test('folders added on mobile data are walked alone on Wi-Fi', () async {
    final fixture = await folders();
    await add(['old']);
    fixture.calls.clear();
    metered = true;
    await add(['a', 'b']);
    expect(sync.status(uid).phase, SyncPhase.waitingUnmetered);
    metered = false;
    sync.resumeWaiting();
    await sync.whenIdle(uid);
    expect(fixture.calls, [
      {'a', 'b'},
    ]);
  });
}
