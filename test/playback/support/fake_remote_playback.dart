import 'dart:async';

import 'package:hilody/src/playback/domain/playable.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';

/// Canonical stream URI the fake hands out for [installId] and [locator].
Uri fakeRemoteUri(String installId, String locator) => Uri.parse(
  'http://127.0.0.1:1/tok/source-plugin/$installId/'
  '${Uri.encodeComponent(locator)}',
);

/// A scripted [RemotePlayback]; every call is counted.
class FakeRemotePlayback implements RemotePlayback {
  /// Install ids answered `sourceRemoved` / `proLocked`.
  final removed = <String>{};
  final locked = <String>{};

  /// Locators whose `urlFor` throws / never completes.
  final throwing = <String>{};
  final hanging = <String>{};

  /// Locators whose song `urlFor` reports as stored whole.
  final cached = <String>{};

  /// Answer of `openOptionsFor`; null = refused. `openNever` never answers.
  RemoteOpenOptions? options = const RemoteOpenOptions('mp3');
  bool openNever = false;
  final failures = <Uri, RemoteFailure?>{};
  bool failureNever = false;

  /// Answer of `failureOf` for a URI with no entry in [failures].
  RemoteFailure? fallback;
  int failureCalls = 0;

  /// Answer of `startLost` per URI; a URI with no entry gets [lostFallback].
  final lost = <Uri, RemoteFailure?>{};
  RemoteFailure? lostFallback;
  int startLostCalls = 0;

  /// When set, `startLost` throws it (a port that misbehaves).
  Object? startLostThrows;

  final refs = <RemoteTrackRef>[];
  int urlForCalls = 0;
  int openOptionsCalls = 0;
  int prepareCalls = 0;
  final abandonedFutures = <Future<void>>[];
  int abandonedCount = 0;

  @override
  Future<Playable> urlFor(RemoteTrackRef ref) {
    urlForCalls++;
    refs.add(ref);
    if (throwing.contains(ref.locator)) {
      return Future.error(StateError('boom'));
    }
    if (hanging.contains(ref.locator)) return Completer<Playable>().future;
    if (removed.contains(ref.installId)) {
      return Future.value(const Unplayable(UnplayableReason.sourceRemoved));
    }
    if (locked.contains(ref.installId)) {
      return Future.value(const Unplayable(UnplayableReason.proLocked));
    }
    return Future.value(
      RemoteStream(
        fakeRemoteUri(ref.installId, ref.locator),
        ref.durationMs,
        installId: ref.installId,
        sourceName: 'Zing',
        cached: cached.contains(ref.locator),
      ),
    );
  }

  @override
  Future<RemoteOpenOptions?> openOptionsFor(
    Uri uri, {
    required Future<void> abandoned,
  }) {
    openOptionsCalls++;
    abandonedFutures.add(abandoned);
    unawaited(abandoned.then((_) => abandonedCount++));
    if (openNever) return Completer<RemoteOpenOptions?>().future;
    return Future.value(options);
  }

  @override
  Future<RemoteFailure?> failureOf(Uri uri) {
    failureCalls++;
    if (failureNever) return Completer<RemoteFailure?>().future;
    return Future.value(failures[uri] ?? fallback);
  }

  @override
  RemoteFailure? startLost(Uri uri) {
    startLostCalls++;
    final boom = startLostThrows;
    if (boom != null) throw boom;
    return lost[uri] ?? lostFallback;
  }

  @override
  void prepare(Uri uri) => prepareCalls++;

  /// URIs that play a bad stored copy; each answers `dropCached` true once.
  final badCopies = <Uri>{};
  final dropped = <Uri>[];

  @override
  bool dropCached(Uri uri) {
    if (!badCopies.remove(uri)) return false;
    dropped.add(uri);
    return true;
  }
}
