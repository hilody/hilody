import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../lyrics/state/playing_lyrics_providers.dart';
import '../../../../lyrics/ui/lyrics_for_track_modal.dart';
import '../../../../lyrics/ui/translation/translate_entry.dart';
import '../../../../playback/state/now_playing_panel.dart';
import '../../../../playback/ui/sound/sound_button.dart';
import '../../../settings/state/app_color_tint.dart';
import '../../state/desktop_view.dart';
import 'desktop_now_playing_body.dart';
import 'now_playing_chrome.dart';

/// The desktop Now Playing screen, as the shell's overlay shows it. It has its
/// own Scaffold (transparent over the cover tint), so snack bars appear on top
/// of it, and its own focus scope: Esc closes it here, before the history
/// input could take Esc as "go back".
///
/// Up/Down step the volume after focused controls have had their turn.
/// Esc closes. `V` goes to the next view (split, lyrics only, cover only),
/// `L` opens the lyrics modal and `T` turns translation on or off
/// (no modifier, no text field focused, no menu open, no pointer held on a
/// seek bar); any key shows the hidden header. `L` and `T` work in every view:
/// the modal and the setting do not depend on the lyrics being on screen.
class DesktopNowPlaying extends ConsumerStatefulWidget {
  const DesktopNowPlaying({super.key, this.escFirst});

  /// Offered an Esc before it closes this screen: true means something above
  /// it (the Queue) took it.
  final bool Function()? escFirst;

  @override
  ConsumerState<DesktopNowPlaying> createState() => _DesktopNowPlayingState();
}

class _DesktopNowPlayingState extends ConsumerState<DesktopNowPlaying> {
  final _focus = FocusNode(debugLabel: 'Now Playing');
  final _chrome = NowPlayingChrome();
  final _bodyKey = GlobalKey(debugLabel: 'Now Playing body');

  @override
  void initState() {
    super.initState();
    // `autofocus` alone loses to whatever the shell still has focused, which
    // is only released once this frame is built.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
    _chrome.poke();
  }

  @override
  void dispose() {
    _focus.dispose();
    _chrome.dispose();
    super.dispose();
  }

  void _close() => ref.read(nowPlayingPanelProvider.notifier).close();

  bool get _textFieldFocused {
    final ctx = FocusManager.instance.primaryFocus?.context;
    if (ctx == null) return false;
    return ctx.widget is EditableText ||
        ctx.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    _chrome.poke();
    final key = event.logicalKey;
    final volume =
        key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.arrowDown;
    if (event is! KeyDownEvent && !(volume && event is KeyRepeatEvent)) {
      return KeyEventResult.ignored;
    }
    if (key == LogicalKeyboardKey.escape) {
      if (_textFieldFocused) return KeyEventResult.ignored;
      if (KEscClaim.take(event) && !(widget.escFirst?.call() ?? false)) {
        _close();
      }
      return KeyEventResult.handled;
    }
    if (!volume &&
        key != LogicalKeyboardKey.keyV &&
        key != LogicalKeyboardKey.keyL &&
        key != LogicalKeyboardKey.keyT) {
      return KeyEventResult.ignored;
    }
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isControlPressed ||
        keyboard.isAltPressed ||
        keyboard.isMetaPressed ||
        keyboard.isShiftPressed ||
        _chrome.hasFloating ||
        _textFieldFocused) {
      return KeyEventResult.ignored;
    }
    if (volume) {
      if (!ref.read(nowPlayingPanelProvider).open) {
        return KeyEventResult.ignored;
      }
      ref
          .read(volumeKeyStepsProvider.notifier)
          .step(key == LogicalKeyboardKey.arrowUp ? 1 : -1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyL) {
      final id = ref.read(playingLyricsProvider).trackId;
      if (id == null) return KeyEventResult.ignored;
      // The page may close while the modal is open: then it leaves the
      // controller to its own dispose.
      unawaited(
        _chrome.whilePinned(
          () => showLyricsForTrack(context, id, followsPlaying: true),
          stillOwned: () => mounted,
        ),
      );
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyT) {
      // Without lyrics there is nothing to translate: the key is not taken.
      if (!ref.read(translateMenuAvailableProvider)) {
        return KeyEventResult.ignored;
      }
      toggleTranslationNow(context, ref);
      return KeyEventResult.handled;
    }
    _cycleView();
    return KeyEventResult.handled;
  }

  /// The next view, unless a pointer is held down on a seek bar.
  void _cycleView() {
    if (_chrome.isHeld) return;
    _keepFocusOnScreen();
    ref.read(nowPlayingViewModeProvider.notifier).cycle();
  }

  /// The strip's cover button: back to the split view, unless a pointer is
  /// held down on a seek bar.
  void _showSplit() {
    if (_chrome.isHeld) return;
    _keepFocusOnScreen();
    ref
        .read(nowPlayingViewModeProvider.notifier)
        .show(NowPlayingViewMode.split);
  }

  /// A view that is about to leave must not hand the focus to some other
  /// button (Flutter returns it to the one that had it before): when it is
  /// inside the body, the screen takes it, so keys keep working and nothing
  /// is activated by accident.
  void _keepFocusOnScreen() {
    final body = _bodyKey.currentContext;
    final focus = FocusManager.instance.primaryFocus?.context;
    if (body == null || focus == null) return;
    var inBody = false;
    focus.visitAncestorElements((e) {
      inBody = e == body;
      return !inBody;
    });
    if (inBody) _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final tint = watchNowPlayingTint(ref, Theme.of(context).colorScheme);
    final mode = ref.watch(nowPlayingViewModeProvider);
    return FocusScope(
      child: Focus(
        focusNode: _focus,
        onKeyEvent: _onKey,
        child: CoverTintBackground(
          palette: tint.palette,
          loading: tint.loading,
          child: Scaffold(
            backgroundColor: Colors.transparent,
            body: DesktopNowPlayingBody(
              chrome: _chrome,
              mode: mode,
              onCycleMode: _cycleView,
              onShowSplit: _showSplit,
              onClose: _close,
              bodyKey: _bodyKey,
            ),
          ),
        ),
      ),
    );
  }
}
