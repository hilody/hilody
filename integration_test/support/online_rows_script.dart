import 'dart:async';

import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/online/domain/contract/online_card.dart';
import 'package:kanaru/src/online/state/actions/online_favorite.dart';
import 'package:kanaru/src/online/state/search/online_play.dart';
import 'package:kanaru/src/playback/domain/now_playing.dart';
import 'package:kanaru/src/plugins/domain/run/run_outcome.dart';

import '../../test/lyrics/support/fake_plugin_runner.dart';
import '../../test/online/ui/online_ui_support.dart' show sourceId;
import 'online_rows_data.dart';
import 'online_rows_pages_data.dart';

const _latency = Duration(milliseconds: 60);

Future<RunOutcome> _after(RunOutcome o) =>
    Future<RunOutcome>.delayed(_latency, () => o);

/// The scripted plugin of the online rows self-check. While [gate] is set,
/// the album, playlist and artist pages wait for it (the skeleton stays);
/// the answer is read when the page asks, so set it before the page opens.
class RowsScript {
  RowsScript() {
    runner
      ..on(sourceId, 'home', (_, _) => _after(RunOk(rowsHomeJson)))
      ..on(sourceId, 'tab1', (_, _) => _after(RunOk(rowsShelvesJson)))
      ..on(sourceId, 'tab2', (_, _) => _after(RunOk(rowsRankedMixedJson)))
      ..on(sourceId, 'tab3', (_, _) => _after(RunOk(rowsRankedJson)))
      ..on(sourceId, 'album', (_, _) => _page(rowsAlbumJson))
      ..on(sourceId, 'playlist', (_, _) => _page(rowsPlaylistJson))
      ..on(sourceId, 'artist', (_, _) => _page(rowsArtistJson));
  }

  final runner = FakePluginRunner();

  /// Holds every detail page until it completes; null answers at once.
  Completer<void>? gate;

  Future<RunOutcome> _page(String json) async {
    await gate?.future;
    return _after(RunOk(json));
  }

  int runs(String script) => runner.callsOf(sourceId, script);
}

/// A player that plays nothing: it records what a page asks to play and
/// publishes the tapped card as the current track, playing or paused, so the
/// rows show the playing and the paused look and the song never ends.
class RowsPlayer implements OnlinePlayAction {
  final calls = <({List<OnlineCard> cards, int tapped})>[];
  final _changes = StreamController<NowPlaying>.broadcast();
  NowPlaying? _last;

  /// The player's state: the last one first (a row that starts listening
  /// after the tap still sees it), then every change.
  Stream<NowPlaying> get nowPlaying async* {
    final last = _last;
    if (last != null) yield last;
    yield* _changes.stream;
  }

  /// Pauses or resumes the track that was started last.
  void setPlaying(bool playing) {
    final last = _last;
    if (last == null) throw StateError('nothing was started to pause');
    _publish(
      NowPlaying(
        entryId: last.entryId,
        trackId: last.trackId,
        playing: playing,
        index: last.index,
        length: last.length,
      ),
    );
  }

  /// Nothing is loaded any more.
  void stop() => _publish(NowPlaying.none);

  void _publish(NowPlaying now) {
    _last = now;
    _changes.add(now);
  }

  Future<void> close() => _changes.close();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  Future<OnlinePlayResult> playFrom(
    String installId,
    String sourceName,
    List<OnlineCard> cards,
    int tapped, {
    bool shuffle = false,
    OnlinePlayPage? page,
    void Function(Map<String, TrackId> idsByCard)? onUpserted,
  }) async {
    calls.add((cards: cards, tapped: tapped));
    final id = TrackId(700 + calls.length);
    onUpserted?.call({cards[tapped].id: id});
    _publish(
      NowPlaying(
        entryId: calls.length,
        trackId: id,
        playing: true,
        index: tapped,
        length: cards.length,
      ),
    );
    return OnlinePlayResult.played;
  }
}

/// The favourites of the source: a press really flips the id, and the stream
/// the heart buttons read answers with the new set.
class RowsFavourites implements OnlineFavoriteAction {
  final _ids = <String>{};
  final _changes = StreamController<Set<String>>.broadcast();

  Stream<Set<String>> get stream async* {
    yield {..._ids};
    yield* _changes.stream;
  }

  bool has(String id) => _ids.contains(id);

  @override
  Future<void> set(
    String installId,
    OnlineCard card, {
    required bool favorite,
  }) async {
    if (favorite) {
      _ids.add(card.id);
    } else {
      _ids.remove(card.id);
    }
    _changes.add({..._ids});
  }

  Future<void> close() => _changes.close();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
