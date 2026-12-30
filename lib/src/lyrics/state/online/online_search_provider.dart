import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../database/state/database_providers.dart';
import '../../../extension/state/extension_providers.dart';
import '../../../media/domain/track_id.dart';
import '../../../plugins/data/run/run_admission.dart';
import '../../../plugins/data/run/run_cancel.dart';
import '../../../plugins/domain/sources/sources_at_once.dart';
import '../../data/lyrics_facts_query.dart';
import '../../data/online/online_search.dart';
import '../../data/online/source_run.dart';
import '../../domain/online/lyrics_candidate.dart';
import '../../domain/online/lyrics_match.dart';
import '../../domain/online/lyrics_source.dart';
import '../../domain/online/online_cache_pick.dart';
import '../../domain/online/online_search_state.dart';
import 'lyrics_sources_provider.dart';
import 'online_lookup_providers.dart';

final _log = Logger('online_search');

/// The manual search of the picker for one track. Every installed source is
/// asked, [sourcesAtOnce] at a time; a newer search cancels the older one and
/// its late answers are dropped.
class OnlineSearchNotifier extends Notifier<OnlineSearchState> {
  OnlineSearchNotifier(this.trackId);

  final TrackId trackId;
  int _generation = 0;

  /// The generation of the search [state] shows: behind [_generation] while a
  /// newer one waits for the source list.
  int _shown = 0;
  RunCancel _cancel = RunCancel();

  /// Renewed with [_cancel]: cancelled runs hold their slot until they return.
  RunAdmission _slots = RunAdmission(slots: sourcesAtOnce);
  RejectedResults _rejected = const RejectedResults();
  Duration? _duration;

  @override
  OnlineSearchState build() {
    ref.onDispose(() => _cancel.cancel());
    return const OnlineSearchState();
  }

  OnlineSearch get _search =>
      OnlineSearch(ref.read(lyricsRunClientProvider), now: lyricsNowOf(ref));

  bool _current(int generation) => ref.mounted && generation == _generation;

  /// Searches every source for [text]. A blank text does nothing.
  Future<void> search(String text) async {
    final query = text.trim();
    if (query.isEmpty) return;
    final generation = ++_generation;
    // A fetch of the older search is never joined by the newer one.
    _fetches.clear();
    _cancel.cancel();
    final cancel = _cancel = RunCancel();
    _slots = RunAdmission(slots: sourcesAtOnce);
    // A search by the user lifts the failure pauses of the sources.
    ref.read(onlineBackoffProvider).clear();
    if (!await _sourcesLoaded(generation)) return;
    final sources = ref.read(lyricsSourcesProvider);
    _shown = generation;
    state = OnlineSearchState(
      text: query,
      bySource: {for (final s in sources) s.id: SourceSearch.loading},
    );
    try {
      await _loadContext();
    } on Object catch (e) {
      // Without the rejects and the duration the results are not judged for
      // the song; the search still lists them.
      _log.warning('manual search context failed: ${e.runtimeType}');
      _rejected = const RejectedResults();
      _duration = null;
    }
    if (!_current(generation)) return;
    try {
      await _run(query, sources, generation, cancel);
    } finally {
      // A run that threw never answered: nothing else would end its wait.
      _giveUp(generation, (_, part) => part.phase == SourceSearchPhase.loading);
    }
  }

  /// Asks the source [sourceId] again for the words shown, after it failed or
  /// once its pause is over. The other sources keep what they gave.
  Future<void> retry(String sourceId) async {
    final generation = _generation;
    if (_shown != generation) return;
    final part = state.bySource[sourceId];
    if (part == null || part.retrying) return;
    if (part.phase != SourceSearchPhase.failed &&
        part.phase != SourceSearchPhase.paused) {
      return;
    }
    if (part.until?.isAfter(lyricsNowOf(ref)()) ?? false) return;
    final source = ref
        .read(lyricsSourcesProvider)
        .where((s) => s.id == sourceId)
        .firstOrNull;
    if (source == null) return;
    state = state.copyWith(
      bySource: {...state.bySource, sourceId: part.asRetrying()},
    );
    try {
      await _run(state.text, [source], generation, _cancel);
    } on Object catch (e) {
      _log.warning('source retry failed: ${e.runtimeType}');
    } finally {
      _giveUp(generation, (id, part) => id == sourceId && part.retrying);
    }
  }

  /// Fails every source still [stuck] in the search of [generation].
  void _giveUp(int generation, bool Function(String, SourceSearch) stuck) {
    if (!_current(generation)) return;
    state = state.copyWith(
      bySource: {
        for (final MapEntry(:key, :value) in state.bySource.entries)
          key: stuck(key, value)
              ? const SourceSearch(
                  SourceSearchPhase.failed,
                  failure: SourceSearchFailure.server,
                )
              : value,
      },
    );
  }

