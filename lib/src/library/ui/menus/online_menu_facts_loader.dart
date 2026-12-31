import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../media/domain/remote_sources.dart';
import '../../../media/domain/track_info.dart';
import '../../../platform/state/link_opener_provider.dart';
import '../../../platform/state/network_cost_provider.dart';
import '../../../playback/state/playback_data_providers.dart';
import '../../../plugins/state/remote_sources_provider.dart';
import '../../domain/browse/menu_targets.dart';
import '../info/song_info_web_actions.dart';
import '../../state/menus/online_song_entry.dart';
import 'online_song_menu_spec.dart';

final _log = Logger('library.menu');

/// How long a menu waits for the source rows and for the port before it opens
/// without them.
const _wait = Duration(seconds: 3);

/// Reads, before the menu of an online song opens, what its source says: the
/// state and name from [remoteSourcesProvider], the pages and web link from
/// the app's [OnlineSongEntry]. A missing, failing or slow port leaves
/// [OnlineMenuFacts.links] null: the menu opens without the linked rows. Null
/// for a song that is not online.
Future<OnlineMenuFacts?> loadOnlineMenuFacts(
  ProviderContainer container,
  TrackInfo info,
  TrackLinks trackLinks, {
  Duration? limit,
}) async {
  final remote = info.remote;
  if (remote == null) return null;
  // One budget for the whole load: the source rows, then the port.
  final end = DateTime.now().add(limit ?? _wait);
  Duration left() {
    final d = end.difference(DateTime.now());
    return d.isNegative ? Duration.zero : d;
  }

  final sources = await _knownSources(container, left());
  final entry = container.read(onlineSongEntryProvider);
  OnlineSongLinks? links;
  if (entry != null) {
    try {
      links = await entry
          .readLinks(
            container,
            OnlineSongKey(
              id: info.id,
              remote: remote,
              artistText: info.artist,
              albumName: info.album,
            ),
          )
          .timeout(left());
    } on Object catch (e) {
      // The type only: a message may hold a link.
      _log.warning('reading the links of a song failed: ${e.runtimeType}');
    }
  }
  var offline = false;
  try {
    offline =
        container.read(networkOfflineProvider) &&
        !(container
                .read(localCopiesProvider)
                ?.ready
                .containsKey(info.id.value) ??
            false);
  } on Object catch (e) {
    _log.fine('offline state unavailable: ${e.runtimeType}');
  }
  return OnlineMenuFacts(
    offline: offline,
    state: sources.stateOf(remote),
    sourceName: sources.nameOf(remote.installId) ?? trackLinks.sourceName,
    links: links,
    openLink: (context, url) =>
        openSongInfoLink(context, container.read(linkOpenerProvider), url),
  );
}

/// The source state once the rows have arrived. Started with the player, so
/// it is normally known at once; a menu opened before that waits briefly and
/// then goes on with the unknown state (every song available).
Future<RemoteSources> _knownSources(
  ProviderContainer container,
  Duration limit,
) async {
  final now = container.read(remoteSourcesProvider);
  if (now != RemoteSources.unknown) return now;
  final done = Completer<RemoteSources>();
  final sub = container.listen(remoteSourcesProvider, (_, next) {
    if (next != RemoteSources.unknown && !done.isCompleted) {
      done.complete(next);
    }
  });
  // The rows failed before their first value: nothing will arrive, go on.
  final rows = container.listen(streamingPluginRowsProvider, (_, next) {
    if (next.hasError && !next.hasValue && !done.isCompleted) {
      done.complete(RemoteSources.unknown);
    }
  }, fireImmediately: true);
  try {
    return await done.future.timeout(limit);
  } on TimeoutException {
    return RemoteSources.unknown;
  } finally {
    sub.close();
    rows.close();
  }
}
