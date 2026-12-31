import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/data/playable_resolver.dart';
import 'package:hilody/src/playback/data/routed_remote_playback.dart';
import 'package:hilody/src/playback/state/playback_data_providers.dart';
import 'package:hilody/src/playback/domain/playable.dart';
import 'package:hilody/src/playback/domain/remote_origin.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';

import '../../database/support/test_db.dart';

class _Port extends NoRemotePlayback {
  _Port(this.origin, this.route);

  final RemoteOrigin origin;
  final String route;
  late final uri = Uri.parse('http://127.0.0.1:8080/token/$route/song');
  final calls = <String>[];
  RemoteTrackRef? last;
  late final failure = RemoteFailure(
    RemoteFailureKind.busy,
    origin: origin,
    sourceName: route,
  );

  @override
  Future<Playable> urlFor(RemoteTrackRef ref) async {
    last = ref;
    return RemoteStream(uri, ref.durationMs, origin: origin, sourceName: route);
  }

  @override
  Future<RemoteOpenOptions?> openOptionsFor(
    Uri uri, {
    required Future<void> abandoned,
  }) async => RemoteOpenOptions(route);

  @override
  Future<RemoteFailure?> failureOf(Uri uri) async => failure;

  @override
  RemoteFailure? startLost(Uri uri) => failure;

  @override
  void prepare(Uri uri) => calls.add(uri.path);

  final dropAsked = <Uri>[];

  @override
  bool dropCached(Uri uri) {
    dropAsked.add(uri);
    return true;
  }
}

void main() {
  test(
    'scanned WebDAV file resolves by uid and rejects the wrong origin',
    () async {
      final db = openTestDb();
      addTearDown(db.close);
      final source = await addSource(
        db,
        kind: SourceKind.webdav,
        root: 'https://x',
      );
      final account = await (db.select(
        db.sources,
      )..where((s) => s.id.equals(source))).getSingle();
      final id = TrackId(await addTrack(db, source, locator: 'song.mp3'));
      final plugin = _Port(PluginOrigin(account.uid), 'source-plugin');
      final cloud = _Port(CloudOrigin(account.uid), 'source-cloud');
      final container = ProviderContainer();
      addTearDown(container.dispose);
      Future<Playable> resolve(RemotePlayback port) async {
        final routed = RoutedRemotePlayback(plugin: plugin, cloud: port);
        final resolver = LocalPlayableResolver(db, remote: routed);
        return (await resolver.resolve([id]))[id]!;
      }

      const denied = Unplayable(UnplayableReason.remote);
      expect(
        await resolve(container.read(cloudRemotePlaybackProvider)),
        denied,
      );
      final stream = await resolve(cloud) as RemoteStream;
      expect(stream.uri, cloud.uri);
      expect(cloud.last!.origin, CloudOrigin(account.uid));
      expect(cloud.last!.sourceKind, SourceKind.webdav);
      expect(cloud.last!.locator, 'song.mp3');
      expect(plugin.last, isNull);
      expect(await resolve(plugin), denied);
      expect(
        await resolve(_Port(const CloudOrigin('different'), 'source-cloud')),
        denied,
      );
      await db.customStatement(
        'UPDATE sources SET deleted_at = 1 WHERE id = ?',
        [source],
      );
      cloud.last = null;
      // A removed cloud account keeps its rows dimmed with the source name,
      // like a removed plugin's songs; nothing is asked of the port.
      expect(await resolve(cloud), denied);
      expect(cloud.last, isNull);
      expect(cloud.last, isNull);
    },
  );

  test('plugin and cloud open, warm and report only their own URLs', () async {
    final plugin = _Port(const PluginOrigin('x'), 'source-plugin');
    final cloud = _Port(const CloudOrigin('x'), 'source-cloud');
    final routed = RoutedRemotePlayback(plugin: plugin, cloud: cloud);
    for (final port in [plugin, cloud]) {
      final ref = RemoteTrackRef(
        sourceId: 1,
        origin: port.origin,
        account: null,
        locator: 'item',
        durationMs: null,
      );
      expect((await routed.urlFor(ref) as RemoteStream).uri, port.uri);
      final options = await routed.openOptionsFor(
        port.uri,
        abandoned: Completer<void>().future,
      );
      expect(options?.format, port.route);
      expect(await routed.failureOf(port.uri), same(port.failure));
      expect(routed.startLost(port.uri), same(port.failure));
      routed.prepare(port.uri);
      expect(routed.dropCached(port.uri), isTrue);
    }
    final unknown = Uri.parse('http://127.0.0.1:8080/token/other/song');
    routed.prepare(unknown);
    expect(routed.startLost(unknown), isNull);
    expect(routed.dropCached(unknown), isFalse);
    expect(plugin.dropAsked, [plugin.uri]);
    expect(cloud.dropAsked, [cloud.uri]);
    expect(plugin.calls, [plugin.uri.path]);
    expect(cloud.calls, [cloud.uri.path]);
  });
}
