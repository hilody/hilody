import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../library/state/browse/selection_providers.dart';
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
/// Only the SnackBar data is captured by the sheets and dialogs opened from a
/// page, so they keep following the app theme.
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
      final columnShown = ref.watch(coverColumnShownProvider);
      insets = desktopSnackBarInsets(
        windowWidth: window,
        left: columnShown ? splitColumnWidth(window - right) : 0,
        right: right,
        bottom: desktopSnackBarGap,
      );
    } else {
      final wide = sidebarExpanded && window - right >= fullSidebarMinWidth;
      final hasTrack = ref.watch(hasCurrentTrackProvider);
      insets = desktopSnackBarInsets(
        windowWidth: window,
        left: wide ? DesktopSidebar.fullWidth : DesktopSidebar.railWidth,
        right: right,
        bottom:
            (hasTrack ? PlayerBar.height : 0) +
            desktopSnackBarGap +
            _selectionBarHeight(context, ref),
      );
    }
    return SnackBarTheme(
      data: SnackBarTheme.of(context).copyWith(insetPadding: insets),
      child: child,
    );
  }

  /// Room the selection bar takes above the page bottom, plus a gap; 0 while
  /// nothing is selected.
  double _selectionBarHeight(BuildContext context, WidgetRef ref) {
    if (!ref.watch(hasSelectionProvider)) return 0;
    final expanded = ref.watch(
      librarySelectionProvider.select((s) => s.expanded),
    );
    final count = ref.watch(
      librarySelectionProvider.select((s) => s.ids.length),
    );
    final extent = KMediaCard.extentOf(MediaQuery.textScalerOf(context));
    return KSelectionPanel.heightFor(
          context,
          expanded: expanded,
          bodyHeight: count * extent,
        ) +
        KSpace.x2;
  }
}
