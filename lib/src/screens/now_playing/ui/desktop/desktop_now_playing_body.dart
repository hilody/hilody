import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../now_playing_seek_slot.dart';
import '../../state/desktop_view.dart';
import 'desktop_lyrics_strip.dart';
import 'desktop_now_playing_header.dart';
import 'desktop_side_pane.dart';
import 'desktop_track_column.dart';
import 'now_playing_auto_hide.dart';
import 'now_playing_chrome.dart';

/// How long a switch between two views takes to cross-fade.
const Duration desktopBodyFadeDuration = Duration(milliseconds: 300);

/// The auto-hiding header over the body of the current view: the split (track
/// column + side pane), the lyrics with a strip under them, or the cover with
/// its controls. A switch cross-fades (at once under reduced motion); the
/// outgoing body ignores pointer and focus while it fades.
class DesktopNowPlayingBody extends StatelessWidget {
  const DesktopNowPlayingBody({
    super.key,
    required this.chrome,
    required this.mode,
    required this.onCycleMode,
    required this.onShowSplit,
    required this.onClose,
    this.bodyKey,
  });

  final NowPlayingChrome chrome;
  final NowPlayingViewMode mode;

  /// The header button: the next view.
  final VoidCallback onCycleMode;

  /// The strip's cover button: back to the split view.
  final VoidCallback onShowSplit;
  final VoidCallback onClose;

  /// Key of the area under the header that holds the current view, so the
  /// screen can tell whether the focus is inside it.
  final GlobalKey? bodyKey;

  Widget _body(BuildContext context) {
    Widget column(BuildContext context, SplitMetrics metrics) =>
        DesktopTrackColumn(
          chrome: chrome,
          metrics: metrics,
          pinBlockOnly: mode == NowPlayingViewMode.coverOnly,
        );
    return switch (mode) {
      NowPlayingViewMode.split => NowPlayingSplitLayout(
        key: ValueKey(mode),
        titleStyle: desktopTitleStyle(context),
        lineStyle: desktopLineStyle(context),
        seekHeight: nowPlayingSeekSlotHeight,
        columnBuilder: column,
        pane: DesktopSidePane(chrome: chrome),
      ),
      NowPlayingViewMode.lyricsOnly => DesktopLyricsOnlyBody(
        key: ValueKey(mode),
        chrome: chrome,
        onShowSplit: onShowSplit,
      ),
      NowPlayingViewMode.coverOnly => NowPlayingCoverOnlyLayout(
        key: ValueKey(mode),
        titleStyle: desktopTitleStyle(context),
        lineStyle: desktopLineStyle(context),
        seekHeight: nowPlayingSeekSlotHeight,
        columnBuilder: column,
      ),
    };
  }

  /// Fades the body; the outgoing one cannot be reached while it goes.
  Widget _transition(Widget child, Animation<double> animation) =>
      FadeTransition(
        opacity: animation,
        child: AnimatedBuilder(
          animation: animation,
          builder: (_, child) {
            final leaving = animation.status == AnimationStatus.reverse;
            return IgnorePointer(
              ignoring: leaving,
              child: ExcludeFocus(excluding: leaving, child: child!),
            );
          },
          child: child,
        ),
      );

  @override
  Widget build(BuildContext context) {
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : desktopBodyFadeDuration;
    return AutoHideRegion(
      controller: chrome,
      child: Column(
        children: [
          AutoHide(
            controller: chrome,
            child: DesktopNowPlayingHeader(
              onClose: onClose,
              mode: mode,
              onCycleMode: onCycleMode,
              chrome: chrome,
            ),
          ),
          Expanded(
            key: bodyKey,
            child: AnimatedSwitcher(
              key: ValueKey(duration),
              duration: duration,
              transitionBuilder: _transition,
              layoutBuilder: (current, previous) => Stack(
                fit: StackFit.expand,
                children: [...previous, ?current],
              ),
              child: _body(context),
            ),
          ),
        ],
      ),
    );
  }
}
