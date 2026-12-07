import 'dart:async';

import 'package:logging/logging.dart';

import '../../../media/domain/track_id.dart';
import '../../../plugins/data/run/run_cancel.dart';
import '../../domain/online/lyrics_source.dart';
import '../../domain/online/playing_run.dart';
import '../../domain/online/playing_source_info.dart';
import 'lyrics_run_client.dart';
import 'online_row_mapper.dart';
import 'online_cache_store.dart';
import 'online_lyrics_commands.dart';
import 'playing_source_runs.dart';
import 'source_run.dart';

final _log = Logger('playing_source_fetch');

/// What a tapped fetch did.
enum PlayingFetchResult {
  /// Lyrics were found, kept for the track and shown (any choice dropped).
  used,

  /// Lyrics were found and cached only: the tap was a retry of an automatic
  /// run, or the user chose something else meanwhile.
  cached,

  /// The source has no lyrics for the track (a miss was cached).
  missed,

  /// The run failed or was skipped; nothing was cached.
  failed,

  /// Nothing was started (no own source, a run already goes, the service is
  /// gone), or the track changed and the run was dropped.
  ignored,
}

/// The one run of the track's own source that a tap on its row starts. Lives
/// as long as the app and never throws.
///
/// It ignores the auto-search setting, the row's switch, the started gate and
/// the backoff, and never feeds the backoff. A tap that finds the source failed
/// (or with a problem and its row on) is a retry: the result counts as the
/// automatic result arriving late, so it is only cached, never replacing a
/// kept copy. Exception: when an earlier tap meant "use these lyrics" and
/// failed (`PlayingRun.wanted`), the retry is that tap again and is used. A
/// tap that is not a retry is kept for the track and any choice dropped,
/// unless the user chose something else while it ran. Closing the modal does
/// not cancel it; only a change of the loaded track does (when the track was
/// the loaded one at the start).
class PlayingSourceFetch {
  PlayingSourceFetch({
    required this.client,
    required this.cache,
    required this.commands,
    required this.runs,
    required this.sourceOf,
    required this.loaded,
    required this.listenLoaded,
  });

  final LyricsRunClient client;
  final OnlineCacheStore cache;
  final OnlineLyricsCommands commands;
  final PlayingSourceRuns runs;

  /// The track's own source with the row's switch applied; null for none.
  final LyricsSource? Function(TrackId) sourceOf;

  /// The track the player has loaded.
  final TrackId? Function() loaded;

  /// Calls back when the loaded track changes; returns the closer.
  final void Function() Function(void Function(TrackId?)) listenLoaded;

  final _cancels = <RunCancel>{};
  bool _disposed = false;

  void dispose() {
    _disposed = true;
    for (final c in _cancels.toList()) {
      c.cancel();
    }
  }

  Future<PlayingFetchResult> fetch(TrackId track) async {
    PlayingTicket? ticket;
    LyricsSource? failedOn;
    // Whether this tap means "use these lyrics". Known before any run begins,
    // so an error from there on (the catch) can pass it on.
    var use = false;
    void Function()? close;
    RunCancel? cancel;
    try {
      if (_disposed) return PlayingFetchResult.ignored;
      final source = sourceOf(track);
      final item = source?.item;
      if (source == null || item == null) return PlayingFetchResult.ignored;
      failedOn = source;
      final key = item.cacheKey;
      if (runs.isRunning(key)) return PlayingFetchResult.ignored;
      // No await from the check to here: a double tap runs once.
      final run = runs.of(key);
      use = playingFailure(source, run) == null || (run?.wanted ?? false);
      ticket = runs.begin(key);
      cancel = RunCancel();
      _cancels.add(cancel);
      var trackChanged = false;
      if (loaded() == track) {
        final c = cancel;
        close = listenLoaded((now) {
          if (now == track) return;
          trackChanged = true;
          c.cancel();
        });
      }
      final since = await commands.snapshotChoice(track);
      final result = await client.fetchSourceLyrics(
        item.installId,
        item.itemId,
        account: item.account,
        cancel: cancel,
      );
      if (_disposed || trackChanged) return PlayingFetchResult.ignored;
      switch (result) {
        case SourceAbandoned():
          return PlayingFetchResult.ignored;
        case SourceFailed(:final kind):
          runs.failed(ticket, failureOfKind(kind), source, wanted: use);
          return PlayingFetchResult.failed;
        case SourceSkipped(:final reason):
          runs.failed(ticket, failureOfSkip(reason), source, wanted: use);
          return PlayingFetchResult.failed;
        case SourceOk(:final value):
          final stored = await commands.storePlaying(
            track,
            item,
            source.name,
            value,
            use: use,
            since: since,
          );
          // Read the rows the way their watchers do (same parse), so they are
          // served before the spinner goes.
          for (final row in await cache.readFresh(key, now: commands.now())) {
            await entryOfRow(row, commands.run);
          }
          if (stored == PlayingStore.used) {
            final pin = await commands.pins.read(track);
            if (pin != null) await pickOfRow(pin, commands.run);
          }
          runs.answered(ticket);
          return switch (stored) {
            PlayingStore.used => PlayingFetchResult.used,
            PlayingStore.cached => PlayingFetchResult.cached,
            PlayingStore.missed => PlayingFetchResult.missed,
          };
      }
    } on Object catch (e) {
      _log.warning('Fetching the source lyrics failed: ${e.runtimeType}');
      final t = ticket;
      if (t != null) {
        runs.failed(t, PlayingRunFailure.noAnswer, failedOn!, wanted: use);
      }
      return _disposed ? PlayingFetchResult.ignored : PlayingFetchResult.failed;
    } finally {
      if (cancel != null) _cancels.remove(cancel);
      try {
        close?.call();
      } on Object catch (_) {
        // The container is gone; the listener went with it.
      }
      // A run that ended without an answer (dropped, disposed) is over.
      if (ticket != null) runs.abandoned(ticket);
    }
  }
}
