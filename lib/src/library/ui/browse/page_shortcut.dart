import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart' show textInputFocused;

import '../../../playback/state/now_playing_panel.dart';
import '../selection/selection_back.dart' show rootModalOpen;

/// Whether a global key belongs to the page at [context]: it is on top, in the
/// tab on screen, with no root modal and no Now Playing over it.
bool pageTakesKeys(BuildContext context) =>
    context.mounted &&
    TickerMode.getValuesNotifier(context).value.enabled &&
    ModalRoute.isCurrentOf(context) != false &&
    // A page on the root navigator itself is not a modal over the pages, and
    // the line above already sees what covers it.
    (Navigator.maybeOf(context) ==
            Navigator.maybeOf(context, rootNavigator: true) ||
        !rootModalOpen(context)) &&
    !ProviderScope.containerOf(
      context,
      listen: false,
    ).read(nowPlayingPanelProvider).open;

/// Ctrl+[key] / ⌘+[key] of one page.
///
/// A global key handler rather than a focus widget, so it works right after a
/// click on the sidebar, when the page holds no focus. It stays quiet while
/// the page does not take keys ([pageTakesKeys]) and while a text field has
/// focus. [onPress] returns false when it had nothing to do.
class PageShortcut {
  PageShortcut(this._context, this._key, this._onPress);

  final BuildContext _context;
  final LogicalKeyboardKey _key;
  final bool Function() _onPress;
  bool _attached = false;

  void attach() {
    if (_attached) return;
    _attached = true;
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  void detach() {
    if (!_attached) return;
    _attached = false;
    HardwareKeyboard.instance.removeHandler(_onKey);
  }

  bool _onKey(KeyEvent event) {
    // Exact chords: Shift or Alt change their meaning.
    final chord =
        SingleActivator(
          _key,
          control: true,
          includeRepeats: false,
        ).accepts(event, HardwareKeyboard.instance) ||
        SingleActivator(
          _key,
          meta: true,
          includeRepeats: false,
        ).accepts(event, HardwareKeyboard.instance);
    if (!chord || !pageTakesKeys(_context) || textInputFocused()) return false;
    return _onPress();
  }
}
