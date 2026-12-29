import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../media/domain/track_id.dart';
import '../../domain/results/result_kind.dart';
import '../../domain/results/result_order.dart';
import '../../domain/results/search_hit.dart';
import '../../domain/results/search_place.dart';
import '../../domain/source/source_prefs.dart';
import '../search/online_search_state.dart';
import '../search/search_lifecycle.dart';
import '../source/playing_sources_provider.dart';
import 'everywhere_clouds.dart';
import 'everywhere_library.dart';
import 'everywhere_round.dart';
import 'everywhere_sources.dart';
import 'everywhere_view.dart';
import 'search_cloud_accounts.dart';
import 'search_scope.dart';

export 'everywhere_clouds.dart' show everywhereMaxCloudRuns;
export 'everywhere_round.dart' show everywhereWait;
export 'everywhere_sources.dart' show everywhereMaxRuns;
export 'everywhere_view.dart';
export 'search_scope.dart' show EverywhereScope;

/// One query searched in every place at once: the library, the sources, then
/// the cloud accounts. The places answer through the
/// providers they already have; this joins them, locks the order of each
/// chip's list and keeps it as long as a search is kept (5 minutes). Off
/// screen, the runs under way are cancelled and the clocks stand still.
///
/// An [EverywhereScope] narrows the places: the pinned ones, or one cloud
/// account. Each scope keeps its own order; what was asked in one is not asked
/// again in another.
class EverywhereSearch extends Notifier<EverywhereView> {
  EverywhereSearch(this.query);

  final String query;
  late final _life = SearchLifecycle(() => ref.keepAlive());
  late EverywhereLibrary _library;
  late EverywhereSources _sources;
  late EverywhereClouds _clouds;

  /// Null until the sources are known.
  List<String>? _installs;

  /// Whether the cloud accounts are known.
  bool _accountsKnown = false;

  /// One round per scope and chip opened; the null chip is "Tất cả".
  final _rounds = <(EverywhereScope, ResultKind?), EverywhereRound>{};
  EverywhereScope _scope = (pinned: false, account: null);
  Set<String> _pins = const {};
  ResultKind? _kind;
  Map<HitKey, TrackId> _played = const {};
  bool _scheduled = false;

  /// Sent again: the lists get a new order once nothing is awaited, unless the
  /// user has turned to them meanwhile.
  bool _resort = false;
  int _sorts = 0;

  /// Places being asked again, as they were when they had failed.
  final _retrying = <SearchPlace, PlaceStatus>{};

