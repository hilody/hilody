import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../library/state/browse/selection_providers.dart';
import '../../library/ui/selection/selection_inset.dart';
import '../../playback/state/now_playing_panel.dart';
import '../../playback/state/playback_providers.dart';
import '../../screens/now_playing/state/desktop_view.dart';
import '../../screens/now_playing/ui/desktop/desktop_now_playing_header.dart'
    show desktopNowPlayingHeaderHeight;
import '../../screens/now_playing/ui/desktop/desktop_track_column.dart'
    show desktopLineStyle, desktopTitleStyle;
import '../../screens/now_playing/ui/now_playing_seek_slot.dart';
import '../state/right_panel.dart';
import 'desktop_sidebar.dart';
import 'desktop_top_bar.dart';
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
/// Playing (which hides the sidebar, page and player bar) they stand clear of
/// its controls in each view: beside the track column in the split view,
/// above the strip in the lyrics-only view, above the seek band in the
/// cover-only view.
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
      final mode = ref.watch(nowPlayingViewModeProvider);
      final hasTrack = ref.watch(hasCurrentTrackProvider);
      final bodyWidth = window - right;
      final controls = switch (mode) {
        NowPlayingViewMode.split => 0.0,
        NowPlayingViewMode.lyricsOnly =>
          hasTrack ? KNowPlayingStrip.heightFor(context) : 0.0,
        NowPlayingViewMode.coverOnly =>
          hasTrack ? _coverOnlyControlsInset(context, bodyWidth) : 0.0,
      };
      insets = desktopSnackBarInsets(
        windowWidth: window,
        left: mode == NowPlayingViewMode.split
            ? splitColumnWidth(bodyWidth)
            : 0,
        right: right,
        bottom: controls + desktopSnackBarGap,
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

  /// How far the top of the cover-only seek band is above the window bottom:
  /// from the same geometry as the view itself.
  double _coverOnlyControlsInset(BuildContext context, double bodyWidth) {
    final timeRow = KTimeRow.heightFor(context);
    return coverOnlyControlsInset(
      bodyWidth: bodyWidth,
      bodyHeight:
          MediaQuery.sizeOf(context).height -
          desktopTopBarHeight -
          desktopNowPlayingHeaderHeight,
      reserve: splitReserveIn(
        context,
        titleStyle: desktopTitleStyle(context),
        lineStyle: desktopLineStyle(context),
        seekHeight: nowPlayingSeekSlotHeight,
      ),
      controlsHeight: splitControlsHeight(
        seekHeight: nowPlayingSeekSlotHeight,
        timeRowHeight: timeRow,
      ),
    );
  }
}
