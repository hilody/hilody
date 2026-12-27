import 'dart:async';

import 'package:logging/logging.dart';

import '../../../library/domain/scan/artist_split.dart';
import '../../../media/domain/track_id.dart';
import '../../../plugins/data/run/run_cancel.dart';
import '../../domain/online/lookup_target.dart';
import '../../domain/online/lyrics_candidate.dart';
import '../../domain/online/online_cache_pick.dart';
import '../../domain/online/online_text.dart';
import '../lyrics_parse_jobs.dart';
import '../reading/ruby_json_codec.dart';
import 'lyrics_run_client.dart';
import 'online_backoff.dart';
import 'online_cache_store.dart';
import 'online_lookups.dart' show TimerFactory;
import 'run_online_lookup.dart';

/// How long a song is left alone before its word times are asked for.
const wordTimesDelay = Duration(seconds: 10);

final _log = Logger('word_times');

/// Word times found and not written yet.
typedef _Held = ({
  TrackId trackId,
  String cacheKey,
  String installId,
  LyricsCandidate chosen,
});

/// Asks the plugins for the word times of a song whose saved lyrics have line
/// times only: one quiet pass per queue entry. A found text is held, so the
/// lyrics on screen never change under the user, and written when the entry
/// changes or nothing shows the track's lyrics any more. A plugin that had
/// none is marked and not asked again for the song. Lives as long as the app.
class WordTimesRefresh {
  WordTimesRefresh({
    required this._client,
    required this._cache,
    required this._backoff,
    required this._plugins,
    required this._offline,
    required this._artistRules,
    required this._timer,
    required this._now,
    required this._parse,
    required this._entryOf,
    required void Function() Function(void Function(int? entryId)) listenEntry,
  }) {
    _entry = _entryOf();
    _since = _now();
    _unlisten = listenEntry(_onEntry);
  }

  /// Asked for only when a search runs: it needs the plugin runtime.
  final LyricsRunClient Function() _client;
  final OnlineCacheStore _cache;
  final OnlineBackoff _backoff;

  /// The install ids that can be asked for word times now, in the order they
  /// are asked for lyrics.
  final List<String> Function() _plugins;
  final bool Function() _offline;
  final ArtistSplitRules Function() _artistRules;
  final TimerFactory _timer;
  final DateTime Function() _now;
  final IsolateRunner _parse;
  final int? Function() _entryOf;
  late final void Function() _unlisten;

  int? _entry;

  /// When [_entry] was loaded: lyrics saved since then are not asked about.
  late DateTime _since;

  /// Counts the entries; work of an older one is dropped.
  int _round = 0;

  /// The entry had its one pass.
  bool _taken = false;
  Timer? _wait;
  RunCancel? _cancel;
  _Held? _held;
  final _viewed = <TrackId>{};
  bool _disposed = false;

  void _onEntry(int? entryId) {
    if (_disposed || entryId == _entry) return;
    _stop();
    _write();
    _entry = entryId;
    _since = _now();
    _taken = false;
  }

  /// The user deleted saved lyrics, refused the shown ones or turned the
  /// automatic search off: what this entry asked for or holds is dropped. The
  /// entry is not asked again.
  void forget() {
    _stop();
    _held = null;
  }

  void _stop() {
    _round++;
    _wait?.cancel();
    _cancel?.cancel();
  }

  /// The lyrics of [trackId] are shown somewhere until the returned call.
  void Function() viewed(TrackId trackId) {
    _viewed.add(trackId);
    return () {
      _viewed.remove(trackId);
      // Later: a disposal of the whole app releases the views first, and then
      // nothing is written.
      scheduleMicrotask(() {
        if (!_disposed &&
            _held?.trackId == trackId &&
            !_viewed.contains(trackId)) {
          _write();
        }
      });
    };
  }

