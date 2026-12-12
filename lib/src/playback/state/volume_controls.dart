import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../platform/domain/system_audio.dart';
import '../../platform/state/system_audio_provider.dart';
import 'playback_providers.dart';
import 'playback_settings_providers.dart';
import 'player_controller.dart';
import 'volume_controls_view.dart';
import 'volume_controls_writer.dart';

export 'volume_controls_view.dart';

part 'volume_controls_app.dart';
part 'volume_controls_core.dart';
part 'volume_controls_system.dart';

final _log = Logger('volume_controls');

/// How long a command waits for the first system state when none is known,
/// before it falls back to one bare native call. Tests shorten it.
@visibleForTesting
Duration volumeStateReadLimit = const Duration(milliseconds: 500);

/// What the facade knows: the last system state seen (event or reply) and the
/// level asked for while a write is under way.
typedef VolumeControlsState = ({
  SystemAudioState? system,
  VolumeWanted? wanted,
});

/// The one place every volume control talks to (player bar, sheet, hover
/// slider, keys). Lives for the run: it remembers the level before a mute and
/// queues system writes. Commands are safe with nobody watching and after the
/// container is gone; they may create the player.
class VolumeControls extends _VolumeCore with _SystemCommands, _AppCommands {
  @override
  VolumeControlsState build() {
    _writer = SystemVolumeWriter(
      audio: () => ref.read(systemAudioProvider),
      onReply: _onSystemReply,
      onIdle: _onSystemIdle,
    );
    ref.onDispose(_writer.dispose);
    ref.onDispose(() => _cancelRead?.call());
    // Another mode starts from what it shows for itself: nothing of the
    // other one's queue or wanted value stays.
    ref.listen(ownVolumeSettingProvider, (_, _) {
      _writer.clearQueue();
      if (ref.mounted) state = (system: state.system, wanted: null);
    });
    // The real level caught up with what was asked: show the real one.
    ref.listen(volumeSettingProvider, (_, real) {
      final wanted = state.wanted;
      if (wanted != null &&
          wanted.mode == VolumeMode.app &&
          wanted.value == real &&
          _appBusy == 0) {
        _clearWanted(VolumeMode.app);
      }
    });
    return (system: null, wanted: null);
  }

  /// Sets the level in slider units of the current mode.
  Future<void> set(int value) {
    if (!ref.mounted) return Future<void>.value();
    return _inSystemMode ? _setSystem(value) : _setApp(value);
  }

  /// Mutes, or unmutes to the level before the mute.
  Future<void> toggleMute() {
    if (!ref.mounted) return Future<void>.value();
    return _inSystemMode ? _muteSystem() : _muteApp();
  }

  /// One key or wheel step: [direction] is 1 (up) or -1 (down); it unmutes
  /// first and continues from the level before the mute.
  Future<void> stepBy(int direction) {
    if (!ref.mounted) return Future<void>.value();
    final sign = direction < 0 ? -1 : 1;
    return _inSystemMode ? _stepSystem(sign) : _stepApp(sign);
  }
}

/// The facade. Not auto-disposed: the level before a mute lives for the run.
final volumeControlsProvider =
    NotifierProvider<VolumeControls, VolumeControlsState>(VolumeControls.new);

/// Feeds system states (events) to the facade while alive: the native side
/// listens only then. The last one to leave drops the state, so the next
/// command reads a fresh one. It listens to the system stream itself, in
/// order and without a pause when a page is hidden, so an old event never
/// arrives after a newer answer, and only the newest state is ever kept.
final _systemFeedProvider = Provider.autoDispose<void>((ref) {
  final controls = ref.read(volumeControlsProvider.notifier);
  controls._feedStarted();
  final sub = ref
      .read(systemAudioProvider)
      .watch()
      .listen(
        controls.observe,
        onError: (Object e) =>
            _log.warning('system volume events failed: ${e.runtimeType}'),
      );
  ref.onDispose(() {
    unawaited(sub.cancel());
    controls._feedStopped();
  });
});

/// What a volume control draws. Reading it never creates the player. In
/// system mode it listens to the system volume while watched.
final volumeViewProvider = Provider.autoDispose<VolumeView>((ref) {
  final system =
      ref.watch(systemAudioProvider).available &&
      !ref.watch(ownVolumeSettingProvider);
  final snapshot = ref.watch(volumeControlsProvider);
  final controls = ref.read(volumeControlsProvider.notifier);
  if (system) {
    ref.watch(_systemFeedProvider);
    final s = snapshot.system;
    if (s == null) return const VolumeView.unknown();
    final w = snapshot.wanted;
    return VolumeView.system(
      state: s,
      wanted: w?.mode == VolumeMode.system ? w : null,
      levelBeforeMute: controls.levelBeforeMute,
    );
  }
  final w = snapshot.wanted;
  final wanted = w?.mode == VolumeMode.app ? w : null;
  return VolumeView.app(
    volume: ref.watch(volumeSettingProvider),
    before: wanted != null
        ? wanted.before
        : ref.watch(volumeBeforeMuteSettingProvider),
    wanted: wanted,
  );
});
