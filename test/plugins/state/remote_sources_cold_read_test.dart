import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/media/domain/remote_sources.dart';
import 'package:kanaru/src/media/domain/remote_track_info.dart';
import 'package:kanaru/src/plugins/data/install/plugin_activity.dart';
import 'package:kanaru/src/plugins/data/install/sweep_and_restore.dart'
    show RestoreAction;
import 'package:kanaru/src/plugins/state/plugin_actions_provider.dart';
import 'package:kanaru/src/plugins/state/streaming_slot_preference.dart';
import 'package:kanaru/src/plugins/data/store/plugin_row_types.dart';
import 'package:kanaru/src/plugins/state/plugin_store_providers.dart';
import 'package:kanaru/src/plugins/state/remote_sources_provider.dart';

import '../../support/async_settle.dart';
import '../data/store_test_support.dart';
import 'remote_sources_support.dart';

final _a = testInstallId(1);
final _b = testInstallId(2);
final _c = testInstallId(3);

/// One-time reads: no listener on [remoteSourcesProvider] anywhere.
void main() {
  late SourceWorld w;

  RemoteSources read() => w.container.read(remoteSourcesProvider);

  /// Lets the streams deliver; nothing waits for an answer.
  Future<void> settle() => pumpEventQueue(times: 200);

  /// The first read starts the inputs; this waits for the rows.
  Future<void> firstRead() async {
    expect(read(), RemoteSources.unknown);
    await until(() => read() != RemoteSources.unknown, what: 'the rows');
  }

  setUp(() {
    w = SourceWorld();
    addTearDown(w.dispose);
  });

  test('removed, then reinstalled from the repository', () async {
    final first = await w.install(_a);
    await firstRead();
    final song = w.songOf(first);
    expect(read().stateOf(song), TrackSourceState.available);

    await w.remove(_a);
    await settle();
    expect(read().stateOf(song), TrackSourceState.removed);
    expect(read().mayBlock, isTrue);

    await w.install(_a);
    await settle();
    expect(read().stateOf(song), TrackSourceState.available);
  });

  test('a slot holder loses its folder and a real scan finds it', () async {
    final a = await w.install(_a);
    final b = await w.install(_b, source: secondRepoSource);
    final c = await w.install(_c, source: linkSource);
    await firstRead();
    expect(read().stateOf(w.songOf(a)), TrackSourceState.available);
    expect(read().stateOf(w.songOf(b)), TrackSourceState.available);
    expect(read().stateOf(w.songOf(c)), TrackSourceState.locked);

    await w.loseFolder(_a);
    expect(await w.scan(), {_a});
    await settle();
    expect(read().stateOf(w.songOf(a)), TrackSourceState.locked);
    expect(read().stateOf(w.songOf(b)), TrackSourceState.available);
    expect(read().stateOf(w.songOf(c)), TrackSourceState.available);
  });

  test('a removal after the last listener closed', () async {
    final row = await w.install(_a);
    final sub = w.container.listen(remoteSourcesProvider, (_, _) {});
    await until(() => sub.read() != RemoteSources.unknown, what: 'the rows');
    expect(sub.read().stateOf(w.songOf(row)), TrackSourceState.available);
    sub.close();

    await w.remove(_a);
    await settle();
    expect(read().stateOf(w.songOf(row)), TrackSourceState.removed);
  });

  test('disposing the container cancels the rows stream', () async {
    var cancelled = false;
    final rows = StreamController<List<StreamingPluginRow>>(
      onCancel: () => cancelled = true,
    );
    final container = ProviderContainer(
      overrides: [
        streamingPluginRowsProvider.overrideWith((ref) => rows.stream),
        pluginStreamingUnlockedProvider.overrideWithValue(false),
        streamingSlotPreferenceProvider.overrideWithValue(const <String>[]),
        pluginActivityProvider.overrideWith((ref) => const Stream.empty()),
      ],
    );
    expect(container.read(remoteSourcesProvider), RemoteSources.unknown);
    await settle();
    expect(rows.hasListener, isTrue);
    container.dispose();
    await settle();
    expect(cancelled, isTrue);
    expect(rows.hasListener, isFalse);
    await rows.close();
  });

  test('a folder already known missing never locks the wrong source', () async {
    final a = await w.install(_a);
    final b = await w.install(_b, source: secondRepoSource);
    final c = await w.install(_c, source: linkSource);
    await w.loseFolder(_a);
    expect(await w.scan(), {_a});

    final notifications = <RemoteSources>[];
    final sub = w.container.listen(
      remoteSourcesProvider,
      (_, next) => notifications.add(next),
    );
    addTearDown(sub.close);
    await until(
      () => sub.read().stateOf(w.songOf(a)) == TrackSourceState.locked,
      what: 'the lock of the plugin without a folder',
    );
    expect(notifications, isNotEmpty);
    for (final n in notifications) {
      for (final working in [b, c]) {
        expect(
          n.stateOf(w.songOf(working)),
          TrackSourceState.available,
          reason: 'a working source is never reported locked',
        );
      }
    }
  });

  test('mayBlock is false when the only streaming id came back as another '
      'kind, while stateOf says removed', () async {
    final row = await w.install(_a, source: fileSource);
    final song = w.songOf(row);
    await firstRead();
    expect(read().mayBlock, isTrue);

    await w.remove(_a);
    final lyrics = packageOf();
    final folder = await w.container
        .read(pluginFilesProvider)
        .write(_a, lyrics);
    await w.container
        .read(pluginRowsProvider)
        .installOrRevive(_a, draftOf(lyrics, folder), fileSource);
    await settle();
    expect(read().stateOf(song), TrackSourceState.removed);
    expect(read().mayBlock, isFalse);
  });

  test('while the activity has no value nothing is locked', () async {
    StreamingPluginRow row(String id, int at) => StreamingPluginRow(
      installId: id,
      name: 'Audius',
      origin: 'repo',
      installedAt: at,
      removedAt: null,
    );
    final activity = StreamController<PluginActivitySnapshot>();
    final container = ProviderContainer(
      overrides: [
        streamingPluginRowsProvider.overrideWith(
          (ref) => Stream.value([row(_a, 1), row(_b, 2), row(_c, 3)]),
        ),
        pluginStreamingUnlockedProvider.overrideWithValue(false),
        streamingSlotPreferenceProvider.overrideWithValue(const <String>[]),
        pluginActivityProvider.overrideWith((ref) => activity.stream),
      ],
    );
    addTearDown(() async {
      container.dispose();
      await activity.close();
    });
    RemoteTrackInfo song(String id) =>
        RemoteTrackInfo(sourceId: 1, installId: id, locator: 'x');
    final seen = <RemoteSources>[];
    container.listen(remoteSourcesProvider, (_, n) => seen.add(n));
    await until(() => seen.isNotEmpty, what: 'the rows');
    // Rows are in, the folder scan has not answered: c is not locked yet.
    expect(seen.single.stateOf(song(_c)), TrackSourceState.available);
    expect(seen.single.stateOf(song(_b)), TrackSourceState.available);
    expect(seen.single.stateOf(song(_a)), TrackSourceState.available);

    // The first activity says the oldest plugin misses its folder.
    activity.add(PluginActivitySnapshot(missing: {_a: RestoreAction.download}));
    await until(() => seen.length == 2, what: 'the activity');
    expect(seen.last.stateOf(song(_a)), TrackSourceState.locked);
    expect(seen.last.stateOf(song(_b)), TrackSourceState.available);
    expect(seen.last.stateOf(song(_c)), TrackSourceState.available);
  });
}
