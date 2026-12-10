import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../tokens/k_motion.dart';

/// Keys of the desktop list that are not Flutter's own: type a name to jump
/// to it, Home / End for the ends. One handler on [HardwareKeyboard] per
/// scroller, so typing works without clicking the list (a click on a song
/// plays it). Of several scrollers on screen, the last one created answers.
///
/// Every handler on [HardwareKeyboard] and then the focus tree see each key;
/// returning true only tells the engine the key was handled. So the scroller
/// acts only on what it owns: a typed character that is not a shortcut, and
/// Home / End when focus is on the list or nowhere in particular ([homeEndOk]),
/// never when a widget that uses them (a tab bar) has focus. Space, arrows, Page
/// keys and anything with Ctrl, Alt or Meta are left alone.
class KFastScrollKeys {
  KFastScrollKeys({
    required this.canAct,
    required this.homeEndOk,
    required this.ignored,
    required this.search,
    required this.onFound,
    required this.onTip,
    required this.onHome,
    required this.onEnd,
  }) {
    _live.add(this);
    if (_live.length == 1) HardwareKeyboard.instance.addHandler(_dispatch);
  }

  static final _live = <KFastScrollKeys>[];

  /// Route current, page visible, focus not in a text field or a dialog.
  final bool Function() canAct;

  /// Focus is where Home / End mean "the list".
  final bool Function() homeEndOk;

  /// Characters left alone (compared in lower case).
  final Set<String> Function() ignored;

  /// Finds the global row for a prefix; null there = not found. Null function
  /// = no type-ahead (Home / End still work).
  final Future<int?> Function(String prefix)? Function() search;
  final void Function(int index) onFound;

  /// The hint: prefix and whether it matched; null prefix hides it.
  final void Function(String? prefix, bool found) onTip;
  final VoidCallback onHome;
  final VoidCallback onEnd;

  String _buffer = '';
  int _generation = 0;
  Timer? _reset;
  bool _disposed = false;

  static bool _dispatch(KeyEvent event) {
    for (final k in _live.reversed) {
      if (k.canAct()) return k._handle(event);
    }
    return false;
  }

  bool _handle(KeyEvent event) {
    if (event is KeyUpEvent) return false;
    final kb = HardwareKeyboard.instance;
    if (kb.isControlPressed || kb.isAltPressed || kb.isMetaPressed) {
      return false;
    }
    if (!kb.isShiftPressed && homeEndOk()) {
      if (event.logicalKey == LogicalKeyboardKey.home) {
        onHome();
        return true;
      }
      if (event.logicalKey == LogicalKeyboardKey.end) {
        onEnd();
        return true;
      }
    }
    final ch = event.character;
    final find = search();
    if (find == null || ch == null || ch.isEmpty || ch == ' ') return false;
    final code = ch.runes.first;
    if (code < 0x20 || code == 0x7f) return false;
    if (ignored().any((s) => s.toLowerCase() == ch.toLowerCase())) {
      return false;
    }
    _type(ch, find);
    return true;
  }

  Future<void> _type(String ch, Future<int?> Function(String) find) async {
    _buffer += ch;
    final prefix = _buffer;
    final generation = ++_generation;
    // No reset while the answer is pending: a slow search must not be dropped.
    _reset?.cancel();
    int? index;
    try {
      index = await find(prefix);
    } catch (e, s) {
      // A failed search reads as "nothing found" and typing goes on, but the
      // error is reported, not lost.
      FlutterError.reportError(
        FlutterErrorDetails(exception: e, stack: s, library: 'kanaru_ui'),
      );
    }
    // A newer key or dispose made this answer stale.
    if (_disposed || generation != _generation) return;
    // The page lost the keyboard meanwhile (a dialog, Search, a text field):
    // do not jump or take focus from it.
    if (!canAct()) return _clear();
    _reset = Timer(KMotion.typeAheadReset, _clear);
    if (index != null) onFound(index);
    onTip(prefix, index != null);
  }

  void _clear() {
    _buffer = '';
    _generation++;
    if (!_disposed) onTip(null, false);
  }

  void dispose() {
    _disposed = true;
    _reset?.cancel();
    _live.remove(this);
    if (_live.isEmpty) HardwareKeyboard.instance.removeHandler(_dispatch);
  }
}
