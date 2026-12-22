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
/// never when a widget that uses them (a tab bar) has focus. Arrows, Page
/// keys and anything with Ctrl, Alt or Meta are left alone.
///
/// Space is both: inside a type-ahead it is part of the name ("the w"), outside
/// one it is the row's own key (activate). While a typed buffer is waiting
/// (before [KMotion.typeAheadReset] cleared it) the handler appends the Space
/// and remembers it did; [consumes] then lets the scroller's focus node end the
/// same key (down, repeats, up) before the app's Space shortcut activates the
/// focused row. The handler runs before the focus tree for the same event, so
/// a Space that starts with an empty buffer is never marked and still
/// activates. A leading Space never starts a type-ahead.
class KFastScrollKeys {
  KFastScrollKeys({
    required this.canAct,
    required this.homeEndOk,
    required this.ignored,
    required this.search,
    required this.onFound,
    required this.onTip,
    required this.onTyping,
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

  /// A typed character (or Space) just went into the buffer, before its search
  /// answers: the owner puts keyboard focus on the list when it is elsewhere,
  /// so the app's global Space shortcut (which only acts while nothing in the
  /// page has focus) cannot see the Space that follows.
  final VoidCallback onTyping;

  String _buffer = '';
  int _generation = 0;
  Timer? _reset;
  bool _disposed = false;

  /// The Space press that is down was taken by a type-ahead. Shared, so the
  /// focus node of any scroller swallows it, not only the one that took it.
  static bool _spaceTaken = false;

  @visibleForTesting
  static bool get spaceTaken => _spaceTaken;

  /// True for the Space key events (down, repeat, up) of a press the
  /// type-ahead took, so the focus tree must not act on them. Call from the
  /// focus node that holds the rows; false whenever [canAct] is false.
  bool consumes(KeyEvent event) {
    if (event.logicalKey != LogicalKeyboardKey.space || !_spaceTaken) {
      return false;
    }
    final act = canAct();
    // The press is over once its key-up passed the focus tree.
    if (event is KeyUpEvent) _spaceTaken = false;
    return act;
  }

  static bool _dispatch(KeyEvent event) {
    if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.space) {
      // A new press: the mark of an older one (whose key-up never reached a
      // focus node) must not swallow it.
      _spaceTaken = false;
    }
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
      final home = event.logicalKey == LogicalKeyboardKey.home;
      if (home || event.logicalKey == LogicalKeyboardKey.end) {
        // A search still out must not pull the list back.
        _reset?.cancel();
        _clear();
        home ? onHome() : onEnd();
        return true;
      }
    }
    final ch = event.character;
    final find = search();
    if (find == null) return false;
    if (event.logicalKey == LogicalKeyboardKey.space) {
      // A repeat follows its own press: taken only when the press was.
      if (event is! KeyDownEvent) return _spaceTaken;
      // Only a press that finds a typed buffer is part of the name.
      if (_buffer.isEmpty) return false;
      _spaceTaken = true;
      _type(' ', find);
      return true;
    }
    if (ch == null || ch.isEmpty || ch == ' ') return false;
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
    onTyping();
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
        FlutterErrorDetails(exception: e, stack: s, library: 'hilody_ui'),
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
