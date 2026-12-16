import 'dart:async' show scheduleMicrotask;

import 'package:flutter/foundation.dart' show VoidCallback;
import 'package:flutter/services.dart' show KeyEvent;

/// One Esc press does one thing.
///
/// A key press reaches every `HardwareKeyboard` handler first (in the order
/// they were added), then the focus tree (innermost first, the first node that
/// answers stops it). Nothing stops a global handler from also seeing what the
/// focus tree handled, or the other way round, so whoever acts on an Esc press
/// claims it, and whoever finds it claimed leaves it alone.
///
/// - A global handler that closes something calls [take] and acts only when it
///   returns true.
/// - A focus-tree node that acts checks [isTaken] first and swallows a press
///   that is already taken (the layer under it must not close as well).
/// - The shell's "go back" is the last resort: it runs through [later], after
///   every claimant of the press had its turn.
abstract final class KEscClaim {
  static KeyEvent? _taken;
  static KeyEvent? _scheduled;

  /// Claims [event] for the caller. False when someone claimed it already.
  static bool take(KeyEvent event) {
    if (identical(_taken, event)) return false;
    _taken = event;
    return true;
  }

  /// Whether [event] is claimed.
  static bool isTaken(KeyEvent event) => identical(_taken, event);

  /// Runs [action] once for [event], after the key dispatch that is under way
  /// has ended, unless somebody claimed the press meanwhile. Only the first
  /// call per press is kept, so the shell's two ways to see Esc (global handler
  /// and focus tree) never both go back.
  static void later(KeyEvent event, VoidCallback action) {
    if (isTaken(event) || identical(_scheduled, event)) return;
    _scheduled = event;
    scheduleMicrotask(() {
      if (take(event)) action();
    });
  }
}
