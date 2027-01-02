import 'dart:async';
import 'dart:math';

import 'package:logging/logging.dart';

import '../../../library/domain/scan/artist_split.dart';
import '../../../library/domain/search/track_search.dart';
import '../../../library/domain/song_lookup/song_match.dart';
import '../../../media/domain/remote_sources.dart';
import '../../../media/domain/track_id.dart';
import '../../../media/domain/track_info.dart';
import '../../../plugins/data/run/run_cancel.dart';
import '../../domain/contract/contract_limits.dart';
import '../../domain/contract/online_card.dart';
import '../../domain/failure/online_failure.dart';
import '../../domain/match/play_candidate.dart';
import '../../domain/match/play_result.dart';
import '../../domain/results/result_kind.dart';
import '../run/streaming_run_client.dart';
import '../tracks/online_track_writer.dart';
import 'play_match_store.dart';

/// How long the sources after this one wait for its answer.
const sourceHedge = Duration(seconds: 5);

/// Sources after the first asked at the same time.
const sourcesAtOnce = 3;

/// Between two background lookups of one source.
const backgroundGap = Duration(seconds: 1);

/// How long a source rests after a rate limit that names no time.
const defaultRest = Duration(seconds: 60);

/// Versions one source adds to [Unsure].
const _versionsPerSource = 5;

final _log = Logger('online.match');

