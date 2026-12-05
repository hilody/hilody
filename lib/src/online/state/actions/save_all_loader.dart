import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';

import '../../../plugins/data/run/run_cancel.dart';
import '../../data/run/online_browse_client.dart';
import '../../domain/contract/declared_scripts.dart';
import '../../domain/contract/online_card.dart';
import '../../domain/contract/online_detail.dart';
import '../../domain/failure/online_failure.dart';
import '../../domain/paging/card_page_merge.dart';
import '../detail/detail_key.dart';
import 'save_load_state.dart';

export 'save_load_state.dart';

final _log = Logger('online.save_all');

/// Reads the following pages of an album or artist page into one list, up to
/// the paging caps, so it can be saved as a playlist in one step. It writes
/// nothing itself.
///
/// [cards] and [next] are what the page held when the user asked (tracks
/// only); [retry] starts again from that snapshot. [isCurrent] says whether
/// the plugin install the page belongs to is still the same one (not
/// removed, updated or locked): checked after every await.
class SaveAllLoader {
  SaveAllLoader({
    required this.client,
    required this.scripts,
    required this.key,
    required List<OnlineCard> cards,
    required this.next,
    this.seenNext = const {},
    this.pages = 1,
    required this.isCurrent,
  }) : _seed = List.unmodifiable(cards),
       state = ValueNotifier(SaveLoading(cards.length));

  final OnlineBrowseClient client;
  final DeclaredScripts scripts;
  final DetailKey key;
  final String? next;
  final Set<String> seenNext;
  final int pages;
  final bool Function() isCurrent;
  final List<OnlineCard> _seed;

  /// Progress and outcome; listeners see every change.
  final ValueNotifier<SaveLoad> state;

  RunCancel? _run;
  int _gen = 0;
  bool _cancelled = false;
  bool _disposed = false;

  /// True once [cancel] ran: the save must write nothing.
  bool get cancelled => _cancelled;

  /// Loads every page; completes when the state is final or the load was
  /// cancelled. Starting again drops a load in flight.
  Future<void> start() async {
    if (_cancelled || _disposed) return;
    final gen = ++_gen;
    _run?.cancel();
    final run = _run = RunCancel();
    var cards = _seed.toList();
    var token = next;
    var seen = seenNext;
    var count = pages;
    _set(gen, SaveLoading(cards.length));
    while (token != null) {
      if (!isCurrent()) return _gone(gen, cards.length);
      final OnlineResult<DetailRead> result;
      try {
        result = await Future.sync(() => _page(token!, run));
      } on Object catch (e) {
        // The type only: a message may hold the id.
        _log.warning('page failed: ${e.runtimeType}');
        return _set(
          gen,
          SaveFailed(
            const OnlineFailure(OnlineFailureKind.internal),
            cards.length,
          ),
        );
      }
      if (gen != _gen) return;
      if (!isCurrent()) return _gone(gen, cards.length);
      switch (result) {
        case OnlineAbandoned():
          return;
        case OnlineFailed(:final failure):
          return _set(gen, SaveFailed(failure, _shown(cards)));
        case OnlineOk(:final value):
          final merged = mergeCardPage(
            loaded: cards,
            seenNext: seen,
            pages: count,
            page: [
              for (final c in value.detail.tracks)
                if (c.kind == OnlineCardKind.track) c,
            ],
            pageNext: value.detail.next,
          );
          cards = merged.cards;
          token = merged.next;
          seen = merged.seenNext;
          count = merged.pages;
          _set(gen, SaveLoading(_shown(cards)));
      }
    }
    _set(
      gen,
      SaveDone(
        cards.take(maxPagedRows).toList(),
        truncated: cards.length > maxPagedRows,
      ),
    );
  }

  /// Starts again from the snapshot after a failure.
  Future<void> retry() => start();

  /// Ends the load for good: the run in flight is cancelled and the save
  /// writes nothing.
  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    _gen++;
    _run?.cancel();
    _run = null;
    _publish(const SaveCancelled());
  }

  /// Like [cancel] without a state change; the notifier is released.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _gen++;
    _run?.cancel();
    _run = null;
    state.dispose();
  }

  /// The install went away or changed under the load.
  void markGone() {
    if (_cancelled || _disposed || state.value is SaveDone) return;
    _gen++;
    _run?.cancel();
    _run = null;
    _publish(
      SaveFailed(
        const OnlineFailure(OnlineFailureKind.pluginMissing),
        _shownCount,
      ),
    );
  }

  int get _shownCount {
    final s = state.value;
    return switch (s) {
      SaveLoading(:final count) => count,
      SaveFailed(:final count) => count,
      _ => 0,
    };
  }

  int _shown(List<OnlineCard> cards) =>
      cards.length > maxPagedRows ? maxPagedRows : cards.length;

  void _gone(int gen, int count) => _set(
    gen,
    SaveFailed(const OnlineFailure(OnlineFailureKind.pluginMissing), count),
  );

  void _set(int gen, SaveLoad value) {
    if (gen != _gen) return;
    _publish(value);
  }

  void _publish(SaveLoad value) {
    if (_disposed) return;
    state.value = value;
  }

  Future<OnlineResult<DetailRead>> _page(String token, RunCancel run) =>
      switch (key.kind) {
        OnlineCardKind.album => client.album(
          scripts,
          key.id,
          next: token,
          cancel: run,
        ),
        OnlineCardKind.artist => client.artist(
          scripts,
          key.id,
          next: token,
          cancel: run,
        ),
        _ => throw ArgumentError('no detail page for ${key.kind.name}'),
      };
}
