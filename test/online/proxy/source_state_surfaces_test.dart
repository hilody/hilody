import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/extension/domain/license.dart';
import 'package:hilody/src/media/domain/remote_sources.dart';
import 'package:hilody/src/online/data/proxy/lock_gate.dart';
import 'package:hilody/src/online/state/online_playback_providers.dart';
import 'package:hilody/src/online/state/source/online_sources_provider.dart';
import 'package:hilody/src/plugins/data/repos/catalog_codec.dart';
import 'package:hilody/src/plugins/data/store/plugin_row_types.dart';
import 'package:hilody/src/plugins/domain/install/install_id.dart';
import 'package:hilody/src/plugins/domain/net/address_rules.dart';
import 'package:hilody/src/plugins/state/alerts_provider.dart';
import 'package:hilody/src/plugins/state/plugin_actions_provider.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody/src/plugins/state/remote_sources_provider.dart';
import 'package:hilody/src/plugins/state/store_items_provider.dart';
import 'package:hilody/src/plugins/state/streaming_slot_preference.dart';
import 'package:hilody/src/plugins/state/updates_provider.dart';

import '../../plugins/fixtures/catalog_support.dart';
import '../../plugins/state/remote_sources_support.dart';

const _url = 'https://repo.example.com/plugins.json';

