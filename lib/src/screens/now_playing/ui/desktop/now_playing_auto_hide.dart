import 'dart:async';

import 'package:material_ui/material_ui.dart';

/// How long the pointer must rest before the header fades out.
const nowPlayingHideAfter = Duration(seconds: 3);

/// Pointer moves closer together than this count as one.
const _moveThrottle = Duration(milliseconds: 300);

/// Whether the chrome of Now Playing (the header, and the strip of the
/// lyrics-only view) shows: it appears on any pointer move, touch or key press
/// and fades out after [nowPlayingHideAfter] of stillness, never while pinned
/// (pointer on it, a menu open).
class AutoHideController {
  /// `true` while the header shows.
  final visible = ValueNotifier<bool>(true);

  int _pins = 0;
  int _holds = 0;

  /// The pointer left the screen during a drag: hide as soon as nothing keeps
  /// the chrome shown, unless the pointer comes back first.
  bool _hideWhenFree = false;
  bool _disposed = false;
  Timer? _hideTimer;
  Timer? _throttle;

  /// Shows the chrome and restarts the countdown. Pointer moves are
  /// throttled so a busy mouse does not reset a timer hundreds of times.
  void poke({bool throttled = false}) {
    if (throttled && _throttle != null) return;
    if (throttled) _throttle = Timer(_moveThrottle, () => _throttle = null);
    _hideWhenFree = false;
    visible.value = true;
    _restart();
  }

  /// Keeps the chrome shown until a matching [unpin].
  void pin() {
    _pins++;
    _hideTimer?.cancel();
    visible.value = true;
  }

  void unpin() {
    if (_pins > 0) _pins--;
    if (_pins == 0 && _hideWhenFree) {
      // Not inline: the last pin may be given back while the tree is torn
      // down, where the chrome cannot be told to rebuild.
      scheduleMicrotask(() {
        if (!_disposed && _hideWhenFree) hideNow();
      });
      return;
    }
    _restart();
  }

  /// Whether a pointer is held down on a part of the screen that is dragged
  /// (a seek bar). While it is, a view switch must not start.
  bool get isHeld => _holds > 0;

  /// A pointer went down on a dragged part: keeps the chrome shown, also when
  /// the pointer leaves the window, until the matching [releasePointer].
  void holdPointer() {
    _holds++;
    pin();
  }

  void releasePointer() {
    if (_holds == 0) return;
    _holds--;
    unpin();
  }

  /// The pointer left the screen: nothing to move it back, so hide now. While
  /// something pins the chrome nothing hides; after a drag that left (the
  /// pointer is held) it hides as soon as the pins are given back. A menu or
  /// dialog that lies over the screen is not a reason: its close starts the
  /// usual countdown.
  void hideNow() {
    if (_pins > 0) {
      _hideWhenFree = isHeld;
      return;
    }
    _hideWhenFree = false;
    _hideTimer?.cancel();
    visible.value = false;
  }

  /// The pointer is over the screen again (a drag that left came back).
  void pointerBack() => _hideWhenFree = false;

  void _restart() {
    _hideTimer?.cancel();
    if (_pins > 0) return;
    _hideTimer = Timer(nowPlayingHideAfter, () => visible.value = false);
  }

  void dispose() {
    _disposed = true;
    _hideTimer?.cancel();
    _throttle?.cancel();
    visible.dispose();
  }
}

/// Shows [child] while [controller] says so, fading it in and out. Hidden
/// means unclickable but still laid out, so the content below the header does
/// not jump, and its animations stand still once the fade-out is
/// over. The pointer resting on [child] keeps it shown.
class AutoHide extends StatefulWidget {
  const AutoHide({
    super.key,
    required this.controller,
    required this.child,
    this.holdPointer = false,
    this.excludeWhenHidden = false,
  });

  final AutoHideController controller;
  final Widget child;

  /// A pointer held down on [child] counts as a hold on [controller]; see
  /// [AutoHidePin.holdPointer].
  final bool holdPointer;

  /// Once hidden for good, [child] is skipped by Tab (a button that already
  /// has the focus keeps it, so its first key works and shows the chrome); it
  /// is out of the semantics tree anyway, with its opacity at 0.
  final bool excludeWhenHidden;

  @override
  State<AutoHide> createState() => _AutoHideState();
}

class _AutoHideState extends State<AutoHide> {
  /// Whether the fade-out has finished, so [child] is invisible for good
  /// until the chrome shows again.
  late bool _fadedOut = !widget.controller.visible.value;

  @override
  void initState() {
    super.initState();
    widget.controller.visible.addListener(_onVisible);
  }

  void _onVisible() {
    // Without motion no fade-out ends to say so. The builder ignores this
    // flag then, but it keeps the tickers muted if motion comes back while
    // hidden.
    if (!widget.controller.visible.value &&
        MediaQuery.disableAnimationsOf(context)) {
      _fadedOut = true;
      return;
    }
    if (_fadedOut && widget.controller.visible.value) {
      setState(() => _fadedOut = false);
    }
  }

