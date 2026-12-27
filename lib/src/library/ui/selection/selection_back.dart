import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart' show KEscClaim, textInputFocused;

import '../../../playback/state/now_playing_panel.dart';
import '../../state/browse/selection_providers.dart';

/// Whether a dialog, sheet or page sits on the root navigator above the app
/// (the app's own pages are branch routes, so they do not count).
bool rootModalOpen(BuildContext context) =>
    Navigator.maybeOf(context, rootNavigator: true)?.canPop() ?? false;

/// Back and Esc for the open selection panel: they collapse it, once nothing
/// is on top of it. They never clear the selection (the panel's ✕ and a swipe
/// down on its one row do).
///
/// - Back: a `BackButtonListener`. The root back dispatcher asks listeners
///   before the router pops a sheet or dialog, so the listener answers only
///   when the panel is expanded and the route it sits in is the current one
///   (no modal above it); otherwise the modal closes first.
/// - Esc: a key handler with the same two conditions that also yields while a
///   text field has focus (Esc then closes that field).
class SelectionBackScope extends ConsumerStatefulWidget {
  const SelectionBackScope({
    super.key,
    this.aboveNowPlaying = false,
    required this.child,
  });

  /// True when the selection panel is hosted above Now Playing (for example
  /// inside the mobile queue sheet), so an open player panel does not block it.
  final bool aboveNowPlaying;

  final Widget child;

  @override
  ConsumerState<SelectionBackScope> createState() => _SelectionBackScopeState();
}

class _SelectionBackScopeState extends ConsumerState<SelectionBackScope> {
  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  /// Whether the panel is open and nothing covers it.
  bool _canCollapse() =>
      mounted &&
      ref.read(librarySelectionProvider).expanded &&
      ModalRoute.of(context)?.isCurrent != false &&
      // Offstage under the web page.
      TickerMode.valuesOf(context).enabled &&
      // Now Playing covers the shell's selection bar; a bar hosted above it
      // (the mobile queue sheet) still answers Back and Esc first.
      (widget.aboveNowPlaying || !ref.read(nowPlayingPanelProvider).open);

  /// Collapses the panel when it is open and nothing covers it.
  bool _collapse() {
    if (!_canCollapse()) return false;
    ref.read(librarySelectionProvider.notifier).setExpanded(false);
    return true;
  }

  bool _onKey(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    if (event.logicalKey != LogicalKeyboardKey.escape) return false;
    if (textInputFocused()) return false;
    if (!_canCollapse() || !KEscClaim.take(event)) return false;
    return _collapse();
  }

  @override
  Widget build(BuildContext context) => BackButtonListener(
    onBackButtonPressed: () async => _collapse(),
    child: widget.child,
  );
}
