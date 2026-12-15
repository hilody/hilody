import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/playable.dart';
import '../domain/remote_origin.dart';
import '../domain/remote_playback.dart';

final pluginRemotePlaybackProvider = Provider<RemotePlayback>(
  (ref) => const NoRemotePlayback(),
);
final cloudRemotePlaybackProvider = Provider<RemotePlayback>(
  (ref) => const NoRemotePlayback(),
);

/// The engine holds one port. After resolution only the tokenized URI remains.
class RoutedRemotePlayback implements RemotePlayback {
  const RoutedRemotePlayback({required this.plugin, required this.cloud});

  final RemotePlayback plugin;
  final RemotePlayback cloud;

  RemotePlayback _route(Uri uri) {
    final path = uri.pathSegments;
    return switch (path.length < 2 ? null : path[1]) {
      'source-plugin' => plugin,
      'source-cloud' => cloud,
      _ => const NoRemotePlayback(),
    };
  }

  @override
  Future<Playable> urlFor(RemoteTrackRef ref) => switch (ref.origin) {
    PluginOrigin() => plugin.urlFor(ref),
    CloudOrigin() => cloud.urlFor(ref),
  };

  @override
  Future<RemoteOpenOptions?> openOptionsFor(
    Uri uri, {
    required Future<void> abandoned,
  }) => _route(uri).openOptionsFor(uri, abandoned: abandoned);

  @override
  Future<RemoteFailure?> failureOf(Uri uri) => _route(uri).failureOf(uri);

  @override
  RemoteFailure? startLost(Uri uri) => _route(uri).startLost(uri);

  @override
  void prepare(Uri uri) => _route(uri).prepare(uri);
}