/// Every place that answers "may this music source work now?" on the same
/// plugin rows: the install gate, the store, the alerts, the updates, the
/// sources sheet, the song rows and the playback proxy's gate. They must
/// agree in each state, with the expected set written out by hand.
void main() {
  late SourceWorld w;

  String idOf(String slug) => repoInstallId(_url, slug);
  const extra = 'extra';

  Map<String, Object?> entry(String slug) => {
    'slug': slug,
    'type': 'streaming',
    'version': 2,
    'hosts': ['*.audius.co', 'cdn.example.com'],
  };

  Future<void> start(List<String> slugs) async {
    w = SourceWorld();
    for (final provider in [
      remoteSourcesProvider,
      onlineSourcesProvider,
      pluginAlertsProvider,
      updatesProvider,
      storeItemsProvider,
    ]) {
      final sub = w.container.listen(provider, (_, _) {});
      addTearDown(sub.close);
    }
    addTearDown(w.dispose);
    final catalog = okCatalog(
      catalogJson([
        for (final slug in [...slugs, extra]) entryJson(entry(slug)),
      ]),
      url: Uri.parse(_url),
    );
    await w.container
        .read(pluginRepoRowsProvider)
        .add(
          url: _url,
          name: 'Kho',
          catalogJson: encodeCatalog(catalog),
          addressKind: AddressKind.public,
          now: 1,
        );
    for (final slug in slugs) {
      await w.install(idOf(slug), source: PluginSource.repo(_url, slug));
    }
  }

  Future<void> setRecent(List<String> slugs) => w.container
      .read(streamingSlotPreferenceNotifierProvider.notifier)
      .set([for (final s in slugs) idOf(s)]);

  /// Every surface against [locked] (slugs the Free rule must lock now) for
  /// the plugins [slugs]; the not installed `extra` entry is refused exactly
  /// when [full] (both slots taken).
  Future<void> expectAll(
    String step,
    List<String> slugs,
    Set<String> locked, {
    required bool full,
  }) async {
    await pumpEventQueue(times: 200);
    final want = {for (final s in locked) idOf(s)};
    final reason = step;

    // The install gate the installer asks, for every write of a package.
    final gate = w.container.read(pluginActionsProvider).gate;
    expect(await gate.lockedIds(), want, reason: '$reason: gate');
    for (final slug in slugs) {
      expect(
        await gate.streamingInstallAllowed(idOf(slug)),
        !locked.contains(slug),
        reason: '$reason: install gate for $slug',
      );
    }
    expect(
      await gate.streamingInstallAllowed(idOf(extra)),
      !full,
      reason: '$reason: install gate for a new source',
    );

    // The playback proxy's gate.
    final proxy = LockGate(w.container.read(onlineStreamingLocksProvider));
    for (final slug in slugs) {
      expect(
        await proxy.locked(idOf(slug)),
        locked.contains(slug) ? GateAnswer.locked : GateAnswer.free,
        reason: '$reason: proxy for $slug',
      );
    }

    // The sources sheet.
    expect(
      w.container.read(onlineSourcesProvider).requireValue.lockedIds,
      want,
      reason: '$reason: sheet',
    );

    // Song rows.
    final sources = w.container.read(remoteSourcesProvider);
    for (final slug in slugs) {
      final row = (await w.container
          .read(pluginRowsProvider)
          .byId(idOf(slug)))!;
      expect(
        sources.stateOf(w.songOf(row)),
        locked.contains(slug)
            ? TrackSourceState.locked
            : TrackSourceState.available,
        reason: '$reason: song of $slug',
      );
    }

    // Alerts.
    final alerts = w.container.read(pluginAlertsProvider).requireValue;
    expect(
      {
        for (final slug in slugs)
          if (alerts.of(idOf(slug)).contains(PluginAlert.proRequired))
            idOf(slug),
      },
      want,
      reason: '$reason: alerts',
    );

    // Updates: every plugin has a newer entry; a locked one is not offered.
    final updates = w.container.read(updatesProvider).requireValue;
    expect(
      {for (final u in updates.updates) u.row.installId},
      {for (final s in slugs) idOf(s)}.difference(want),
      reason: '$reason: updates',
    );

    // Store: an installed entry offers its update only when it may work; an
    // entry not installed is locked exactly when the slots are full.
    final items = w.container.read(storeItemsProvider).requireValue;
    for (final item in items) {
      if (!slugs.contains(item.entry.slug)) {
        expect(
          item.state,
          full ? StoreItemState.locked : StoreItemState.notInstalled,
          reason: '$reason: store entry not installed',
        );
      } else {
        expect(
          item.state,
          want.contains(item.installId)
              ? StoreItemState.installed
              : StoreItemState.updateAvailable,
          reason: '$reason: store entry ${item.entry.slug}',
        );
      }
    }
  }

  test('one source: another may be installed', () async {
    await start(['a']);
    await expectAll('one source', ['a'], {}, full: false);
  });

  test('two sources: both work, a third may not be installed', () async {
    await start(['a', 'b']);
    await expectAll('two sources', ['a', 'b'], {}, full: true);
  });

  test('three sources: the newest is locked until it was used', () async {
    await start(['a', 'b', 'c']);
    await expectAll('three sources', ['a', 'b', 'c'], {'c'}, full: true);
    await setRecent(['c']);
    await expectAll('c used last', ['a', 'b', 'c'], {'b'}, full: true);
    await setRecent(['c', 'b']);
    await expectAll('c then b used', ['a', 'b', 'c'], {'a'}, full: true);
  });

  test('Pro ends with five sources: the two last used keep working', () async {
    const slugs = ['a', 'b', 'c', 'd', 'e'];
    await start(slugs);
    w.license.set(LicenseStatus.granted);
    await setRecent(['d', 'b']);
    await expectAll('Pro', slugs, {}, full: false);

    w.license.set(LicenseStatus.locked);
    await expectAll('Pro ended', slugs, {'a', 'c', 'e'}, full: true);

    w.license.set(LicenseStatus.granted);
    await expectAll('Pro back', slugs, {}, full: false);
  });

  test('a source whose folder is gone still takes a slot', () async {
    await start(['a', 'b', 'c']);
    await w.loseFolder(idOf('a'));
    expect(await w.scan(), {idOf('a')});
    await expectAll('a without folder', ['a', 'b', 'c'], {'a'}, full: true);
    // Only two sources have a folder: a missing one is the third to hold.
    await w.remove(idOf('c'));
    await expectAll('c removed', ['a', 'b'], {}, full: true);
  });
}
