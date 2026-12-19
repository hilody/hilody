import 'package:material_ui/material_ui.dart';

import '../../tokens/k_layout.dart';
import '../k_modal_surface.dart';
import '../pull/k_pull_page_route.dart';
import 'k_overlay_page_shell.dart';

/// Opens [builder] as one route on the root navigator that is a full-screen
/// page below `KBreakpoints.compactSheet` (600) and a centred box from there
/// up, and changes between the two live when the window is resized or
/// rotated while it is open (the body keeps its state).
///
/// Page: `surface`, bar `[⌄] title · actions`, no barrier, covers the
/// navigation. Box: [maxWidth] wide (620 by default) and at most 85 % of the
/// height (window height - 48 under 760), 28 corners, `surfaceContainerHigh`,
/// a 45 % barrier (tap closes), a fixed header (the [boxHeader] or the title,
/// then [actions] and a ✕) with a hairline under it.
///
/// Pulling down on the page, Back, Esc, ⌄ / ✕ and a tap on the box barrier
/// close just this layer. The modal route traps focus and hides the layers
/// below it from screen readers.
/// [viaKeyboard] focuses the first button of the header.
///
/// The route has its own `ScaffoldMessenger` and `Scaffold` over the whole
/// screen, so a snack bar shown with a context inside it (a "copied" toast)
/// appears above the page or the box, not under the route.
/// [onRoute] receives the route before it is pushed, so a caller can close
/// it later without looking for it in the navigator.
///
/// [subtitle] is a quiet line under the title in the page bar and in the
/// default box header (a custom [boxHeader] draws its own).
///
/// [title] is the page bar title, the default box header and the route's
/// semantics label. [builder] draws the body below the header; it gives its
/// own scrolling. Read the current kind with [KOverlayPageScope].
Future<T?> showKOverlayPage<T>(
  BuildContext context, {
  required String title,
  String? subtitle,
  required WidgetBuilder builder,
  List<Widget> actions = const [],
  WidgetBuilder? boxHeader,
  double maxWidth = KLayout.dialogWide,
  String? closeTooltip,
  bool viaKeyboard = false,
  void Function(Route<T> route)? onRoute,
  FocusNode? returnFocus,
}) {
  final navigator = Navigator.of(context, rootNavigator: true);
  final themes = InheritedTheme.capture(from: context, to: navigator.context);
  final l10n = MaterialLocalizations.of(context);
  final route = KPullPageRoute<T>(
    boxFromWidth: KBreakpoints.compactSheet,
    barrierLabel: title,
    builder: (_) => DisplayFeatureSubScreen(
      child: themes.wrap(
        KOverlayPageShell(
          title: title,
          subtitle: subtitle,
          builder: builder,
          actions: actions,
          boxHeader: boxHeader,
          maxWidth: maxWidth,
          closeTooltip: closeTooltip ?? l10n.closeButtonTooltip,
          viaKeyboard: viaKeyboard,
        ),
      ),
    ),
  );
  onRoute?.call(route);
  return kReturnFocusAfter<T>(navigator.push<T>(route), returnFocus);
}
