import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:logging/logging.dart';

import '../../domain/media_controls.dart';
import 'android_audio_session_port.dart';
import 'android_media_handler.dart';

final _log = Logger('android.media_controls');

/// [MediaControls] on Android and iOS: a media notification and lock screen through
/// `audio_service`, and audio focus through `audio_session`.
///
/// The handler exists from launch (the session must be initialised once per
/// process); until the player has played, [update] keeps the session idle so
/// there is no notification.
///
/// Audio focus: [activate] runs before every transition to playing. A focus
/// loss that asks for a pause pauses the player at once (no fade-out) and, when
/// the player was playing, remembers it, so a call that ends hands the music
/// back; a pause the user made before or during the interruption is never
/// undone. Unplugging headphones pauses at once too.
class AndroidMediaControls implements MediaControls {
  AndroidMediaControls(
    this._handler,
    this._session, {
    this.stillClockWhileLoading = false,
  }) {
    _subs.add(_session.interruptions.listen(_onInterruption));
    _subs.add(
      _session.becomingNoisy.listen((_) {
        _resumeAfterInterruption = false;
        _resumeEligible = false;
        _post(const Pause(immediate: true));
      }),
    );
  }

  final AndroidMediaHandler _handler;
  final AudioSessionPort _session;

  /// While the state says `loading`, publish speed 0 (Android: the session
  /// stays "playing" so the button stays Pause, and the clock stands still).
  /// Off on iOS: rate 0 would turn the button into Play.
  final bool stillClockWhileLoading;
  final _subs = <StreamSubscription<Object?>>[];

  MediaControlsItem? _item;
  MediaControlsState? _state;
  Duration _position = Duration.zero;

  /// Whether playback is currently eligible to resume after a pause-type
  /// interruption. Updated synchronously by [updatePlaying] and
  /// `becomingNoisy` so a user pause or unplug right before an interruption
  /// never waits on the coalesced [update] window.
  bool _resumeEligible = false;

  /// An interruption paused playback that was running.
  bool _resumeAfterInterruption = false;

  @override
  Stream<MediaCommand> get commands => _handler.commandBuffer.stream;

  @override
  Future<void> start() async {}

  void _post(MediaCommand command) => _handler.commandBuffer.add(command);

  void _onInterruption(AudioInterruptionEvent event) {
    if (event.begin) {
      // A duck lowers the volume for a moment; the system does it for us.
      if (event.type == AudioInterruptionType.duck) return;
      // Posted whenever something has played, not only while `_wasPlaying`
      // says so: that flag lags the player by up to 150 ms, and a fading
      // pause must still be cut short. It only decides about resuming.
      if (_state?.started ?? false) _post(const Pause(immediate: true));
      if (_resumeEligible) _resumeAfterInterruption = true;
    } else {
      final resume =
          _resumeAfterInterruption && event.type == AudioInterruptionType.pause;
      _resumeAfterInterruption = false;
      if (resume) _post(const Play());
    }
  }

  @override
  Future<void> update(MediaControlsItem? item, MediaControlsState state) async {
    // Only a genuine transition to playing in published state restores resume
    // eligibility (and ends any wait from an older interruption). A metadata
    // refresh while already published as playing must not undo a newer
    // synchronous pause or unplug.
    final prevPublishedPlaying = _state?.playing ?? false;
    if (state.playing && !prevPublishedPlaying) {
      _resumeAfterInterruption = false;
      _resumeEligible = true;
    } else if (!state.playing) {
      _resumeEligible = false;
    }
    final itemChanged = item != _item;
    final stateChanged = state != _state;
    _item = item;
    _state = state;
    _position = state.position;
    if (itemChanged) {
      _handler.mediaItem.add(item == null ? null : _mediaItem(item));
    }
    if (itemChanged || stateChanged) _publish(state);
  }

  MediaItem _mediaItem(MediaControlsItem item) => MediaItem(
    id: item.id,
    title: item.title,
    artist: item.artists.isEmpty ? null : item.artists.join(', '),
    album: item.album,
    duration: item.duration,
    artUri: item.artUri,
  );

  void _publish(MediaControlsState state, {Duration? position}) {
    final at = position ?? _position;
    final still = stillClockWhileLoading && state.loading;
    _handler.playbackState.add(
      PlaybackState(
        controls: [
          MediaControl.skipToPrevious,
          if (state.playing) MediaControl.pause else MediaControl.play,
          MediaControl.skipToNext,
        ],
        systemActions: {if (state.canSeek) MediaAction.seek},
        androidCompactActionIndices: const [0, 1, 2],
        processingState: state.started && _item != null
            ? AudioProcessingState.ready
            : AudioProcessingState.idle,
        playing: state.playing,
        updatePosition: at,
        bufferedPosition: at,
        speed: still ? 0 : state.speed,
        shuffleMode: state.shuffle
            ? AudioServiceShuffleMode.all
            : AudioServiceShuffleMode.none,
        repeatMode: switch (state.repeat) {
          MediaRepeat.none => AudioServiceRepeatMode.none,
          MediaRepeat.track => AudioServiceRepeatMode.one,
          MediaRepeat.playlist => AudioServiceRepeatMode.all,
        },
      ),
    );
  }

  @override
  void updatePosition(Duration position) => _position = position;

  @override
  void updatePlaying(bool playing) {
    if (playing && !_resumeEligible) _resumeAfterInterruption = false;
    _resumeEligible = playing;
  }

  @override
  void seeked(Duration position) {
    _position = position;
    final state = _state;
    if (state != null) _publish(state, position: position);
  }

  @override
  Future<bool> activate() async {
    try {
      return await _session.setActive(true);
    } on Object catch (e) {
      _log.warning('audio focus request failed: $e');
      return false;
    }
  }

  @override
  void cancelPendingResume() => _resumeAfterInterruption = false;

  @override
  Future<void> deactivate() async {
    _resumeAfterInterruption = false;
    _resumeEligible = false;
    try {
      await _session.setActive(false);
    } on Object catch (e) {
      _log.fine('audio focus release failed: $e');
    }
  }

  @override
  Future<void> dispose() async {
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
  }
}
