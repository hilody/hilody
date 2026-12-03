import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../media/domain/play_context.dart';
import '../../../media/domain/track_id.dart';
import '../../../media/domain/track_info.dart';
import '../../../media/domain/track_playable.dart';
import '../../../playback/state/listen_recorder_provider.dart';
import '../../../playback/state/playback_providers.dart';
import '../../../playback/state/playback_settings_providers.dart';
import '../../domain/history/history_clear_scope.dart';
import '../../domain/history/history_days.dart';
import '../../domain/history/history_models.dart';
import '../browse/song_list_providers.dart' show trackRowLoaderProvider;
import '../play/play_requests.dart';
import 'history_providers.dart';
import 'history_removal_holder.dart';

final _log = Logger('library.history');

/// Lower bound of a count with none: before any play there can be.
const _epochFloor = -(1 << 52);

/// Everything the History and Most played pages do besides reading.
///
/// A write that fails is logged by type only and reported to the caller
/// (`null` or `false`) so the screen can say so; nothing here shows UI.
final historyActionsProvider = Provider<HistoryActions>(HistoryActions.new);

class HistoryActions {
  /// [random] picks the start of a shuffled play; tests pin it.
  HistoryActions(this._ref, {this._random});

  final Ref _ref;
  final Random? _random;

  HistoryRemovalHolder get _holder => _ref.read(historyRemovalHolderProvider);

  /// Plays [shown] from [tapped] on: each song once, songs that cannot play
  /// left out. False when [tapped] itself cannot play.
  Future<bool> playFrom(
    List<TrackInfo> shown,
    TrackInfo tapped, {
    String? label,
  }) async {
    final queue = playableQueue(shown, tapped);
    if (queue == null) return false;
    return _play(
      [for (final t in queue.tracks) t.id],
      startIndex: queue.startIndex,
      kind: PlayContextKind.history,
      label: label,
    );
  }

  /// Plays the songs of one day, newest play first, each once.
  Future<bool> playDay(HistoryDay day, {bool shuffle = false, String? label}) =>
      _playInfos(
        [for (final p in day.plays) p.track],
        shuffle: shuffle,
        kind: PlayContextKind.history,
        label: label,
      );

  /// Plays every song ever played, last played first, without the ones that
  /// cannot play. False when there is nothing to play or the read failed;
  /// true when a newer play started during the reads and this one dropped.
  Future<bool> playAllHistory({bool shuffle = false, String? label}) async {
    // reuse-ok: play-request: contract site: number in the synchronous part, isNewest right before playTracks
    final request = _ref.read(playRequestsProvider.notifier).begin();
    try {
      final ids = await _ref
          .read(historyStoreProvider)
          .playedTracksNewestFirst();
      final infos = await _ref.read(trackRowLoaderProvider)(ids);
      if (!_ref.read(playRequestsProvider.notifier).isNewest(request)) {
        return true;
      }
      final playable = PlayableQueue(infos).ids;
      if (playable.isEmpty) return false;
      return await _play(
        playable,
        shuffle: shuffle,
        kind: PlayContextKind.history,
        label: label,
        request: request,
      );
    } on Object catch (e) {
      _log.warning('Playing all history failed: ${e.runtimeType}');
      return false;
    }
  }

  /// Plays the Most played [entries] in rank order, songs that cannot play
  /// left out.
  Future<bool> playTop(
    List<TopEntry> entries, {
    bool shuffle = false,
    String? label,
  }) => _playInfos(
    [for (final e in entries) e.track],
    shuffle: shuffle,
    kind: PlayContextKind.mostPlayed,
    label: label,
  );

  Future<bool> _playInfos(
    List<TrackInfo> infos, {
    required bool shuffle,
    required PlayContextKind kind,
    String? label,
  }) {
    final ids = PlayableQueue(infos).ids;
    if (ids.isEmpty) return Future.value(false);
    return _play(ids, shuffle: shuffle, kind: kind, label: label);
  }

  Future<bool> _play(
    List<TrackId> ids, {
    int startIndex = 0,
    bool shuffle = false,
    required PlayContextKind kind,
    String? label,
    int? request,
  }) async {
    // A caller that read before playing passes the number it took at the
    // start; the others take theirs here, in the synchronous step that plays.
    // reuse-ok: play-request: begin only: a newer play supersedes older pending requests; this path plays without its own isNewest check
    if (request == null) _ref.read(playRequestsProvider.notifier).begin();
    try {
      await playIds(
        _ref.read(playbackCommandsProvider),
        ids,
        PlayContext(kind, label: label),
        shuffle: shuffle,
        startIndex: startIndex,
        random: _random,
      );
      return true;
    } on Object catch (e) {
      _log.warning('Playing history failed: ${e.runtimeType}');
      return false;
    }
  }

  /// Removes one play (it can be undone while its toast is open). Returns how
  /// many plays wait for the toast in all (the removals merge), 0 when the
  /// play was gone already, null when the write failed.
  Future<int?> remove(HistoryPlay play) async {
    try {
      final batch = await _ref.read(historyStoreProvider).removePlays([
        play.uid,
      ]);
      if (batch != null) _holder.add(batch);
      return _holder.pendingCount;
    } on Object catch (e) {
      _log.warning('Removing a play failed: ${e.runtimeType}');
      return null;
    }
  }

  /// Registers how to close the toast now showing the pending removals, on
  /// the same holder that took the removal (see [remove]).
  void attachToast(HistoryToastHandle hide) => _holder.attachToast(hide);

  /// The removal toast [hide] closed without Undo: commits the removals.
  /// False when the commit failed, so the screen can show the error toast.
  Future<bool> toastClosed(HistoryToastHandle hide) =>
      _holder.toastClosed(hide);

  /// Brings every pending removal back. False when the write failed.
  Future<bool> undo() async {
    try {
      await _holder.undo();
      return true;
    } on Object {
      return false;
    }
  }

  /// Deletes every play that started on local [day]; see [clear] for the
  /// result.
  Future<int?> deleteDay(DateTime day) {
    final start = localDay(day);
    return _clearRange(
      from: start.millisecondsSinceEpoch,
      to: addDays(start, 1).millisecondsSinceEpoch,
    );
  }

  /// Deletes the plays [scope] covers, all taken from the fixed [now] the
  /// dialog showed its counts for. Returns how many went, null on failure.
  Future<int?> clear(ClearScope scope, DateTime now) {
    final bounds = scope.bounds(now);
    return _clearRange(from: bounds.from, to: bounds.to);
  }

  Future<int?> _clearRange({int? from, int? to}) async {
    // Pending removals first: a tombstoned play outside a live-rows delete
    // would come back with Undo after the clear. A failed commit is logged by
    // the holder and does not stop the clear: its batches are dropped, so
    // nothing can undo them any more.
    await _holder.commit();
    final count = await _ref
        .read(listenRecorderProvider)
        .clearHistory(from: from, to: to);
    if (count == null) _log.warning('Clearing history failed');
    return count;
  }

  /// How many plays each scope would delete at [now], for the dialog.
  Future<Map<ClearScope, int>> counts(DateTime now) async {
    final store = _ref.read(historyStoreProvider);
    final out = <ClearScope, int>{};
    for (final scope in ClearScope.values) {
      final b = scope.bounds(now);
      out[scope] = await store.countPlays(b.from ?? _epochFloor, b.to!);
    }
    return out;
  }

  /// Switches recording of listens back on (the notice on the empty page).
  Future<void> enableRecording() =>
      _ref.read(historyEnabledProvider.notifier).set(true);
}
