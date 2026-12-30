import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/results/chip_cards.dart';
import '../../domain/results/result_kind.dart';
import '../../domain/results/result_order.dart';
import '../../domain/results/search_hit.dart';
import '../../domain/results/search_place.dart';
import '../search/online_search_controller.dart';
import '../search/online_search_state.dart';
import 'everywhere_view.dart';

/// Most source searches under way at once. A small device has 7 plugin slots
/// for ordinary runs, and the link of the song being played must not wait.
const everywhereMaxRuns = 6;

/// One controller of a source: its general search ([filter] null) or the
/// search narrowed by one of its filters.
typedef SourceAsk = ({String installId, String? filter});

/// The sources' searches as places of the search of every place. The asking,
/// paging and retrying stay in [OnlineSearchController]; this only decides
/// when one may start, so that at most [everywhereMaxRuns] run at once.
///
// shortcut: a run a controller restarts by itself (web sign-in, plugin
// update) is not held back; count those too if they ever pile up.
class EverywhereSources {
  EverywhereSources(this._ref, this._query, this._changed);

  final Ref _ref;
  final String _query;
  final void Function() _changed;
  final _open = <SourceAsk, ProviderSubscription<OnlineSearchView>>{};

  /// Next pages and retries waiting for a turn; true = retry.
  final _waiting = <SourceAsk, bool>{};

  NotifierProvider<OnlineSearchController, OnlineSearchView> _provider(
    SourceAsk ask,
  ) => searchProviderFor((installId: ask.installId, query: _query), ask.filter);

  /// The answer as it stands; null before the ask had its turn.
  OnlineSearchView? view(SourceAsk ask) => _open[ask]?.read();

  static bool _loading(OnlineSearchView? v) =>
      v is SearchLoading || v is SearchResults && v.paging is PagingLoading;

  bool busy(SourceAsk ask) =>
      !_open.containsKey(ask) ||
      _waiting.containsKey(ask) ||
      _loading(view(ask));

  bool queued(SourceAsk ask) => _waiting.containsKey(ask);

  void loadMore(SourceAsk ask) => _waiting[ask] = false;

  void retry(SourceAsk ask) => _waiting[ask] = true;

  /// The source's own filter for [kind], known once its general search has
  /// answered.
  String? filterOf(String installId, ResultKind kind) {
    final general = view((installId: installId, filter: null));
    return general is SearchResults ? general.kindFilters[kind] : null;
  }

  /// [settled] unless the general search or the [filter] one failed.
  PlaceStatus status(
    String installId,
    String? filter,
    PlaceState settled, {
    required bool found,
    required bool pages,
  }) {
    final place = PluginPlace(installId);
    final general = (installId: installId, filter: null);
    final first = view(general);
    if (first is SearchFailed && !queued(general)) {
      return PlaceStatus(
        place,
        PlaceState.failed,
        failure: first.failure,
        retryAt: first.retryAt,
        span: first.span,
      );
    }
    final narrowed = (installId: installId, filter: filter);
    final answer = view(narrowed);
    // The filter alone failed: what was seen stays, so the failure goes under
    // the list, not with the sources that did not answer.
    if (answer is SearchFailed && !queued(narrowed)) {
      return PlaceStatus(
        place,
        settled == PlaceState.running ? settled : PlaceState.done,
        pageFailure: answer.failure,
        retryAt: answer.retryAt,
        span: answer.span,
      );
    }
    final paging = pages && answer is SearchResults ? answer.paging : null;
    return PlaceStatus(
      place,
      settled,
      // Answered, so what is still awaited is a next page.
      nothingYet:
          settled == PlaceState.running && !found && answer is SearchResults,
      pageFailure: paging is PagingFailed ? paging.failure : null,
      retryAt: paging is PagingFailed ? paging.retryAt : null,
      span: paging is PagingFailed ? paging.span : null,
    );
  }

  /// Starts what may start: first the [wanted] asks not yet open, then the
  /// waiting pages and retries. A run of a source no longer [searched] is
  /// cancelled and frees its turn; what was answered stays.
  void pump(Iterable<SourceAsk> wanted, {required Set<String> searched}) {
    _waiting.removeWhere((ask, _) => !searched.contains(ask.installId));
    _open.removeWhere((ask, sub) {
      if (searched.contains(ask.installId) || !_loading(sub.read())) {
        return false;
      }
      sub.close();
      return true;
    });
    var running = _open.values.where((s) => _loading(s.read())).length;
    for (final ask in wanted) {
      if (_open.containsKey(ask)) continue;
      if (running >= everywhereMaxRuns) break;
      final sub = _open[ask] = _ref.listen(
        _provider(ask),
        (_, _) => _changed(),
      );
      // A kept answer sends no event, and its filters are not asked yet.
      _loading(sub.read()) ? running++ : _changed();
    }
    for (final ask in _waiting.keys.toList()) {
      if (running >= everywhereMaxRuns) break;
      final retry = _waiting.remove(ask)!;
      final controller = _ref.read(_provider(ask).notifier);
      retry ? controller.retry() : controller.loadMore();
      if (_loading(view(ask))) running++;
    }
  }

  /// Drops the searches of sources that can no longer play.
  void keepOnly(Set<String> installIds) {
    _waiting.removeWhere((ask, _) => !installIds.contains(ask.installId));
    _open.removeWhere((ask, sub) {
      if (installIds.contains(ask.installId)) return false;
      sub.close();
      return true;
    });
  }

  /// [chip]: the cards of the source's own filter follow the ones of its
  /// general search.
  PlaceHits hits(String installId, ResultKind kind, {required bool chip}) {
    final general = (installId: installId, filter: null);
    final seen = view(general);
    final filter = chip ? filterOf(installId, kind) : null;
    final asked = filter == null
        ? null
        : view((installId: installId, filter: filter));
    return (
      hits: [
        for (final card in chipCards(
          kind,
          seen is SearchResults ? seen.sections : const [],
          asked is SearchResults ? asked.sections : const [],
        ))
          SourceCardHit(installId, card),
      ],
      pending:
          busy(general) ||
          filter != null && busy((installId: installId, filter: filter)),
    );
  }
}
