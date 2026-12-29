import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../media/domain/track_id.dart';
import '../../domain/results/result_kind.dart';
import '../../domain/results/result_order.dart';
import '../../domain/results/search_hit.dart';
import '../../domain/results/search_place.dart';
import '../search/online_search_state.dart';
import '../search/search_lifecycle.dart';
import '../source/playing_sources_provider.dart';
import 'everywhere_library.dart';
import 'everywhere_round.dart';
import 'everywhere_sources.dart';
import 'everywhere_view.dart';

export 'everywhere_round.dart' show everywhereWait;
export 'everywhere_sources.dart' show everywhereMaxRuns;
export 'everywhere_view.dart';

/// One query searched in every place at once. The places answer through the
/// providers they already have; this joins them, locks the order of each
/// chip's list and keeps it as long as a search is kept (5 minutes). Off
/// screen, the runs under way are cancelled and the clocks stand still.
class EverywhereSearch extends Notifier<EverywhereView> {
  EverywhereSearch(this.query);

  final String query;
  late final _life = SearchLifecycle(() => ref.keepAlive());
  late EverywhereLibrary _library;
  late EverywhereSources _sources;

  /// Null until the sources are known.
  List<String>? _installs;

  /// One round per chip opened; the null chip is "Tất cả".
  final _rounds = <ResultKind?, EverywhereRound>{};
  ResultKind? _kind;
  Map<HitKey, TrackId> _played = const {};
  bool _scheduled = false;

  /// Sources being asked again, as they were when they had failed.
  final _retrying = <String, PlaceStatus>{};

  @override
  EverywhereView build() {
    _library = EverywhereLibrary(ref, query, _schedule)..open();
    _sources = EverywhereSources(ref, query, _schedule);
    _rounds
      ..clear()
      ..[null] = EverywhereRound();
    ref.onDispose(() {
      _life.dispose();
      _stopClocks();
    });
    ref.onCancel(() {
      _life.cancelled();
      _stopClocks();
    });
    ref.onResume(() {
      _life.resumed();
      scheduleMicrotask(() {
        if (!ref.mounted) return;
        // The 5 minutes may have dropped the hold while the page was covered.
        _life.hold();
        _refresh();
      });
    });
    ref.listen(playingSourcesProvider, (_, next) {
      // A list of sources that cannot be read is an empty one.
      final rows = next.value ?? (next.hasError ? const [] : null);
      if (rows == null) return;
      _installs = [for (final row in rows) row.installId];
      _sources.keepOnly(_installs!.toSet());
      _retrying.removeWhere((id, _) => !_installs!.contains(id));
      _schedule();
    }, fireImmediately: true);
    _life.hold();
    _schedule();
    return const EverywhereView();
  }

  /// Shows the chip [kind] (null = "Tất cả"). A chip opened for the first
  /// time starts with what "Tất cả" showed of that kind, but no more than
  /// [everywhereSongRows] rows of the library: its shelf is long, and results
  /// of the sources must not end up below all of it.
  void select(ResultKind? kind) {
    if (kind == _kind) return;
    _kind = kind;
    if (kind != null) {
      _rounds.putIfAbsent(kind, () {
        final seen = _rounds[null]!.visible[kind] ?? const <HitKey>[];
        var fromLibrary = 0;
        return EverywhereRound()
          ..order[kind] = [
            for (final key in seen)
              if (key.place != const LibraryPlace() ||
                  fromLibrary++ < everywhereSongRows)
                key,
          ];
      });
    }
    _refresh();
  }

  /// One more page of every place of the chip that has one. [scrolled]: the
  /// user scrolled to the end; without it the places paged through their
  /// general search are left alone.
  void loadMore({bool scrolled = false}) {
    final kind = _kind;
    final round = _rounds[kind]!;
    if (kind == null || !round.locked) return;
    final asks = [
      for (final ask in _pageable(kind))
        if (scrolled || !_byScroll(ask, kind)) ask,
    ];
    if (asks.isEmpty) return;
    asks.forEach(_sources.loadMore);
    round.restart();
    _refresh();
  }

  /// Asks [place] again where it failed; its results join the end.
  void retry(SearchPlace place) {
    switch (place) {
      case LibraryPlace():
        _library.retry();
      case PluginPlace(:final installId):
        final kind = _kind;
        final filter = kind == null ? null : _sources.filterOf(installId, kind);
        for (final ask in <SourceAsk>{
          (installId: installId, filter: null),
          (installId: installId, filter: filter),
        }) {
          final view = _sources.view(ask);
          if (ask.filter == null && view is SearchFailed) {
            _retrying[installId] = PlaceStatus(
              place,
              PlaceState.running,
              failure: view.failure,
              retryAt: view.retryAt,
              span: view.span,
              retrying: true,
            );
          }
          // A failed page is retried only where this list asks for pages.
          if (view is SearchFailed ||
              kind != null &&
                  ask.filter == filter &&
                  view is SearchResults &&
                  view.paging is PagingFailed) {
            _sources.retry(ask);
          }
        }
      case AllPlaces() || CloudPlace():
        return;
    }
    // In a chip, a new wait: grey rows at the end say it is being asked.
    if (_kind != null) _rounds[_kind]!.restart();
    _refresh();
  }

  /// Marks the source rows just played.
  void recordPlayed(Map<HitKey, TrackId> ids) {
    if (!ref.mounted) return;
    _played = ids;
    _refresh();
  }

  void _stopClocks() {
    for (final round in _rounds.values) {
      round.stop();
    }
  }

