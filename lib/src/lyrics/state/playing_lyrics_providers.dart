import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../media/domain/track_id.dart';
import '../../playback/domain/playback_loading.dart';
import '../../playback/domain/playback_views.dart';
import '../../playback/state/playback_position_provider.dart';
import '../../playback/state/playback_providers.dart';
import '../../playback/state/player_ready.dart';
import '../domain/lyrics.dart';
import '../domain/lyrics_status.dart';
import '../domain/position_report.dart';
import 'track_lyrics_providers.dart';

/// The lyrics of the loaded queue entry, with the entry they belong to so a
/// consumer never pairs another entry's position with these lines.
class PlayingLyrics {
  const PlayingLyrics({this.entryId, this.trackId, required this.lyrics});

  /// Nothing loaded.
  static const none = PlayingLyrics(lyrics: LyricsNone());

  final int? entryId;
  final TrackId? trackId;
  final TrackLyrics lyrics;

  @override
  bool operator ==(Object other) =>
      other is PlayingLyrics &&
      other.entryId == entryId &&
      other.trackId == trackId &&
      other.lyrics == lyrics;

  @override
  int get hashCode => Object.hash(entryId, trackId, lyrics);
}

/// The lyrics of the loaded entry. Loading right after an entry change until
/// the new track's read lands (never the previous track's lines). Before the
/// player exists nothing is read.
final playingLyricsProvider = Provider<PlayingLyrics>((ref) {
  if (!ref.watch(playerCreatedProvider)) return PlayingLyrics.none;
  final (entryId, trackId) = ref.watch(
    nowPlayingProvider.select((n) => (n.value?.entryId, n.value?.trackId)),
  );
  if (entryId == null || trackId == null) return PlayingLyrics.none;
  return PlayingLyrics(
    entryId: entryId,
    trackId: trackId,
    lyrics: ref.watch(trackLyricsProvider(trackId)),
  );
}, isAutoDispose: true);

/// Index of the line being sung, `-1` for none. The position is watched only
/// for shown synced lyrics, and only a change of the index notifies (not every
/// tick). A position that belongs to another entry is `-1`.
final playingLyricsLineProvider = Provider<int>(
  (ref) => ref.watch(_timedLineProvider),
  isAutoDispose: true,
);

final _timedLineProvider = NotifierProvider<_TimedLine, int>(
  _TimedLine.new,
  isAutoDispose: true,
);

/// Takes the line of each position report, and between two reports sets one
/// timer for the time of the next line, so a line changes when it starts and
/// not at the report after. It runs on by the rules of `position_report.dart`.
class _TimedLine extends Notifier<int> {
  late Lyrics _lyrics;
  int? _entryId;
  Timer? _timer;

  /// The position of the last report, moved on at a change of speed.
  late Duration _at;

  /// Real time since [_at] was so; faked with the timers in widget tests.
  late Stopwatch _since;

  Duration? _reported;

  late double _speed;
  late bool _playing;
  late bool _loading;
  late bool _held;
  late int _line;

  @override
  int build() {
    // Not the whole state: a change of `searching` alone must not time the
    // line again from the last report.
    final (entryId, lyrics) = ref.watch(
      playingLyricsProvider.select((p) {
        final shown = p.lyrics;
        return (p.entryId, shown is LyricsShown ? shown.lyrics : null);
      }),
    );
    if (lyrics == null || !lyrics.synced) return -1;
    _lyrics = lyrics;
    _entryId = entryId;
    _reported = null;
    _held = false;
    _line = -1;
    _at = Duration.zero;
    _since = clock.stopwatch()..start();
    ref.onDispose(_stop);

    _playing = ref.read(isPlayingProvider);
    ref.listen(isPlayingProvider, (before, playing) {
      _playing = playing;
      if (before == false && playing) _held = true;
      _arm();
    });
    bool waits(AsyncValue<PlaybackLoading> l) =>
        (l.value?.kind ?? LoadingKind.none) != LoadingKind.none;
    _loading = waits(ref.read(playbackLoadingProvider));
    ref.listen(playbackLoadingProvider.select(waits), (before, loading) {
      _loading = loading;
      if (before == true && !loading) _held = true;
      _arm();
    });
    _speed = ref.read(activeSpeedProvider);
    ref.listen(activeSpeedProvider, (_, speed) {
      // What ran so far ran at the old speed.
      if (_runs) _moveTo(_now);
      _speed = speed;
      _arm();
    });
    ref.listen(playbackPositionProvider, (_, next) => _onReport(next.value));
    _onReport(ref.read(playbackPositionProvider).value, first: true);
    return _line;
  }

  bool get _runs => _reported != null && _playing && !_loading && !_held;

  /// Where the running song is, at most [longestAhead] past the last report.
  Duration get _now {
    final at = _at + _since.elapsed * _speed;
    final limit = _reported! + longestAhead;
    return at < limit ? at : limit;
  }

  void _moveTo(Duration at) {
    _at = at;
    _since.reset();
  }

  void _onReport(PlaybackPosition? report, {bool first = false}) {
    if (report == null || report.entryId != _entryId) {
      _stop();
      _reported = null;
      _show(-1, first: first);
      return;
    }
    final at = report.position;
    final before = _reported;
    // The same position published again keeps it running on.
    if (at == before) return;
    var line = _lyrics.lineAt(at);
    if (before != null && _playing && !_loading) {
      // A position behind the last report is a seek back, however short.
      _held =
          at < before ||
          reportStands(
            held: _held,
            running: true,
            before: before,
            at: at,
            // [_at] stands still while [_held].
            shown: _held ? _at : _now,
          );
      // A late report a little behind keeps the line, not the lead.
      if (at >= before &&
          line < _line &&
          _lyrics.lines[_line].time - at <= positionJump) {
        line = _line;
      }
    }
    _reported = at;
    _moveTo(at);
    _show(line, first: first);
    _arm();
  }

  void _show(int line, {bool first = false}) {
    _line = line;
    if (!first) state = line;
  }

  /// One timer for the next line, if the song gets there before the next
  /// report is [longestAhead] overdue.
  void _arm() {
    _stop();
    final next = _line + 1;
    if (!_runs || next >= _lyrics.lines.length) return;
    final time = _lyrics.lines[next].time;
    if (time > _reported! + longestAhead) return;
    _timer = Timer((time - _now) * (1 / _speed), () {
      _timer = null;
      _show(_lyrics.lineAt(time));
      _arm();
    });
  }

  void _stop() {
    _timer?.cancel();
    _timer = null;
  }
}
