import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations_vi.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/library/state/browse/offline_tracks_providers.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart';
import 'package:hilody/src/library/state/favorites_providers.dart';
import 'package:hilody/src/library/ui/menus/menu_loaders.dart';
import 'package:hilody/src/library/ui/menus/menu_origin.dart';
import 'package:hilody/src/media/domain/cloud_account_states.dart';
import 'package:hilody/src/media/domain/remote_sources.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody/src/online/online_extension.dart';
import 'package:hilody/src/platform/domain/network_cost.dart';
import 'package:hilody/src/platform/state/network_cost_provider.dart';
import 'package:hilody/src/playback/state/play_failure_providers.dart';
import 'package:hilody/src/playback/state/playback_data_providers.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/state/stream_store_provider.dart';
import 'package:hilody/src/playback/ui/track_block.dart';

import '../../database/support/test_db.dart';
import '../../library/browse/support/library_fixture.dart';
import '../../library/ui/menus/menu_fixtures.dart';
import '../../online/proxy/support/scripted_network_cost.dart';
import '../../support/blocked_source_support.dart';

/// A song stored whole plays without the network: its row, its menu head and
/// the offline note have to say so together.
void main() {
  Future<({ProviderContainer container, TrackInfo info, Set<int> stored})>
  world({
    SyncPhase phase = SyncPhase.idle,
    bool gone = false,
    NetworkCostLevel network = NetworkCostLevel.offline,
  }) async {
    final db = openTestDb();
    addTearDown(db.close);
    final source = await addSource(
      db,
      kind: SourceKind.subsonic,
      uid: 'uid-nha',
      name: 'Nhà',
    );
    final id = await addLibraryTrack(
      db,
      source: source,
      locator: 'x',
      status: TrackStatus.remote,
    );
    final info = TrackInfo(
      id: TrackId(id),
      title: 'Shape of You',
      status: TrackAvailability.remote,
      relPath: 'x',
      cloudSourceUid: 'uid-nha',
      cloudSourceKind: SourceKind.subsonic,
      cloudGone: gone,
    );
    // What the store holds; `invalidate` after a change.
    final stored = <int>{};
    final container = ProviderContainer(
      overrides: [
        extensionRegistryProvider.overrideWithValue(
          ExtensionRegistry()..install(const [OnlineExtension()]),
        ),
        appDatabaseProvider.overrideWithValue(db),
        favoriteTrackIdsProvider.overrideWith(
          (ref) => Stream.value(<TrackId>{}),
        ),
        cloudAccountStatesOverride((_) => (uid: 'uid-nha', gone: gone)),
        networkCostProvider.overrideWithValue(
          ScriptedCost(sync: true)..current = network,
        ),
        cloudStatusProvider.overrideWith(
          (_, _) => Stream.value(CloudSyncStatus(phase)),
        ),
        cachedTrackIdsProvider.overrideWith((ref) => Stream.value({...stored})),
        localCopiesReadyProvider.overrideWithValue(const {}),
        playFailuresProvider.overrideWithValue(const {}),
        isPlayingProvider.overrideWithValue(false),
        ...blockedSourceOverrides(),
      ],
    );
    addTearDown(container.dispose);
    return (container: container, info: info, stored: stored);
  }

  Future<String?> menuNote(ProviderContainer c, TrackInfo info) async =>
      (await songMenuSpec(c, env(), info, const MenuOrigin.list())).header.note;

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      // Its timers never fire on the fake clock of a widget test.
      await tester.runAsync(pumpEventQueue);
      await tester.pump();
    }
  }

  for (final (network, phase) in [
    (NetworkCostLevel.offline, SyncPhase.idle),
    (NetworkCostLevel.unmetered, SyncPhase.failed),
    (NetworkCostLevel.offline, SyncPhase.needsLogin),
  ]) {
    testWidgets('${network.name}, ${phase.name}: a dimmed row follows the '
        'store', (tester) async {
      final w = await world(network: network, phase: phase);
      TrackBlock? row;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: w.container,
          child: Consumer(
            builder: (context, ref, _) {
              row = watchTrackBlock(ref, AppLocalizationsVi(), w.info, null);
              return const SizedBox();
            },
          ),
        ),
      );
      final note = w.container.listen(offlineTracksProvider, (_, _) {});
      await settle(tester);
      expect(row, isNotNull);
      if (network == NetworkCostLevel.offline) {
        expect(note.read()!.waiting, {w.info.id});
      }

      w.stored.add(w.info.id.value);
      w.container.invalidate(cachedTrackIdsProvider);
      await settle(tester);
      if (phase == SyncPhase.needsLogin) {
        // The network being gone must not hide the sign-in.
        expect(row!.broken, isTrue);
        expect(row!.offline, isFalse);
      } else {
        expect(row, isNull);
      }
      if (network == NetworkCostLevel.offline) {
        expect(note.read()!.waiting, isEmpty);
        expect(note.read()!.kept, isEmpty, reason: 'the user kept nothing');
      }
      await tester.pumpWidget(const SizedBox());
      w.container.dispose();
      // Cancelled drift streams close on a zero timer.
      await tester.pump(const Duration(seconds: 1));
    });
  }

  for (final (network, phase) in [
    (NetworkCostLevel.offline, SyncPhase.idle),
    (NetworkCostLevel.unmetered, SyncPhase.failed),
  ]) {
    test('${network.name}: the menu head follows the store', () async {
      final w = await world(network: network, phase: phase);
      expect(await menuNote(w.container, w.info), isNot('Nhà'));
      w.stored.add(w.info.id.value);
      w.container.invalidate(cachedTrackIdsProvider);
      expect(await menuNote(w.container, w.info), 'Nhà');
    });
  }

  for (final (name, phase, gone, availability) in [
    (
      'needs sign-in',
      SyncPhase.needsLogin,
      false,
      CloudAvailability.needsLogin,
    ),
    ('is gone', SyncPhase.idle, true, CloudAvailability.gone),
  ]) {
    test('a stored song that $name stays blocked in its menu', () async {
      final w = await world(phase: phase, gone: gone);
      w.stored.add(w.info.id.value);
      final state = await readCloudAccountState(
        w.container,
        w.info,
        sourceName: 'Nhà',
        sourceRemoved: false,
      );
      expect(state!.availability, availability);
      expect(shownWithCache(state, true).availability, availability);
      expect(
        await menuNote(w.container, w.info),
        contains(cloudTrackBlock(l10n, state)!.line),
      );
    });
  }

  testWidgets('a plugin row lights up once the song is stored', (tester) async {
    final stored = <int>{};
    final container = ProviderContainer(
      overrides: [
        networkCostProvider.overrideWithValue(
          ScriptedCost(sync: true)..current = NetworkCostLevel.offline,
        ),
        cachedTrackIdsProvider.overrideWith((ref) => Stream.value({...stored})),
        localCopiesReadyProvider.overrideWithValue(const {}),
        playFailuresProvider.overrideWithValue(const {}),
      ],
    );
    addTearDown(container.dispose);
    final info = onlineSong(id: 7);
    TrackBlock? row;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: Consumer(
          builder: (context, ref, _) {
            row = watchTrackBlock(ref, AppLocalizationsVi(), info, (
              state: TrackSourceState.available,
              name: 'Audius',
            ));
            return const SizedBox();
          },
        ),
      ),
    );
    await settle(tester);
    expect(row, isNotNull);
    stored.add(7);
    container.invalidate(cachedTrackIdsProvider);
    await settle(tester);
    expect(row, isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