  @override
  EverywhereView build() {
    _library = EverywhereLibrary(ref, query, _schedule)..open();
    _sources = EverywhereSources(ref, query, _schedule);
    _clouds = EverywhereClouds(ref, query, _schedule);
    _accountsKnown = false;
    _rounds.clear();
    _resort = false;
    ref.onDispose(() {
      _life.dispose();
      _stopClocks();
    });
    ref.onCancel(() {
      keepOrder();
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
    ref.listen(everywhereScopeProvider, (_, next) {
      _scope = next;
      keepOrder();
      _schedule();
    }, fireImmediately: true);
    ref.listen(searchPinsProvider, (_, next) {
      _pins = next;
      _schedule();
    }, fireImmediately: true);
    ref.listen(playingSourcesProvider, (_, next) {
      // A list of sources that cannot be read is an empty one.
      final rows = next.value ?? (next.hasError ? const [] : null);
      if (rows == null) return;
      _installs = [for (final row in rows) row.installId];
      _sources.keepOnly(_installs!.toSet());
      _retrying.removeWhere(
        (place, _) =>
            place is PluginPlace && !_installs!.contains(place.installId),
      );
      _schedule();
    }, fireImmediately: true);
    ref.listen(searchCloudAccountsProvider, (_, next) {
      if (next == null) return;
      _accountsKnown = true;
      _clouds.accounts = next;
      _retrying.removeWhere(
        (place, _) =>
            place is CloudPlace && !_clouds.uids.contains(place.accountUid),
      );
      _schedule();
    }, fireImmediately: true);
    _life.hold();
    _schedule();
    return const EverywhereView();
  }

  bool get _asksLibrary => _scope.account == null;

  List<String> get _scopedInstalls => [
    if (_scope.account == null)
      for (final id in _installs ?? const <String>[])
        if (!_scope.pinned || _pins.contains(id)) id,
  ];

  bool _asksAccount(String uid) => _scope.account != null
      ? uid == _scope.account
      : !_scope.pinned || _pins.contains(cloudPinId(_clouds.kindOf(uid)));

  List<String> get _scopedAccounts => [
    for (final uid in _clouds.uids)
      if (_asksAccount(uid)) uid,
  ];

  /// The round of the chip [kind] in the scope shown. A chip opened for the
  /// first time starts with what "Tất cả" showed of that kind, but no more
  /// than [everywhereSongRows] rows of the library: its shelf is long, and
  /// results of the sources must not end up below all of it.
  EverywhereRound _round(ResultKind? kind) =>
      _rounds.putIfAbsent((_scope, kind), () {
        final round = EverywhereRound();
        if (kind == null) return round;
        final seen = _round(null).visible[kind] ?? const <HitKey>[];
        var fromLibrary = 0;
        return round
          ..order[kind] = [
            for (final key in seen)
              if (key.place != const LibraryPlace() ||
                  fromLibrary++ < everywhereSongRows)
                key,
          ];
      });

  /// Shows the chip [kind] (null = "Tất cả").
  void select(ResultKind? kind) {
    if (kind == _kind) return;
    keepOrder();
    _kind = kind;
    _refresh();
  }

  /// One more page of every place of the chip that has one. [scrolled]: the
  /// user scrolled to the end; without it the places paged through their
  /// general search are left alone.
  void loadMore({bool scrolled = false}) {
    final kind = _kind;
    final round = _round(kind);
    if (kind == null || !round.locked) return;
    final asks = [
      for (final ask in _pageable(kind))
        if (scrolled || !_byScroll(ask, kind)) ask,
    ];
    final accounts = [
      for (final uid in _cloudPageable(kind))
        if (scrolled || !_clouds.stalled(uid)) uid,
    ];
    if (asks.isEmpty && accounts.isEmpty) return;
    asks.forEach(_sources.loadMore);
    accounts.forEach(_clouds.ask);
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
            _retrying[place] = PlaceStatus(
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
      case CloudPlace(:final accountUid):
        final failure = _clouds.failure(accountUid);
        if (failure != null) {
          _retrying[place] = PlaceStatus(
            place,
            PlaceState.running,
            failure: failure,
            retrying: true,
          );
          _clouds.ask(accountUid);
        } else if (_kind == ResultKind.songs &&
            _clouds.pageFailure(accountUid) != null) {
          _clouds.ask(accountUid);
        }
      case AllPlaces():
        return;
    }
    // In a chip, a new wait: grey rows at the end say it is being asked.
    if (_kind != null) _round(_kind).restart();
    _refresh();
  }

  /// The order shown stays: the user is reading it.
  void keepOrder() => _resort = false;

  /// The same query sent again: what failed is asked again. Only when a place
  /// has answered since the order of "Tất cả" locked, a new order is made from
  /// the answers there are, so that place is no longer behind the others.
  /// Otherwise no row moves. [retry] keeps the order. [atTop]: the list shown
  /// is at its top; a list scrolled away is never reordered.
  void resubmit({bool atTop = true}) {
    // Leaving a chip starts "Tất cả" at its top.
    final top = atTop || _kind != null;
    select(null);
    for (final p in state.places) {
      if (p.state == PlaceState.failed) retry(p.place);
    }
    _resort = top;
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
    final installs = _scopedInstalls;
    for (final id in installs) {
      yield (installId: id, filter: null);
    }
    for (final kind in {
      for (final (scope, kind) in _rounds.keys)
        if (scope == _scope) ?kind,
    }) {
      for (final id in installs) {
        final filter = _sources.filterOf(id, kind);
        if (filter != null) yield (installId: id, filter: filter);
      }
    }
  }

  /// The asks of [kind] that have a next page ready to be asked.
  Iterable<SourceAsk> _pageable(ResultKind kind) sync* {
    for (final id in _scopedInstalls) {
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

  /// The accounts with a next page of [kind] ready to be asked.
  Iterable<String> _cloudPageable(ResultKind kind) => kind == ResultKind.songs
      ? _scopedAccounts.where(_clouds.pageable)
      : const [];

  /// Starts what may start and builds the view. Off screen it does nothing:
  /// [build]'s resume callback comes back here.
  void _refresh() {
    if (!ref.mounted || !_life.visible) return;
    // "Tất cả" first: the chips start from what it shows.
    _round(null);
    _round(_kind);
    _sources.pump(_wanted().toList(), searched: _scopedInstalls.toSet());
    _clouds.pump(_asksAccount);
    _retrying.removeWhere(
      (place, _) => switch (place) {
        PluginPlace(:final installId) => !_sources.busy((
          installId: installId,
          filter: null,
        )),
        CloudPlace(:final accountUid) => !_clouds.busy(accountUid),
        _ => true,
      },
    );
    final installs = _scopedInstalls;
    final accounts = _scopedAccounts;
    final known =
        (_installs != null || _scope.account != null) && _accountsKnown;
    var parts = <ResultKind, List<SearchHit?>>{};
    var answers = <ResultKind, List<PlaceHits>>{};
    for (final MapEntry(key: (scope, chip), value: round) in _rounds.entries) {
      if (scope != _scope) continue;
      // "Tất cả" is always built: it says which chips are dimmed.
      if (chip != null && chip != _kind && round.committed) continue;
      final rows = <ResultKind, List<SearchHit?>>{};
      final asked = <ResultKind, List<PlaceHits>>{};
      var locked = true;
      for (final kind in chip == null ? ResultKind.values : [chip]) {
        final library = _asksLibrary
            ? _library.hits(kind, chip: chip != null)
            : (hits: const <SearchHit>[], pending: false);
        final places = asked[kind] = [
          // Nothing locks before the places are known.
          (hits: library.hits, pending: library.pending || !known),
          for (final id in installs)
            _sources.hits(id, kind, chip: chip != null),
          for (final uid in accounts) _clouds.hits(uid, kind),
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
        if (chip == null) {
          round.answered ??= _answered(asked.values, installs, accounts);
        }
      } else if (known) {
        // The 5 seconds are for the other places: not before they are known.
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
    final cloudPages = kind == null
        ? const <String>[]
        : _cloudPageable(kind).toList();
    state = EverywhereView(
      kind: kind,
      parts: parts,
      places: [
        PlaceStatus(
          const LibraryPlace(),
          _asksLibrary && _library.failed(kind)
              ? PlaceState.failed
              : settled(0),
        ),
        for (final (i, id) in installs.indexed)
          _retrying[PluginPlace(id)] ??
              _sources.status(
                id,
                kind == null ? null : _sources.filterOf(id, kind),
                settled(i + 1),
                found: found(i + 1),
                // "Tất cả" has no next pages, so none of its own can fail.
                pages: kind != null,
              ),
        for (final (i, uid) in accounts.indexed)
          _retrying[CloudPlace(uid)] ??
              _clouds.status(
                uid,
                settled(1 + installs.length + i),
                found: found(1 + installs.length + i),
                pages: kind == ResultKind.songs,
              ),
      ],
      kinds: _kinds(installs, accounts),
      canLoadMore:
          (pageable.isNotEmpty || cloudPages.isNotEmpty) && _round(kind).locked,
      byScroll:
          pageable.any((ask) => _byScroll(ask, kind!)) ||
          cloudPages.any(_clouds.stalled),
      librarySongCount: _asksLibrary ? _library.songCount : 0,
      played: _played,
      locked: _round(null).locked,
      sorts: _sorts,
    );
    _sortAgain(_answered(answers.values, installs, accounts));
  }

  /// The places with results in [kinds], the lists of each place in turn.
  Set<SearchPlace> _answered(
    Iterable<List<PlaceHits>> kinds,
    List<String> installs,
    List<String> accounts,
  ) {
    final places = [
      const LibraryPlace(),
      for (final id in installs) PluginPlace(id),
      for (final uid in accounts) CloudPlace(uid),
    ];
    return {
      for (final (i, place) in places.indexed)
        if (kinds.any((lists) => lists[i].hits.isNotEmpty)) place,
    };
  }

  /// The new order [resubmit] asked for, once every place has answered.
  void _sortAgain(Set<SearchPlace> answered) {
    if (!_resort) return;
    if (state.places.any((p) => p.state == PlaceState.running || p.retrying)) {
      return;
    }
    _resort = false;
    final ordered = _round(null).answered;
    if (ordered == null || ordered.containsAll(answered)) return;
    _stopClocks();
    _rounds.clear();
    _sorts++;
    _refresh();
  }

  /// From "Tất cả": a chip must not dim the others.
  Set<ResultKind> _kinds(List<String> installs, List<String> accounts) => {
    for (final kind in ResultKind.values)
      if (_round(null).visible[kind]!.isNotEmpty ||
          _asksLibrary && _library.hits(kind, chip: false).pending ||
          installs.any(
            (id) =>
                _sources.busy((installId: id, filter: null)) ||
                _sources.filterOf(id, kind) != null,
          ) ||
          accounts.any((uid) => _clouds.mayHave(uid, kind)))
        kind,
  };
}

/// Keyed by the query as sent: trimmed, not empty, not a pasted link.
final everywhereProvider = NotifierProvider.autoDispose
    .family<EverywhereSearch, EverywhereView, String>(EverywhereSearch.new);
