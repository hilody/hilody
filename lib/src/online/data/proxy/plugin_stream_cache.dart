import 'dart:async';

import 'package:logging/logging.dart';

import '../../../database/row_uids.dart';
import '../../../playback/data/stream_cache/cache_session.dart';
import '../../../playback/data/stream_cache/next_filler.dart';
import '../../../playback/data/stream_cache/served_copies.dart';
import '../../../playback/data/stream_cache/stream_entry_file.dart';
import '../../../playback/data/stream_cache/stream_store.dart';
import '../../../playback/data/stream_proxy/upstream_opener.dart';
import 'install_view.dart';
import 'plugin_playthrough.dart';

final _log = Logger('online.proxy');

/// Where plugin streams meet the stream cache.
class PluginStreamCache {
  PluginStreamCache(this.store, this._config, {this.filler});

  final StreamStore store;

  /// Downloads the next song ahead; null when the caller has none.
  final NextFiller? filler;

  /// The saved config of an install. Only a hash of it reaches the disk.
  final Future<Map<String, Object?>> Function(String installId) _config;

  final served = ServedCopies();

  Future<String> _signature(String installId) async =>
      streamConfigSignature(await _config(installId));

  /// Reads in flight, so that the songs of one queue window share one.
  final _reading = <String, Future<String>>{};

  /// Whether an open of this song would play it from the store. The config is
  /// read only for a song that is stored whole; no answer within [limit] counts
  /// as not stored, so the song still gets its stream.
  Future<bool> storedWhole(
    InstallView view,
    String itemId,
    Timer Function(Duration, void Function()) timer,
    Duration limit,
  ) async {
    final copy = store.whole(
      StreamKey(StreamRoute.plugin, view.sourceUid, itemId),
    );
    if (copy == null) return false;
    final install = view.installId;
    final late = Completer<String?>();
    final wait = timer(limit, () => late.complete(null));
    try {
      final read = _reading[install] ??= _signature(install).whenComplete(() {
        _reading.remove(install);
      });
      final signature = await Future.any<String?>([read, late.future]);
      // A read that hangs must not be handed to the next song.
      if (signature == null) _reading.remove(install)?.ignore();
      return signature != null && signature == copy.info.configSignature;
    } on Object catch (e) {
      _log.warning('stream cache config unread (${e.runtimeType})');
      return false;
    } finally {
      wait.cancel();
    }
  }

  /// Deletes what is stored for plugins outside [installed].
  Future<bool> sweep(Iterable<InstallView> installed) => store.sweepGroups(
    StreamRoute.plugin,
    {for (final view in installed) view.sourceUid},
  );

  /// Puts on [p] the store state of one answer of its song, ending the one
  /// before: bytes of another link never go into a copy unchecked. True when
  /// the stored copy was made under another config, so the plugin must not
  /// answer from its own cache either. That copy stays, so that an open given
  /// up on does not lose the fact. Nothing is asked while the cache is off.
  Future<bool> attach(
    Playthrough p,
    InstallView view, {
    required UpstreamOpener background,
  }) async {
    p.cacheSession?.close();
    p.cacheSession = null;
    if (store.capBytes <= 0 || !store.enabled) return false;
    final String signature;
    try {
      signature = await _signature(view.installId);
    } on Object catch (e) {
      _log.warning('stream cache config unread (${e.runtimeType})');
      return false;
    }
    // An ended playback would never close its session.
    if (p.ended) return false;
    final uid = view.sourceUid;
    final key = StreamKey(StreamRoute.plugin, uid, p.itemId);
    final copy = store.lookup(key);
    final stale = copy != null && copy.info.configSignature != signature;
    p.cacheSession = CacheSession(
      store,
      key,
      trackUid: trackUid(uid, p.itemId),
      configSignature: signature,
      background: background,
    );
    if (!p.reload) served.note(p.url, p.cacheSession!);
    return stale;
  }
}