  void _schedule() {
    if (_scheduled) return;
    _scheduled = true;
    scheduleMicrotask(() {
      _scheduled = false;
      _refresh();
    });
  }

  /// The general search of every source, then the filters of the chips opened.
  Iterable<SourceAsk> _wanted() sync* {
    final installs = _installs ?? const [];
    for (final id in installs) {
      yield (installId: id, filter: null);
    }
    for (final kind in _rounds.keys.nonNulls) {
      for (final id in installs) {
        final filter = _sources.filterOf(id, kind);
        if (filter != null) yield (installId: id, filter: filter);
      }
    }
  }

  /// The asks of [kind] that have a next page ready to be asked.
  Iterable<SourceAsk> _pageable(ResultKind kind) sync* {
    for (final id in _installs ?? const <String>[]) {
      final ask = (installId: id, filter: _sources.filterOf(id, kind));
      final view = _sources.view(ask);
      if (view is SearchResults &&
          view.next != null &&
          view.paging is PagingIdle &&
          !_sources.queued(ask)) {
        yield ask;
      }
    }
  }

  /// A kind without a filter pages the general search, and so does a filter
  /// that answers other kinds too: their rows may never reach the end.
  bool _byScroll(SourceAsk ask, ResultKind kind) {
    final view = _sources.view(ask);
    return ask.filter == null ||
        view is SearchResults &&
            view.sections.any(
              (s) => s.cards.any((c) => resultKindOf(c.kind) != kind),
            );
  }

  /// Starts what may start and builds the view. Off screen it does nothing:
  /// [build]'s resume callback comes back here.
  void _refresh() {
    if (!ref.mounted || !_life.visible) return;
    _sources.pump(_wanted().toList());
    _retrying.removeWhere(
      (id, _) => !_sources.busy((installId: id, filter: null)),
    );
    final installs = _installs ?? const <String>[];
    var parts = <ResultKind, List<SearchHit?>>{};
    var answers = <ResultKind, List<PlaceHits>>{};
    for (final MapEntry(key: chip, value: round) in _rounds.entries) {
      // "Tất cả" is always built: it says which chips are dimmed.
      if (chip != null && chip != _kind && round.committed) continue;
      final rows = <ResultKind, List<SearchHit?>>{};
      final asked = <ResultKind, List<PlaceHits>>{};
      var locked = true;
      for (final kind in chip == null ? ResultKind.values : [chip]) {
        final library = _library.hits(kind, chip: chip != null);
        final places = asked[kind] = [
          // Nothing locks before the sources are known.
          (hits: library.hits, pending: library.pending || _installs == null),
          for (final id in installs)
            _sources.hits(id, kind, chip: chip != null),
        ];
        // "Tất cả" shows few songs: a place still asked holds all its turns
        // among them, so the rows of the others stay put when it answers.
        final cut = chip == null && kind == ResultKind.songs;
        final list = orderHits(
          places,
          shown: round.order[kind] ?? const [],
          expired: round.locked,
          skeletons: cut ? everywhereSongRows : skeletonsPerPlace,
        );
        round.order[kind] = list.order;
        final shown = cut
            ? list.rows.take(everywhereSongRows).toList()
            : list.rows;
        round.visible[kind] = [for (final hit in shown) ?hit?.key];
        rows[kind] = shown;
        locked = locked && list.locked;
      }
      if (locked) {
        round.lock();
      } else if (_installs != null) {
        // The 5 seconds are for the sources: not before they are known.
        round.run(_schedule);
      }
      round.committed = locked;
      if (chip == _kind) {
        parts = rows;
        answers = asked;
      }
    }

    bool found(int place) =>
        answers.values.any((places) => places[place].hits.isNotEmpty);
    bool pending(int place) =>
        answers.values.any((places) => places[place].pending);
    PlaceState settled(int place) => pending(place)
        ? PlaceState.running
        : found(place)
        ? PlaceState.done
        : PlaceState.empty;

    final kind = _kind;
    final pageable = kind == null
        ? const <SourceAsk>[]
        : _pageable(kind).toList();
    state = EverywhereView(
      kind: kind,
      parts: parts,
      places: [
        PlaceStatus(
          const LibraryPlace(),
          _library.failed(kind) ? PlaceState.failed : settled(0),
        ),
        for (final (i, id) in installs.indexed)
          _retrying[id] ??
              _sources.status(
                id,
                kind == null ? null : _sources.filterOf(id, kind),
                settled(i + 1),
                found: found(i + 1),
                // "Tất cả" has no next pages, so none of its own can fail.
                pages: kind != null,
              ),
      ],
      kinds: _kinds(installs),
      canLoadMore: pageable.isNotEmpty && _rounds[kind]!.locked,
      byScroll: pageable.any((ask) => _byScroll(ask, kind!)),
      librarySongCount: _library.songCount,
      played: _played,
      locked: _rounds[null]!.locked,
    );
  }

  /// From "Tất cả": a chip must not dim the others.
  Set<ResultKind> _kinds(List<String> installs) => {
    for (final kind in ResultKind.values)
      if (_rounds[null]!.visible[kind]!.isNotEmpty ||
          _library.hits(kind, chip: false).pending ||
          installs.any(
            (id) =>
                _sources.busy((installId: id, filter: null)) ||
                _sources.filterOf(id, kind) != null,
          ))
        kind,
  };
}

/// Keyed by the query as sent: trimmed, not empty, not a pasted link.
final everywhereProvider = NotifierProvider.autoDispose
    .family<EverywhereSearch, EverywhereView, String>(EverywhereSearch.new);
