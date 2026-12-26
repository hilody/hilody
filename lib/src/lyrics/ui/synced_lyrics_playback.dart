import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../playback/state/playback_position_provider.dart';
import '../../playback/state/playback_providers.dart';
import '../domain/lyrics.dart';
import '../state/playing_lyrics_providers.dart';
import 'lyric_clock.dart';
import 'synced_lyrics_scroll.dart';

final _log = Logger('lyrics_view');

/// What a synced view follows instead of the player: the made-up song of a
/// preview.
class LyricsSample {
  const LyricsSample({
    required this.line,
    required this.position,
    required this.seek,
    this.length,
    this.translation,
    this.playing,
    this.speaker,
    this.endCorner = 0,
  });

  final ValueListenable<int> line;
  final ValueListenable<Duration> position;

  /// How long the made-up song is.
  final Duration? length;

  /// Whether the made-up song runs; null reads as paused.
  final ValueListenable<bool>? playing;

  /// Who sings it, for a style that names the singer.
  final String? speaker;

  /// Width of the top end corner the host draws its own button in.
  final double endCorner;

  /// A line was pressed.
  final void Function(int index) seek;

  /// The translation under line [index]; null shows none.
  final String Function(int index)? translation;
}

/// Connects a synced lyrics view to playback: tracks the active line index,
/// re-anchors when line heights change, and seeks when the user taps a line.
mixin SyncedLyricsPlayback<T extends ConsumerStatefulWidget>
    on ConsumerState<T>, SyncedLyricsScroll<T> {
  /// The current line, shared by every built line.
  final ValueNotifier<int> activeLine = ValueNotifier(-1);

  bool _reanchoring = false;

  /// Whether the file of the song is open: a line press seeks only then.
  /// Kept by a listener (no rebuild); true until the player says otherwise.
  bool _seekable = true;

  /// Line presses so far: only the last one says which line is sung.
  int _presses = 0;

  /// Followed instead of the player, which is then not read at all; fixed for
  /// the life of the view.
  LyricsSample? get sample => null;

  void _followSample() => onLineChanged(sample!.line.value);

  /// The lyrics currently shown by this view.
  Lyrics get currentLyrics;

  /// The clock words are swept and the train is run by; null when nothing is.
  LyricClock? get lyricClock;

  /// Nobody sees the view: it does not scroll, and is put on its line, without
  /// a glide, once uncovered.
  bool get covered => false;

  /// Initializes playback index tracking and seekability observation.
  void initPlayback() {
    if (sample case final sample?) {
      setActiveIndex(sample.line.value);
      sample.line.addListener(_followSample);
      return;
    }
    setActiveIndex(ref.read(playingLyricsLineProvider));
    ref.listenManual<bool>(
      playbackPositionProvider.select((p) => p.value?.seekable ?? true),
      (_, seekable) => _seekable = seekable,
      fireImmediately: true,
    );
  }

  /// Disposes playback notifiers; call from `dispose`.
  void disposePlayback() {
    sample?.line.removeListener(_followSample);
    activeLine.dispose();
  }

  /// Content under or above lines changed height: measured extents of off-screen
  /// lines are stale and the active line may have drifted off the anchor.
  /// Runs at most once per frame without animation.
  void reanchor() {
    if (_reanchoring) return;
    _reanchoring = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _reanchoring = false;
      if (!mounted) return;
      if (listController.isAttached) listController.invalidateAllExtents();
      revealAfterLayout();
    });
  }

  /// Lines the view draws before the first of the lyrics.
  int get linesBefore => 0;

  /// Updates the active line index for both scroll anchoring and line widgets.
  void setActiveIndex(int index) {
    if (index >= lineCount) index = lineCount - 1;
    lineIndex = index;
    activeLine.value = index;
  }

  /// Handles playback advancing to [index]: updates highlight and scrolls when
  /// auto-scroll is not paused by the user.
  void onLineChanged(int index) {
    if (index + linesBefore == lineIndex) return;
    setActiveIndex(index);
    if (paused) {
      updateDirection();
    } else if (!covered) {
      reveal(animate: true);
    }
  }

  /// Seeks playback to [index] when the current track is seekable.
  void seekToLine(int index) {
    if (sample case final sample?) {
      setActiveIndex(index);
      backToLine();
      sample.seek(index);
      return;
    }
    // The file is not open: a seek has nothing to act on, and marking the
    // line first would leave it marked while the song stays where it is.
    if (!_seekable) return;
    final press = ++_presses;
    final time = currentLyrics.lines[index].time;
    // Before the line changes: the clock still has the old place, which would
    // show the pressed line as sung until the seek is done.
    final release = lyricClock?.hold(time);
    // Pressing a line gives the view back to the song at once; the seek
    // lands a moment later and the provider then agrees.
    setActiveIndex(index);
    backToLine();
    // The song did not move: highlight the line it is really on.
    void stayed() {
      release?.call(moved: false);
      if (!mounted || press != _presses) return;
      setActiveIndex(ref.read(playingLyricsLineProvider));
    }

    unawaited(
      ref
          .read(playerControllerProvider)
          .seek(time)
          .then(
            // A file that started opening meanwhile takes no seek.
            (_) => _seekable ? release?.call(moved: true) : stayed(),
            onError: (Object error, StackTrace stack) {
              _log.warning('seek from a lyric line failed', error, stack);
              stayed();
            },
          ),
    );
  }
}