  /// The playing track of [target] shows line-timed lyrics saved at
  /// [fetchedAt]. [needReading]: they carry a plugin reading, so only a result
  /// with one may replace them.
  void want(
    LookupTarget target, {
    required DateTime fetchedAt,
    required bool needReading,
    required RejectedResults rejected,
  }) {
    _onEntry(_entryOf());
    if (_entry == null || _taken || !fetchedAt.isBefore(_since)) return;
    _taken = true;
    final round = _round;
    _wait = _timer(wordTimesDelay, () {
      unawaited(
        _run(round, target, needReading, rejected).catchError((Object e) {
          _log.warning('word times failed (${e.runtimeType})');
        }),
      );
    });
  }

  Future<void> _run(
    int round,
    LookupTarget target,
    bool needReading,
    RejectedResults rejected,
  ) async {
    bool stale() => _disposed || round != _round;
    final plugins = _plugins();
    if (plugins.isEmpty || _offline()) return;
    final marks = await _cache.wordMarks(target.cacheKey);
    if (stale()) return;
    final cancel = _cancel = RunCancel();
    Future<bool> accept(LyricsCandidate c) async {
      if (!durationExact(c.duration?.inMilliseconds, target.query.duration)) {
        return false;
      }
      // Not fetched yet: only the length can be judged.
      if (!c.hasBody) return true;
      final body = c.body!;
      if (needReading && body.reading == null) return false;
      return _hasWordTimes(_parse, body.syncedLrc);
    }

    for (final installId in plugins) {
      if (marks.contains(installId) || _backoff.of(installId) != null) {
        continue;
      }
      final result = await runOnlineLookup(
        client: _client(),
        installId: installId,
        target: target,
        rejected: rejected,
        cancel: cancel,
        artistRules: _artistRules(),
        accept: accept,
      );
      if (stale()) return;
      switch (result) {
        case LookupFound(:final chosen):
          _held = (
            trackId: target.trackId,
            cacheKey: target.cacheKey,
            installId: installId,
            chosen: chosen,
          );
          if (!_viewed.contains(target.trackId)) _write();
          return;
        case LookupMiss(partial: false):
          await _cache.markWordsAsked(
            target.cacheKey,
            installId,
            now: _now().millisecondsSinceEpoch,
          );
          if (stale()) return;
        case LookupSourceFailed():
          // A dead connection would fail the others too. Not the failure's
          // own kind: a time limit of one plugin is a network failure as well.
          // No backoff either: this pass is not one the user waits for.
          if (_offline()) return;
        case LookupAbandoned():
          return;
        case LookupMiss():
        case LookupSourceSkipped():
        case LookupOwnBody():
          break;
      }
    }
  }

  void _write() {
    final held = _held;
    if (held == null) return;
    _held = null;
    unawaited(
      _put(held).catchError((Object e) {
        _log.warning('word times not saved (${e.runtimeType})');
      }),
    );
  }

  Future<void> _put(_Held held) async {
    final chosen = held.chosen;
    final body = chosen.body!;
    await _cache.putFound(
      held.cacheKey,
      held.installId,
      remoteId: chosen.remoteId,
      syncedText: body.syncedLrc,
      plainText: body.plain,
      instrumental: body.instrumental,
      remoteDurationMs: chosen.duration?.inMilliseconds,
      romanizedText: body.romanizedText,
      romanizedLanguage: body.romanizedLanguage,
      rubyJson: encodeReadingRubyJson(body.reading),
      now: _now().millisecondsSinceEpoch,
      run: _parse,
    );
  }

  void dispose() {
    _disposed = true;
    _stop();
    _unlisten();
  }
}

// Top level: a closure made inside a method would take the service along to
// the isolate.
Future<bool> _hasWordTimes(IsolateRunner run, String? synced) async {
  if (synced == null) return false;
  final text = synced.length > lyricsIsolateThreshold
      ? await run(() => parseOnlineText(synced: synced))
      : parseOnlineText(synced: synced);
  return text != null && text.wordTimed;
}