  Future<void> _run(
    String text,
    List<LyricsSource> sources,
    int generation,
    RunCancel cancel,
  ) => _search.search(
    text: text,
    sources: sources,
    rejected: _rejected,
    trackDuration: _duration,
    cancel: cancel,
    slots: _slots,
    onSource: (id, part) {
      if (!_current(generation)) return;
      state = state.copyWith(bySource: {...state.bySource, id: part});
    },
  );

  /// The lyrics of [candidate]: its own, or a `lyrics` run whose state shows
  /// in [OnlineSearchState.bodyFetches]. Null when there are none or the
  /// fetch failed.
  Future<LyricsBody?> fetchLyrics(LyricsCandidate candidate) {
    final own = candidate.body;
    if (own != null && own.isUsable) return Future.value(own);
    // A second ask while the first runs gets the same answer.
    final running = _fetches[candidate.ref];
    if (running != null) return running;
    final ref0 = candidate.ref;
    late final Future<LyricsBody?> tracked;
    tracked = _fetchLyrics(candidate).whenComplete(() {
      if (identical(_fetches[ref0], tracked)) _fetches.remove(ref0);
    });
    _fetches[ref0] = tracked;
    return tracked;
  }

  final _fetches = <ResultRef, Future<LyricsBody?>>{};

  Future<LyricsBody?> _fetchLyrics(LyricsCandidate candidate) async {
    final generation = _generation;
    final ref0 = candidate.ref;
    _setFetch(ref0, const BodyFetch(BodyFetchPhase.loading));
    final run = await _search.fetchBody(candidate, cancel: _cancel);
    if (!_current(generation)) return null;
    switch (run) {
      case SourceOk(:final value):
        if (value == null) {
          _setFetch(ref0, const BodyFetch(BodyFetchPhase.missing));
          return null;
        }
        _replaceBody(candidate, value);
        _setFetch(ref0, null);
        return value;
      case SourceFailed(:final kind):
        _setFetch(
          ref0,
          BodyFetch(BodyFetchPhase.failed, failure: searchFailureOf(kind)),
        );
      case SourceSkipped():
        _setFetch(
          ref0,
          const BodyFetch(
            BodyFetchPhase.failed,
            failure: SourceSearchFailure.server,
          ),
        );
      case SourceAbandoned():
        _setFetch(ref0, null);
    }
    return null;
  }

  void _setFetch(ResultRef ref0, BodyFetch? fetch) {
    final next = {...state.bodyFetches};
    fetch == null ? next.remove(ref0) : next[ref0] = fetch;
    state = state.copyWith(bodyFetches: next);
  }

  void _replaceBody(LyricsCandidate candidate, LyricsBody body) {
    final part = state.bySource[candidate.providerId];
    if (part == null) return;
    final matches = [
      for (final m in part.matches)
        m.candidate.ref == candidate.ref
            ? LyricsMatch(
                candidate: m.candidate.withBody(body),
                score: m.score,
                delta: m.delta,
                goodMatch: m.metadataGood,
                metadataGood: m.metadataGood,
                rejected: m.rejected,
              )
            : m,
    ];
    state = state.copyWith(
      bySource: {
        ...state.bySource,
        candidate.providerId: SourceSearch(
          part.phase,
          matches: matches,
          failure: part.failure,
          until: part.until,
        ),
      },
    );
  }

  Future<void> _loadContext() async {
    final facts = await watchLyricsFacts(
      ref.read(appDatabaseProvider),
      trackId,
      traitsOf: (kind) => cloudSourceTraitsOf(ref, kind),
    ).first;
    _duration = facts?.duration;
    final rows = await ref.read(rejectStoreProvider).list(trackId);
    final set = <({String providerId, String remoteId})>{
      for (final r in rows) (providerId: r.providerId, remoteId: r.remoteId),
    };
    _rejected = RejectedResults(
      refs: set,
      hashes: {
        for (final r in rows)
          if (r.contentHash != null) r.contentHash!,
      },
    );
  }

  Completer<void>? _loadedWait;

  Future<bool> _sourcesLoaded(int generation) async {
    if (!ref.read(lyricsSourcesLoadedProvider)) {
      final done = _loadedWait ??= () {
        final c = Completer<void>();
        final sub = ref.listen(lyricsSourcesLoadedProvider, (_, loaded) {
          if (loaded && !c.isCompleted) c.complete();
        });
        ref.onDispose(() {
          if (!c.isCompleted) c.complete();
        });
        // The next wait starts fresh: the flag can go false again (a plugin
        // just installed).
        c.future.whenComplete(() {
          sub.close();
          if (identical(_loadedWait, c)) _loadedWait = null;
        });
        return c;
      }();
      await done.future;
    }
    return _current(generation);
  }
}

final onlineSearchProvider = NotifierProvider.autoDispose
    .family<OnlineSearchNotifier, OnlineSearchState, TrackId>(
      OnlineSearchNotifier.new,
    );
