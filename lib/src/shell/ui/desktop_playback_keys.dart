import 'dart:async';

import 'package:flutter/services.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import '../../playback/state/player_controller.dart';
import '../../playback/state/volume_controls.dart';
import 'desktop_history_input.dart';

/// Seek step of the arrow keys.
const desktopSeekStep = Duration(seconds: 5);

/// Minimum interval between repeated seeks from holding an arrow key.
const desktopSeekRepeatInterval = Duration(milliseconds: 80);

int _lastArrowSeekMs = 0;

/// Desktop transport keys: Space plays or pauses, Left/Right seek by
/// [desktopSeekStep], Ctrl+S toggles shuffle, Ctrl+R steps the repeat mode.
/// Returns true when [event] was one of them and was acted on.
///
/// Left alone (false): a text field has focus, other modifiers are held,
/// or nothing is queued. M toggles mute and brackets step speed even with
/// an empty queue. Only brackets and seek arrows repeat. The seek arrows
/// repeat at most once per [desktopSeekRepeatInterval].
/// The caller decides whether a modal, menu or sheet owns the focus.
bool handleDesktopPlaybackKey(
  KeyEvent event,
  PlayerController player,
  VolumeControls volume,
) {
  if (event is KeyUpEvent) return false;
  final key = event.logicalKey;
  final keyboard = HardwareKeyboard.instance;
  final plain =
      !keyboard.isControlPressed &&
      !keyboard.isAltPressed &&
      !keyboard.isMetaPressed &&
      !keyboard.isShiftPressed;
  final ctrlOnly =
      keyboard.isControlPressed &&
      !keyboard.isAltPressed &&
      !keyboard.isMetaPressed &&
      !keyboard.isShiftPressed;
  final isArrow =
      key == LogicalKeyboardKey.arrowLeft ||
      key == LogicalKeyboardKey.arrowRight;
  final speed =
      key == LogicalKeyboardKey.bracketLeft ||
      key == LogicalKeyboardKey.bracketRight;
  final wanted =
      (plain &&
          (key == LogicalKeyboardKey.space ||
              isArrow ||
              speed ||
              key == LogicalKeyboardKey.keyM)) ||
      (ctrlOnly &&
          (key == LogicalKeyboardKey.keyS || key == LogicalKeyboardKey.keyR));
  if (!wanted) return false;
  // Space on a focused icon button activates it; elsewhere it plays or pauses.
  if (key == LogicalKeyboardKey.space && KIconButton.ownsPrimaryFocus()) {
    return false;
  }
  if (DesktopHistoryInput.textFieldFocused()) return false;
  if (key == LogicalKeyboardKey.keyM) {
    if (event is KeyDownEvent) unawaited(volume.toggleMute());
    return true;
  }
  if (speed) {
    unawaited(
      player.changeSpeedBy(key == LogicalKeyboardKey.bracketLeft ? -1 : 1),
    );
    return true;
  }
  if (player.queueState.items.isEmpty) return false;
  if (isArrow) {
    if (event is KeyRepeatEvent) {
      final now = DateTime.now().millisecondsSinceEpoch;
      if (now - _lastArrowSeekMs < desktopSeekRepeatInterval.inMilliseconds) {
        return true;
      }
      _lastArrowSeekMs = now;
    } else if (event is KeyDownEvent) {
      _lastArrowSeekMs = DateTime.now().millisecondsSinceEpoch;
    }
    player.seekRelative(
      key == LogicalKeyboardKey.arrowLeft ? -desktopSeekStep : desktopSeekStep,
    );
  } else if (event is KeyDownEvent) {
    if (key == LogicalKeyboardKey.space) {
      player.playPause();
    } else if (key == LogicalKeyboardKey.keyR) {
      unawaited(player.cycleRepeat());
    } else {
      player.setShuffle(!player.queueState.shuffled);
    }
  }
  return true;
}