  @override
  void didUpdateWidget(AutoHide oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller == widget.controller) return;
    oldWidget.controller.visible.removeListener(_onVisible);
    widget.controller.visible.addListener(_onVisible);
    _fadedOut = !widget.controller.visible.value;
  }

  @override
  void dispose() {
    widget.controller.visible.removeListener(_onVisible);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: widget.controller.visible,
      builder: (context, visible, child) {
        // Without motion the fade ends inside this build, where onEnd may
        // not set state; nothing is left to fade out, so mute at once.
        final still = MediaQuery.disableAnimationsOf(context);
        return IgnorePointer(
          ignoring: !visible,
          child: AnimatedOpacity(
            opacity: visible ? 1 : 0,
            // Quick in, slower out, both eased.
            duration: still
                ? Duration.zero
                : Duration(milliseconds: visible ? 150 : 100),
            curve: Curves.easeInOut,
            onEnd: () {
              if (!still && !widget.controller.visible.value) {
                setState(() => _fadedOut = true);
              }
            },
            // Muted tickers schedule no frames, and Riverpod consumers below
            // stop rebuilding on position ticks nobody sees.
            child: TickerMode(
              enabled: visible || (!still && !_fadedOut),
              child: _hidden(
                excluded:
                    widget.excludeWhenHidden &&
                    !visible &&
                    (still || _fadedOut),
                child: child!,
              ),
            ),
          ),
        );
      },
      child: AutoHidePin(
        controller: widget.controller,
        holdPointer: widget.holdPointer,
        child: widget.child,
      ),
    );
  }

  Widget _hidden({required bool excluded, required Widget child}) =>
      ExcludeFocusTraversal(excluding: excluded, child: child);
}

/// Keeps the chrome of [controller] shown while the pointer is on [child],
/// without hiding [child] itself.
class AutoHidePin extends StatefulWidget {
  const AutoHidePin({
    super.key,
    required this.controller,
    required this.child,
    this.holdPointer = false,
  });

  final AutoHideController controller;
  final Widget child;

  /// A pointer pressed on [child] holds [controller] from the press to its
  /// release or cancel, wherever the pointer goes meanwhile, and also when
  /// [child] leaves the tree first. Set where a drag can start (a seek bar).
  final bool holdPointer;

  @override
  State<AutoHidePin> createState() => _AutoHidePinState();
}

class _AutoHidePinState extends State<AutoHidePin> {
  /// Whether this widget holds a pin, i.e. the pointer is on it.
  bool _pinned = false;

  /// Pointers pressed on the child and not yet released.
  final _down = <int>{};

  void _pressed(PointerDownEvent e) {
    if (_down.add(e.pointer)) widget.controller.holdPointer();
  }

  void _released(PointerEvent e) {
    if (_down.remove(e.pointer)) widget.controller.releasePointer();
  }

  void _setPinned(bool pinned) {
    if (_pinned == pinned) return;
    _pinned = pinned;
    pinned ? widget.controller.pin() : widget.controller.unpin();
  }

  @override
  void didUpdateWidget(AutoHidePin oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller == widget.controller) return;
    if (_pinned) {
      oldWidget.controller.unpin();
      widget.controller.pin();
    }
    for (var i = 0; i < _down.length; i++) {
      oldWidget.controller.releasePointer();
      widget.controller.holdPointer();
    }
  }

  @override
  void dispose() {
    // A MouseRegion that leaves the tree under the pointer (e.g. the window
    // turning narrow) gets no exit, so give the pin back here.
    if (_pinned) widget.controller.unpin();
    for (var i = 0; i < _down.length; i++) {
      widget.controller.releasePointer();
    }
    _down.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final region = MouseRegion(
      onEnter: (_) => _setPinned(true),
      onExit: (_) => _setPinned(false),
      child: widget.child,
    );
    if (!widget.holdPointer) return region;
    return Listener(
      onPointerDown: _pressed,
      onPointerUp: _released,
      onPointerCancel: _released,
      child: region,
    );
  }
}

/// Wraps the whole screen: pointer moves, touches and key presses show the
/// chrome, leaving the window hides it, and the cursor disappears with it.
class AutoHideRegion extends StatelessWidget {
  const AutoHideRegion({
    super.key,
    required this.controller,
    required this.child,
  });

  final AutoHideController controller;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: controller.visible,
      builder: (context, visible, child) => MouseRegion(
        cursor: visible ? MouseCursor.defer : SystemMouseCursors.none,
        onHover: (_) => controller.poke(throttled: true),
        onEnter: (_) => controller.pointerBack(),
        onExit: (_) => controller.hideNow(),
        // A touch sends no hover: a tap shows the hidden chrome. The tap
        // itself still reaches what is under it.
        child: Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (_) => controller.poke(),
          child: child,
        ),
      ),
      child: child,
    );
  }
}
