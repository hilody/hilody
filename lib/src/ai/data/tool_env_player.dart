import '../../library/domain/search/ai_source_filter.dart';
import '../../lyrics/domain/lyrics_status.dart';
import '../../media/domain/track_id.dart';
import '../../playback/domain/now_playing.dart';
import '../../playback/domain/playback_views.dart';
import '../domain/tools/tool_env.dart';

/// [PlaybackPort] over readers of the player's state. The readers hide
/// whether the state comes from a provider or a controller.
class PlaybackPortImpl implements PlaybackPort {
  PlaybackPortImpl({
    required this.readNowPlaying,
    required this.readPosition,
    required this.readQueue,
    this.aiFilter = const NoAiSourceFilter(),
  });

  final AiSourceFilter aiFilter;

  final Future<NowPlaying> Function() readNowPlaying;
  final Future<PlaybackPosition> Function() readPosition;
  final Future<QueueView> Function() readQueue;

  @override
  Future<NowPlayingSnapshot> nowPlaying() async {
    final now = await readNowPlaying();
    if (!now.hasTrack) return NowPlayingSnapshot.none;
    final position = await readPosition();
    final id = now.trackId?.value;
    // The position belongs to the loaded entry; a stale one counts as 0. So
    // does one of a song kept from the AI: its length is its data too.
    final fresh =
        position.entryId == now.entryId &&
        (id == null || (await aiFilter.blockedOf([id])).isEmpty);
    // The place and the length count the queue as [queue] tells it.
    var index = now.index;
    var length = now.length;
    if (await aiFilter.anyBlocked()) {
      final kept = await _keptFromAi(await readQueue());
      length -= kept.length;
      if (index != null) {
        final at = index;
        index -= kept.where((i) => i < at).length;
      }
    }
    return NowPlayingSnapshot(
      trackId: now.trackId?.value,
      playing: now.playing,
      index: index,
      length: length,
      positionMs: fresh ? position.position.inMilliseconds : 0,
      durationMs: fresh ? position.duration?.inMilliseconds : null,
    );
  }

  @override
  Future<QueueSnapshot> queue() async {
    final view = await readQueue();
    // Entries of a source kept from the AI are not told, not even as a count.
    // The others keep their entry ids, so the write tools hit the same ones.
    final kept = await _keptFromAi(view);
    final current = view.current;
    return QueueSnapshot(
      items: [
        for (final (at, i) in view.items.indexed)
          if (!kept.contains(at))
            QueueEntryRef(entryId: i.entryId, trackId: i.trackId.value),
      ],
      current: current == null || kept.contains(current)
          ? null
          : current - kept.where((i) => i < current).length,
    );
  }

  /// The places in [view] of the entries kept from the AI.
  Future<Set<int>> _keptFromAi(QueueView view) async {
    final blocked = await aiFilter.blockedOf([
      for (final i in view.items) i.trackId.value,
    ]);
    return {
      for (final (at, i) in view.items.indexed)
        if (blocked.contains(i.trackId.value)) at,
    };
  }
}

/// [LyricsPort] over a reader that returns what is stored or local for a
/// track and never starts an online lookup.
class LyricsPortImpl implements LyricsPort {
  LyricsPortImpl(this._read);

  final Future<TrackLyrics> Function(TrackId id) _read;

  @override
  Future<LyricsRead> read(int trackId) async {
    final state = await _read(TrackId(trackId));
    return switch (state) {
      LyricsShown(:final lyrics) => LyricsFound(
        lines: [for (final l in lyrics.lines) l.text],
        synced: lyrics.synced,
      ),
      LyricsLoading() || LyricsSearching() => const LyricsAbsent(
        'lyrics are still being read, try again in a moment',
      ),
      LyricsOff() => const LyricsAbsent('lyrics are turned off for this song'),
      LyricsInstrumental() => const LyricsAbsent('this song is instrumental'),
      _ => const LyricsAbsent('no lyrics available for this song'),
    };
  }
}