/// Finds the version a song plays from: the remembered one, then the Library,
/// then the playing sources. Its memory of filters, rests and misses lasts as
/// long as the object.
class PlayMatcher {
  PlayMatcher({
    required this._store,
    required this._search,
    required this._loadRows,
    required this._remoteSources,
    required this._client,
    this._splitRules,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final PlayMatchStore _store;
  final TrackSearch _search;
  final Future<List<TrackInfo>> Function(List<TrackId> ids) _loadRows;
  final RemoteSources Function() _remoteSources;
  final StreamingRunClient _client;
  final ArtistSplitRules? Function()? _splitRules;
  final DateTime Function() _now;

  /// The songs filter each source offered on its last page.
  final _songFilters = <String, String>{};

  /// Sources a background lookup leaves alone until then.
  final _resting = <String, DateTime>{};

  /// Done when the next background lookup of a source may start.
  final _gaps = <String, Future<void>>{};

  /// What the sources said about a song with no sure version, this session,
  /// by song and sources.
  final _misses = <(PlayKey, String), List<_Answer?>>{};

  RunCancel? _tap;

  /// [sources] are the installs that play, best first. A lookup that is not
  /// [background] cancels the one before it; one that is [keep] (a save)
  /// neither cancels nor is cancelled by a later one, and what it finds also
  /// replaces a pick of the user that cannot play: the heart and the menu follow
  /// the version that was saved. [fresh] asks the sources again for a song that
  /// had no sure version.
  Future<PlayMatchResult> match(
    PlayKey key,
    WantedSong wanted, {
    required List<String> sources,
    bool background = false,
    bool fresh = false,
    bool keep = false,
    RunCancel? cancel,
  }) async {
    final token = RunCancel();
    if (!background && !keep) {
      _tap?.cancel();
      _tap = token;
    }
    final unlink = cancel?.listen(token.cancel);
    final watch = Stopwatch()..start();
    try {
      final result = await _match(
        key,
        wanted,
        sources: sources,
        background: background,
        fresh: fresh,
        keep: keep,
        token: token,
      );
      // Never a title or a query: they are what the user listens to.
      _log.info(
        '${result.runtimeType}, ${sources.length} sources, '
        '${watch.elapsedMilliseconds} ms',
      );
      return result;
    } on OnlineWriteCancelled {
      return const MatchAbandoned();
    } finally {
      unlink?.call();
      if (identical(_tap, token)) _tap = null;
    }
  }

  /// The user's own pick for [key]; no lookup replaces it. Null when
  /// cancelled. Throws [OnlineWriteRefused] when its source changed.
  Future<TrackId?> choose(
    PlayKey key,
    PlayVersion version, {
    RunCancel? cancel,
  }) async {
    bool cancelled() => cancel?.isCancelled ?? false;
    try {
      switch (version) {
        case LibraryVersion(:final info):
          await _store.saveTrack(
            key,
            info.id,
            chosen: true,
            cancelled: cancelled,
          );
          return info.id;
        case SourceVersion(:final installId, :final card):
          return await _store.saveCard(
            key,
            installId,
            card,
            chosen: true,
            cancelled: cancelled,
          );
      }
    } on OnlineWriteCancelled {
      return null;
    }
  }

  /// Library songs for [wanted], or for the user's own [query].
  Future<List<PlayMatch<PlayVersion>>> libraryVersions(
    WantedSong wanted, {
    String? query,
  }) => _libraryVersions(wanted, _splitRules?.call(), query: query);

  /// What one source has for [wanted], or for the user's own [query]: every
  /// answer judged, none written.
  Future<({List<PlayMatch<PlayVersion>> versions, OnlineFailure? failure})>
  versionsFrom(
    String installId,
    WantedSong wanted, {
    String? query,
    RunCancel? cancel,
  }) async {
    final rules = _splitRules?.call();
    final text = _queryText(wanted, rules, query);
    if (text.isEmpty) {
      return (versions: <PlayMatch<PlayVersion>>[], failure: null);
    }
    final token = RunCancel();
    final unlink = cancel?.listen(token.cancel);
    try {
      final answer = await _ask(installId, text, wanted, rules, false, token);
      return switch (answer) {
        _Answered(:final versions) => (versions: versions, failure: null),
        _Failed(:final failure) => (
          versions: <PlayMatch<PlayVersion>>[],
          failure: failure,
        ),
      };
    } on Object catch (e) {
      _log.warning('a source lookup failed: ${e.runtimeType}');
      return (versions: <PlayMatch<PlayVersion>>[], failure: _internal.failure);
    } finally {
      unlink?.call();
    }
  }

  String _queryText(WantedSong wanted, ArtistSplitRules? rules, String? own) {
    final query = songLookupQuery(wanted.title, wanted.artist, rules: rules);
    final text = own?.trim() ?? '${query.title} ${query.artist}'.trim();
    return String.fromCharCodes(text.runes.take(maxQueryRunes)).trim();
  }

  Future<PlayMatchResult> _match(
    PlayKey key,
    WantedSong wanted, {
    required List<String> sources,
    required bool background,
    required bool fresh,
    required bool keep,
    required RunCancel token,
  }) async {
    bool cancelled() => token.isCancelled;
    final started = _now().millisecondsSinceEpoch;
    Future<void> releasePick() async {
      if (keep) await _store.releasePick(key, before: started);
    }

    final remembered = await _store.reuse(key, cancelled: cancelled);
    if (cancelled()) return const MatchAbandoned();
    if (remembered != null) return Matched(remembered);

    final rules = _splitRules?.call();
    final library = await _libraryVersions(wanted, rules);
    if (cancelled()) return const MatchAbandoned();
    final own = library.where((m) => m.sure).firstOrNull;
    if (own != null) {
      final id = (own.item as LibraryVersion).info.id;
      await releasePick();
      await _store.saveTrack(key, id, cancelled: cancelled);
      return Matched(id);
    }

    final missKey = (key, sources.join('\n'));
    final answers =
        (fresh ? null : _misses[missKey]) ??
        await _askSources(
          wanted,
          sources,
          rules,
          background: background,
          token: token,
        );
    if (cancelled()) return const MatchAbandoned();

    final failed = {
      for (var i = 0; i < sources.length; i++)
        if (answers[i] case _Failed(:final failure)) sources[i]: failure,
    };
    for (final answer in answers) {
      if (answer is! _Answered) continue;
      final sure = answer.versions.where((m) => m.sure).firstOrNull;
      if (sure == null) continue;
      final version = sure.item as SourceVersion;
      try {
        await releasePick();
        final id = await _store.saveCard(
          key,
          version.installId,
          version.card,
          cancelled: cancelled,
        );
        return Matched(id, failed: failed);
      } on OnlineWriteRefused {
        return NotFound(
          failed: {
            ...failed,
            version.installId: const OnlineFailure(
              OnlineFailureKind.pluginChanged,
            ),
          },
        );
      }
    }

    final versions = [
      ...library.where((m) => m.sameSong).take(_versionsPerSource),
      for (final answer in answers)
        if (answer is _Answered)
          ...answer.versions.where((m) => m.sameSong).take(_versionsPerSource),
    ];
    final PlayMatchResult result;
    if (versions.isNotEmpty) {
      result = Unsure(versions, failed: failed);
    } else if (sources.isEmpty) {
      result = const NoPlayer();
    } else if (answers.any((a) => a is _Answered)) {
      result = NotFound(failed: failed);
    } else if (failed.values.any((f) => f.kind == OnlineFailureKind.network)) {
      // Nobody answered, so nobody said the song is not there.
      result = Offline(failed: failed);
    } else {
      final rests = [for (final f in failed.values) ?f.until]..sort();
      result = rests.isEmpty
          ? NotFound(failed: failed)
          : RateLimited(rests.first, failed: failed);
    }
    // A source that failed may answer next time.
    if (failed.isEmpty) _misses[missKey] = answers;
    return result;
  }

  /// Library songs judged against [wanted]: by title and artist first, then by
  /// title alone when that found nothing sure.
  Future<List<PlayMatch<PlayVersion>>> _libraryVersions(
    WantedSong wanted,
    ArtistSplitRules? rules, {
    String? query,
  }) async {
    final own = query?.trim();
    final asked = songLookupQuery(wanted.title, wanted.artist, rules: rules);
    final sources = _remoteSources();
    var found = <PlayMatch<PlayVersion>>[];
    for (final text in {
      if (own != null)
        own
      else ...[
        '${asked.title} ${asked.artist}'.trim(),
        asked.title,
      ],
    }) {
      final hits = await _search.searchTracks(text);
      if (hits.rows.isEmpty) continue;
      final infos = await _loadRows([for (final hit in hits.rows) hit.id]);
      found = rankPlayVersions<PlayVersion>(
        wanted,
        [
          for (final info in infos)
            if (!info.cloudGone &&
                sources.stateOf(info.remote) == TrackSourceState.available)
              LibraryVersion(info),
        ],
        (v) => v.listing,
        rules: rules,
      );
      if (found.any((m) => m.sure)) break;
    }
    return found;
  }

  /// One answer per source; null for one not asked, or dropped before its
  /// time was up. Stops at the first sure version no earlier source can still
  /// beat.
  Future<List<_Answer?>> _askSources(
    WantedSong wanted,
    List<String> sources,
    ArtistSplitRules? rules, {
    required bool background,
    required RunCancel token,
  }) async {
    final answers = List<_Answer?>.filled(sources.length, null);
    final text = _queryText(wanted, rules, null);
    if (text.isEmpty) return answers;

    final overdue = List.filled(sources.length, false);
    final cancels = <RunCancel>[];
    final timers = <Timer>[];
    var wake = Completer<void>();
    void poke() {
      if (!wake.isCompleted) wake.complete();
    }

    void ask() {
      final i = cancels.length;
      final cancel = RunCancel();
      cancels.add(cancel);
      timers.add(
        Timer(sourceHedge, () {
          overdue[i] = true;
          poke();
        }),
      );
      unawaited(
        _ask(sources[i], text, wanted, rules, background, cancel)
            .catchError((Object e) {
              _log.warning('a source lookup failed: ${e.runtimeType}');
              return _internal;
            })
            .then((answer) {
              answers[i] = answer;
              poke();
            }),
      );
    }

    final unlink = token.listen(poke);
    try {
      while (!token.isCancelled && sources.isNotEmpty) {
        final sure = answers.indexWhere(
          (a) => a is _Answered && a.versions.any((m) => m.sure),
        );
        if (sure >= 0) {
          if (Iterable<int>.generate(sure)
              .every((i) => answers[i] != null || overdue[i])) {
            break;
          }
        } else {
          if (cancels.isEmpty) ask();
          if (answers.first != null || overdue.first) {
            // One silent past its time no longer holds a place.
            int running() => Iterable<int>.generate(
              max(cancels.length - 1, 0),
              (i) => i + 1,
            ).where((i) => answers[i] == null && !overdue[i]).length;
            while (cancels.length < sources.length &&
                running() < sourcesAtOnce) {
              ask();
            }
          }
          final waiting = [
            for (var i = 0; i < cancels.length; i++)
              if (answers[i] == null) i,
          ];
          // A silent source is given up only for something to show.
          if (cancels.length == sources.length &&
              (waiting.isEmpty ||
                  waiting.every((i) => overdue[i]) &&
                      answers.any(
                        (a) =>
                            a is _Answered && a.versions.any((m) => m.sameSong),
                      ))) {
            break;
          }
        }
        await wake.future;
        wake = Completer<void>();
      }
    } finally {
      unlink();
      for (final timer in timers) {
        timer.cancel();
      }
      for (var i = 0; i < cancels.length; i++) {
        if (answers[i] == null) cancels[i].cancel();
      }
    }
    // A late answer must not change what the caller reads.
    return [
      for (var i = 0; i < answers.length; i++)
        answers[i] ??
            (overdue[i]
                ? const _Failed(OnlineFailure(OnlineFailureKind.timeout))
                : null),
    ];
  }

  Future<_Answer> _ask(
    String installId,
    String query,
    WantedSong wanted,
    ArtistSplitRules? rules,
    bool background,
    RunCancel cancel,
  ) async {
    Completer<void>? ran;
    if (background) {
      final before = _gaps[installId];
      final done = ran = Completer<void>();
      _gaps[installId] = done.future;
      await before;
      final until = _resting[installId];
      if (cancel.isCancelled || until != null && until.isAfter(_now())) {
        done.complete();
        return until == null
            ? _internal
            : _Failed(
                OnlineFailure(OnlineFailureKind.rateLimited, until: until),
              );
      }
    }
    try {
      final answer = await _client.search(
        installId,
        query,
        filter: _songFilters[installId],
        cancel: cancel,
        // No signed-in session, and nothing refreshed behind the user's back.
        aiOptions: const AiRunOptions(refreshAlbums: false),
        pausesOnRateLimit: !background,
      );
      switch (answer) {
        case OnlineOk(:final value):
          final filter = kindFilters(value.page)[ResultKind.songs];
          if (filter != null) _songFilters[installId] = filter;
          final cards = <String, OnlineCard>{
            for (final section in value.page.sections)
              for (final card in section.cards)
                if (card.kind == OnlineCardKind.track) card.id: card,
          };
          return _Answered(
            rankPlayVersions<PlayVersion>(
              wanted,
              [for (final card in cards.values) SourceVersion(installId, card)],
              (v) => v.listing,
              rules: rules,
              wholeAnswer: true,
            ),
          );
        case OnlineFailed(:final failure):
          switch (failure.kind) {
            case OnlineFailureKind.rateLimited:
              final until = _now().add(failure.retryAfter ?? defaultRest);
              if (background) _resting[installId] = until;
              return _Failed(
                OnlineFailure(
                  failure.kind,
                  retryAfter: failure.retryAfter,
                  until: until,
                ),
              );
            case OnlineFailureKind.paused when failure.until == null:
              return _Failed(
                OnlineFailure(failure.kind, until: _now().add(defaultRest)),
              );
            default:
              return _Failed(failure);
          }
        case OnlineAbandoned():
          return _internal;
      }
    } finally {
      if (ran != null) {
        Timer(backgroundGap, ran.complete);
      }
    }
  }
}

sealed class _Answer {
  const _Answer();
}

final class _Answered extends _Answer {
  const _Answered(this.versions);

  final List<PlayMatch<PlayVersion>> versions;
}

final class _Failed extends _Answer {
  const _Failed(this.failure);

  final OnlineFailure failure;
}

/// Cancelled, or a fault of ours.
const _internal = _Failed(OnlineFailure(OnlineFailureKind.internal));
