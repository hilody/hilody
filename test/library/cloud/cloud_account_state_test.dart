import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/extension/domain/cloud_source_block.dart';
import 'package:hilody/src/extension/domain/license.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart';
import 'package:hilody/src/media/domain/cloud_account_states.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody/src/online/online_extension.dart';
import 'package:hilody/src/platform/domain/network_cost.dart';
import 'package:hilody/src/platform/state/network_cost_provider.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/playback/state/cloud_account_resolver.dart';

import '../../database/support/test_db.dart';
import '../../online/proxy/support/scripted_network_cost.dart';
import '../../support/fake_cloud_source.dart';
import '../../support/memory_settings_store.dart';

class _License implements LicenseService {
  var status = LicenseStatus.locked;
  final controller = StreamController<void>.broadcast(sync: true);
  @override
  LicenseStatus statusOf(ProFeature feature) => status;
  @override
  Stream<void> get changes => controller.stream;

  void set(LicenseStatus value) {
    status = value;
    controller.add(null);
  }
}

class _App {
  final cost = ScriptedCost(sync: true);
  final db = openTestDb();
  final license = _License();
  var statusAsks = 0;
  late final container = ProviderContainer(
    retry: (_, _) => null,
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
      extensionRegistryProvider.overrideWithValue(
        ExtensionRegistry()
          ..install(const [OnlineExtension()])
          ..addCloudSource(
            fakeCloudEntry(
              FakeCloudServer(),
              requiredFeature: const ProFeature('pro'),
            ),
          ),
      ),
      licenseServiceProvider.overrideWithValue(license),
      networkCostProvider.overrideWithValue(cost),
      cloudAccountStatesOverride(
        (t) => t.cloudSourceUid == null
            ? null
            : (uid: t.cloudSourceUid!, gone: t.cloudGone),
      ),
      cloudStatusProvider.overrideWith((ref, uid) {
        statusAsks++;
        return Stream.value(const CloudSyncStatus(SyncPhase.idle));
      }),
    ],
  );

  Future<void> add(String uid, String kind) => db
      .into(db.sources)
      .insert(
        SourcesCompanion.insert(
          uid: uid,
          kind: kind,
          name: '$uid box',
          addedAt: 0,
          updatedAt: 0,
        ),
      );

  CloudAccountState? _state;
  String? _shown;

  /// What the resolver answers to a list row of [uid], after it settled. The
  /// row is built once, so only what the resolver watches can change it.
  Future<CloudAccountState?> row(WidgetTester tester, String uid) async {
    if (_shown != uid) {
      _shown = uid;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: Consumer(
            key: ValueKey(uid),
            builder: (context, ref, _) {
              _state = container.read(cloudAccountResolverProvider)!(
                ref,
                _track(uid),
              );
              return const SizedBox();
            },
          ),
        ),
      );
    }
    for (var i = 0; i < 5; i++) {
      await pumpEventQueue();
      await tester.pump();
    }
    return _state;
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await db.close();
  }
}

TrackInfo _track(String uid) => TrackInfo(
  id: const TrackId(1),
  title: 'Song',
  status: TrackAvailability.present,
  relPath: 'a.flac',
  cloudSourceUid: uid,
);

