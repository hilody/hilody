import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../library/state/browse/selection_providers.dart';
import '../../library/ui/selection/selection_inset.dart';
import '../../playback/state/now_playing_panel.dart';
import '../../playback/state/playback_providers.dart';
import '../../screens/now_playing/state/desktop_view.dart';
import '../state/right_panel.dart';
import 'desktop_sidebar.dart';
import 'player_bar.dart';
import 'right_panel/right_panel_host.dart';

/// Widest a notice gets on the desktop shell.
const double desktopSnackBarMaxWidth = 560;

/// Gap kept between a notice and the edges of its area, and above whatever
/// stands under it (the selection bar's own gap to the page bottom is the
/// same value).
const double desktopSnackBarGap = KSpace.x4;

/// Where a desktop notice sits, as the insets of the shell's scaffold.
///
/// The notice is centred over the area [left] .. `window - right` (the page,
/// without sidebar or right panel), at most [desktopSnackBarMaxWidth] wide and
/// shrinking with the area. Its bottom edge is [bottom] above the window
/// bottom.
EdgeInsets desktopSnackBarInsets({
  required double windowWidth,
  required double left,
  required double right,
  required double bottom,
}) {
  final area = math.max(0.0, windowWidth - left - right);
  final width = math.min(
    desktopSnackBarMaxWidth,
    math.max(0.0, area - 2 * desktopSnackBarGap),
  );
  final side = (area - width) / 2;
  return EdgeInsets.fromLTRB(left + side, 0, right + side, bottom);
}

/// Gives the notices of the desktop shell's scaffold their place: above the
/// player bar and the selection bar, centred over the page area. Over Now
/// Playing (which hides the sidebar, page and player bar) they stand over its
/// lyrics pane, clear of the track column and its transport buttons.
///
/// A route that captures inherited themes (a dialog or overlay page opened
/// with a page's context) takes this SnackBar theme with it, so a toast of its
/// own messenger would use the shell's insets; open such routes from the root
/// navigator's context.
class DesktopSnackBarTheme extends ConsumerWidget {
  const DesktopSnackBarTheme({
    super.key,
    required this.sidebarExpanded,
    required this.fullSidebarMinWidth,
    required this.child,
  });

  /// The sidebar toggle; it still turns into a rail where the page is narrow.
  final bool sidebarExpanded;

  /// Narrowest left part that keeps the full sidebar.
  final double fullSidebarMinWidth;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final window = MediaQuery.sizeOf(context).width;
    final panelOpen = ref.watch(rightPanelProvider) != RightPanelKind.closed;
    final right = panelOpen ? rightPanelWidth : 0.0;
    final covered = ref.watch(nowPlayingPanelProvider.select((s) => s.covered));
    final EdgeInsets insets;
    if (covered) {
      final split =
          ref.watch(nowPlayingViewModeProvider) == NowPlayingViewMode.split;
      insets = desktopSnackBarInsets(
        windowWidth: window,
        left: split ? splitColumnWidth(window - right) : 0,
        right: right,
        bottom: desktopSnackBarGap,
      );
    } else {
      final wide = sidebarExpanded && window - right >= fullSidebarMinWidth;
      final hasTrack = ref.watch(hasCurrentTrackProvider);
      final scaler = MediaQuery.textScalerOf(context);
      final selectionInset = ref.watch(
        librarySelectionProvider.select(
          (s) => selectionPanelInset(context, s, scaler),
        ),
      );
      insets = desktopSnackBarInsets(
        windowWidth: window,
        left: wide ? DesktopSidebar.fullWidth : DesktopSidebar.railWidth,
        right: right,
        bottom:
            (hasTrack ? PlayerBar.height : 0) +
            math.max(desktopSnackBarGap, selectionInset),
      );
    }
    return SnackBarTheme(
      data: SnackBarTheme.of(context).copyWith(insetPadding: insets),
      child: child,
    );
  }
}
