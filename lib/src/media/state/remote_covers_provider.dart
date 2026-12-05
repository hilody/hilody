import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/remote_covers.dart';

/// The covers of items on a plugin's server. Today's default shows
/// placeholders; the app overrides it with the online module's cache.
/// App-lifetime: read, never watched.
final remoteCoversProvider = Provider<RemoteCovers>(
  (ref) => const NoRemoteCovers(),
);

/// What one widget asks: the cover and whether it is wanted at once (Now
/// Playing and other full-size covers go before rows). A record, so equal
/// requests share one provider and one load.
typedef RemoteCoverRequest = ({RemoteCoverRef ref, bool urgent});

/// The cover of one item. Each listener holds the load; when the last one
/// goes the load is released, which cancels an unfinished fetch. A provider
/// showing nothing asks again when the item is stored by another load, or at
/// the time a temporary miss gave; one showing files rebuilds when any
/// install's folder is purged (the group of an install is unknown until the
/// cache has read its plugins, so it cannot be matched exactly; a rebuilt
/// cover of a live install is only an index hit).
///
/// The retry time is compared with the wall clock: a test that gives the
/// cache a fake clock must set `retryAt` from `DateTime.now()`, or the
/// provider asks again at once.
final remoteCoverProvider = FutureProvider.autoDispose
    .family<RemoteCoverResult, RemoteCoverRequest>((ref, request) async {
      final covers = ref.read(remoteCoversProvider);
      final load = covers.load(request.ref, urgent: request.urgent);
      ref.onDispose(load.release);

      final item = remoteCoverItemKey(request.ref);
      final group = covers.groupOf(request.ref.installId);
      var showing = false;
      var answered = false;
      final sub = covers.changes.listen((change) {
        switch (change) {
          case CoverStored(:final itemKey) when answered && itemKey == item && !showing:
            ref.invalidateSelf();
          case CoverPurged(group: final purged)
              when showing || (group.isNotEmpty && purged == group):
            ref.invalidateSelf();
          default:
        }
      });
      ref.onDispose(sub.cancel);

      final result = await load.result;
      answered = true;
      showing = result is RemoteCoverFiles;
      if (ref.mounted && result is RemoteCoverNone && result.retryAt != null) {
        final wait = result.retryAt!.difference(DateTime.now());
        final timer = Timer(
          wait.isNegative ? Duration.zero : wait,
          ref.invalidateSelf,
        );
        ref.onDispose(timer.cancel);
      }
      return result;
    }, retry: (_, _) => null);