void main() {
  test('removed, then unusable, then gone, then the status', () {
    const locked = CloudSourceBlock.locked;
    CloudSyncStatus status(SyncPhase phase, [SourceErrorKind? error]) =>
        CloudSyncStatus(
          phase,
          error: error == null ? null : SourceError(error),
        );
    final needsLogin = status(SyncPhase.needsLogin);
    for (final (removed, block, gone, sync, expected) in [
      (true, locked, true, needsLogin, CloudAvailability.removed),
      (false, locked, true, needsLogin, CloudAvailability.unusable),
      (false, null, true, needsLogin, CloudAvailability.gone),
      (false, null, false, needsLogin, CloudAvailability.needsLogin),
      (
        false,
        null,
        false,
        status(SyncPhase.failed, SourceErrorKind.offline),
        CloudAvailability.unreachable,
      ),
      (
        false,
        null,
        false,
        status(SyncPhase.failed, SourceErrorKind.timeout),
        CloudAvailability.unreachable,
      ),
      (false, null, false, status(SyncPhase.idle), CloudAvailability.available),
      (false, null, false, null, CloudAvailability.available),
    ]) {
      expect(
        cloudAvailabilityOf(
          removed: removed,
          block: block,
          gone: gone,
          status: sync,
        ),
        expected,
        reason: '$removed $block $gone ${sync?.phase}',
      );
    }
  });

  test('no network wins over the sync state, not over the account', () {
    for (final (removed, gone, expected) in [
      (true, false, CloudAvailability.removed),
      (false, true, CloudAvailability.gone),
      (false, false, CloudAvailability.offline),
    ]) {
      expect(
        cloudAvailabilityOf(
          removed: removed,
          block: null,
          gone: gone,
          status: const CloudSyncStatus(SyncPhase.needsLogin),
          offline: true,
        ),
        expected,
      );
    }
  });

  testWidgets('a network drop dims an account without any sync', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final app = _App()..license.status = LicenseStatus.granted;
      await app.add('pro', 'fake-cloud');
      Future<CloudAvailability?> after(NetworkCostLevel level) async {
        app.cost.current = level;
        app.cost.emit(level);
        return (await app.row(tester, 'pro'))?.availability;
      }

      expect(
        await after(NetworkCostLevel.unknown),
        CloudAvailability.available,
      );
      expect(await after(NetworkCostLevel.offline), CloudAvailability.offline);
      final menu = await readCloudAccountState(
        app.container,
        const TrackInfo(
          id: TrackId(1),
          title: 'Song',
          status: TrackAvailability.present,
          relPath: 'a.flac',
          cloudSourceUid: 'pro',
          cloudSourceKind: 'fake-cloud',
        ),
        sourceName: 'pro box',
        sourceRemoved: false,
      );
      expect(menu?.availability, CloudAvailability.offline);
      expect(
        await after(NetworkCostLevel.unmetered),
        CloudAvailability.available,
      );
      await app.close(tester);
    });
  });

  testWidgets('a licence change moves the state without a write', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final app = _App();
      await app.add('pro', 'fake-cloud');
      Future<int> changes() async =>
          (await app.db.customSelect('SELECT total_changes() AS n').getSingle())
              .read<int>('n');
      final before = await changes();
      final sourceBefore = await app.db.select(app.db.sources).getSingle();

      var state = await app.row(tester, 'pro');
      expect(state?.availability, CloudAvailability.unusable);
      expect(state?.block, CloudSourceBlock.locked);
      expect(state?.refreshesSongs, isTrue);
      // A blocked account is not followed.
      expect(app.statusAsks, 0);

      app.license.set(LicenseStatus.granted);
      state = await app.row(tester, 'pro');
      expect(state?.availability, CloudAvailability.available);
      expect(state?.block, isNull);
      expect(state?.refreshesSongs, isTrue);

      app.license.set(LicenseStatus.locked);
      state = await app.row(tester, 'pro');
      expect(state?.availability, CloudAvailability.unusable);

      expect(await changes(), before);
      expect(await app.db.select(app.db.sources).getSingle(), sourceBefore);
      await app.close(tester);
    });
  });

  testWidgets('an account of a kind without a source is unusable', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final app = _App();
      await app.add('gone', 'nope');

      var state = await app.row(tester, 'gone');
      expect(state?.availability, CloudAvailability.unusable);
      expect(state?.block, CloudSourceBlock.notRegistered);
      expect(state?.refreshesSongs, isFalse);
      expect(state?.name, 'gone box');

      await app.db
          .update(app.db.sources)
          .write(const SourcesCompanion(deletedAt: Value(1)));
      state = await app.row(tester, 'gone');
      expect(state?.availability, CloudAvailability.removed);
      expect(state?.block, CloudSourceBlock.notRegistered);
      await app.close(tester);
    });
  });

  testWidgets('only a source that refreshes songs says so', (tester) async {
    await tester.runAsync(() async {
      final app = _App();
      await app.add('dav', SourceKind.webdav);
      await app.add('sub', SourceKind.subsonic);
      for (final (uid, refreshes) in [('dav', false), ('sub', true)]) {
        final state = await app.row(tester, uid);
        expect(state?.availability, CloudAvailability.available, reason: uid);
        expect(state?.block, isNull, reason: uid);
        expect(state?.refreshesSongs, refreshes, reason: uid);
      }
      await app.close(tester);
    });
  });

  testWidgets('a one-shot read does not wait for a locked account', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final app = _App();
      final state = await readCloudAccountState(
        app.container,
        const TrackInfo(
          id: TrackId(1),
          title: 'Song',
          status: TrackAvailability.present,
          relPath: 'a.flac',
          cloudSourceUid: 'pro',
          cloudSourceKind: 'fake-cloud',
        ),
        sourceName: 'pro box',
        sourceRemoved: false,
      );
      expect(state, (
        uid: 'pro',
        kind: 'fake-cloud',
        name: 'pro box',
        availability: CloudAvailability.unusable,
        block: CloudSourceBlock.locked,
        refreshesSongs: true,
      ));
      expect(app.statusAsks, 0);
      await app.close(tester);
    });
  });
}
