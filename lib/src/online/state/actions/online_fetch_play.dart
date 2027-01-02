import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../library/state/play/play_requests.dart';
import '../../../plugins/data/run/run_cancel.dart';
import '../../data/run/online_browse_client.dart';
import '../../domain/contract/online_card.dart';
import '../../domain/contract/online_detail.dart';
import '../../domain/contract/source_scripts.dart';
import '../../domain/failure/online_failure.dart';
import '../detail/detail_call.dart';
import '../detail/detail_queue.dart' show sectionTracksAfterRows;
import '../online_browse_providers.dart';
import '../search/online_play.dart';

final _log = Logger('online.fetch_play');

/// The track cards of the first answer's own `tracks` rows, the ones paging
/// continues; a repeated id counts once, the first wins.
List<OnlineCard> detailRowCards(OnlineDetail detail) {
  final seen = <String>{};
  return [
    for (final c in detail.tracks)
      if (c.kind == OnlineCardKind.track && seen.add(c.id)) c,
  ];
}

/// The track cards that come after the `tracks` rows when the page is played
/// or saved: an artist's `list` and `top` sections (shelves hold other things)
/// minus ids already in the rows; empty for an album or playlist. This is the
/// order the artist page uses ([detailRowCards], then these); the rule is
/// [sectionTracksAfterRows], the page's too.
List<OnlineCard> detailTailCards(OnlineCardKind kind, OnlineDetail detail) =>
    sectionTracksAfterRows(kind, detailRowCards(detail), detail.sections);

/// The track cards a play of an album, playlist or artist page queues, from
/// the first page of its answer only: [detailRowCards], then
/// [detailTailCards].
List<OnlineCard> detailPlayCards(OnlineCardKind kind, OnlineDetail detail) => [
  ...detailRowCards(detail),
  ...detailTailCards(kind, detail),
];

/// Loads the playable cards of an album, playlist or artist card with one run
/// of the plugin's `music.album` / `music.playlist` / `music.artist` script.
class OnlineCardLoader {
  OnlineCardLoader(this._client, this._scripts);

  final OnlineBrowseClient _client;
  final SourceScripts Function(String installId) _scripts;

  /// [OnlineAbandoned] when [cancel] fired; [OnlineFailed] for a failed run,
  /// an install whose scripts are not ready, or an id the plugin contract
  /// refuses. An answer with no track is [OnlineOk] with an empty list.
  Future<OnlineResult<List<OnlineCard>>> load(
    String installId,
    OnlineCardKind kind,
    String id, {
    required RunCancel cancel,
  }) async {
    final scripts = _scripts(installId);
    if (scripts is! SourceReady) {
      return const OnlineFailed(OnlineFailure(OnlineFailureKind.internal));
    }
    final OnlineResult<DetailRead> result;
    try {
      result = await detailRun(
        _client,
        scripts.scripts,
        kind,
        id,
        cancel: cancel,
      );
    } on ArgumentError {
      // A bad id is refused before any run starts.
      return const OnlineFailed(OnlineFailure(OnlineFailureKind.internal));
    }
    return switch (result) {
      OnlineOk(:final value) => OnlineOk(detailPlayCards(kind, value.detail)),
      OnlineFailed(:final failure) => OnlineFailed(failure),
      OnlineAbandoned() => const OnlineAbandoned(),
    };
  }
}

/// Plays an album, playlist or artist card: fetches its tracks, then plays.
class OnlineFetchPlay {
  OnlineFetchPlay({
    required this.loader,
    required this.requests,
    required this.action,
    Random? random,
  }) : _random = random ?? Random();

  final OnlineCardLoader loader;
  final PlayRequests requests;
  final OnlinePlayAction action;
  final Random _random;

  /// Takes its request number when called (before the first await), runs one
  /// fetch and plays the result unless a newer play started meanwhile; then
  /// it plays nothing and answers [OnlinePlayResult.superseded]. A failed or
  /// empty fetch answers [OnlinePlayResult.failed]. [shuffle] starts from a
  /// random track. [title] is the card's title: the queue is named after it.
  /// [playList] takes the fetched cards instead, for a source whose songs have
  /// no rows of their own.
  Future<OnlinePlayResult> play(
    String installId,
    String sourceName,
    OnlineCardKind kind,
    String id, {
    required RunCancel cancel,
    required String title,
    bool shuffle = false,
    Future<OnlinePlayResult> Function(List<OnlineCard> cards)? playList,
  }) async {
    // reuse-ok: play-request: fetch-then-play, number taken on press, isNewest right before playFrom
    final request = requests.begin();
    final OnlineResult<List<OnlineCard>> loaded;
    try {
      loaded = await loader.load(installId, kind, id, cancel: cancel);
    } on Object catch (e) {
      _log.warning('card fetch crashed: ${e.runtimeType}');
      return requests.isNewest(request)
          ? OnlinePlayResult.failed
          : OnlinePlayResult.superseded;
    }
    if (!requests.isNewest(request)) return OnlinePlayResult.superseded;
    switch (loaded) {
      case OnlineAbandoned():
        return OnlinePlayResult.superseded;
      case OnlineFailed():
        return OnlinePlayResult.failed;
      case OnlineOk(:final value):
        if (value.isEmpty) return OnlinePlayResult.failed;
        if (playList != null) return playList(value);
        return action.playFrom(
          installId,
          sourceName,
          value,
          shuffle ? _random.nextInt(value.length) : null,
          shuffle: shuffle,
          page: (kind: kind, title: title),
          cancelled: () => cancel.isCancelled,
        );
    }
  }
}

final onlineCardLoaderProvider = Provider<OnlineCardLoader>(
  (ref) => OnlineCardLoader(
    ref.watch(onlineBrowseClientProvider),
    (installId) => ref.read(onlineSourceScriptsProvider(installId)),
  ),
);

final onlineFetchPlayProvider = Provider<OnlineFetchPlay>(
  (ref) => OnlineFetchPlay(
    loader: ref.watch(onlineCardLoaderProvider),
    requests: ref.read(playRequestsProvider.notifier),
    action: ref.watch(onlinePlayActionProvider),
  ),
);
