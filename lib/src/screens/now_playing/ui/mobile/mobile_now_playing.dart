import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart'
    show ValueListenable, precisionErrorTolerance, visibleForTesting;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../library/ui/info/open_song_info.dart';
import '../../../../lyrics/state/translation/translation_settings.dart';
import '../../../../lyrics/ui/lyrics_card.dart';
import '../../../../lyrics/ui/now_playing_lyric_line.dart';
import '../../../../playback/state/playback_providers.dart';
import '../../../../playback/ui/flight_source.dart';
import '../../../../playback/ui/sound/now_playing_sound_bar.dart';
import '../../../../playback/state/track_info_providers.dart';
import '../../../settings/state/app_color_tint.dart';
import '../now_playing_song_menu.dart';
import '../now_playing_seek_controls.dart';
import '../now_playing_seek_slot.dart';
import 'lyrics_block_hold.dart';
import 'now_playing_button_row.dart';
import 'now_playing_controls.dart';
import 'now_playing_cover.dart';
import 'now_playing_title_row.dart';
import 'queue_strip.dart' show nowPlayingFlightLook;

/// Gaps of the block from the title to the button row, named once so the
/// column and the height reserved for the cover read the same numbers.
const double _titleSeekGap = KSpace.x2;

/// Height of [NowPlayingSeekControls] on the page: seek band, time row with
/// its gap, controls.
double _seekControlsHeight(BuildContext context) =>
    nowPlayingSeekSlotHeight +
    nowPlayingTimeBlockHeight(context) +
    nowPlayingControlsHeight;

/// Height from the title to the end of the button row: title block, seek
/// block, the sound bar with its gaps, button row.
double _reservedBelow(BuildContext context) =>
    NowPlayingTitleRow.heightFor(context) +
    _titleSeekGap +
    _seekControlsHeight(context) +
    NowPlayingSoundBar.blockHeight +
    nowPlayingButtonRowHeight;

/// The mobile Now Playing page: cover, the line being sung, title,
/// seek, controls, the sound bar and the button row, on the cover's tint.
/// The button row can scroll into view. Where the line has no room,
/// the lyrics card stands under the buttons
/// ([NowPlayingScrollPage] decides). It never watches the whole now-playing
/// value, only narrow selects.
class MobileNowPlaying extends ConsumerStatefulWidget {
  const MobileNowPlaying({
    super.key,
    required this.onClose,
    this.onQueue,
    this.onOpenLyrics,
    required this.flight,
    this.scrollController,
    this.settled,
    this.panelProgress,
  });

  final VoidCallback onClose;

  /// The Queue button; null leaves it inert.
  final VoidCallback? onQueue;

  /// The lyric line or card: opens the lyrics screen; null leaves it inert.
  final VoidCallback? onOpenLyrics;

  /// The pieces that fly between player surfaces.
  final FlightSource flight;

  /// Scroll controller owned by the panel host; null uses the primary one.
  final ScrollController? scrollController;

  /// Whether the enclosing panel is at rest; null falls back to the enclosing
  /// route's animation status.
  final ValueListenable<bool>? settled;

  /// Panel value (0 = mini, 1 = Now Playing, 2 = queue) for staggered fades.
  final ValueListenable<double>? panelProgress;

  /// Optional test hook wrapping the real [NowPlayingScrollPage] body.
  @visibleForTesting
  static Widget Function(Widget child)? debugBodyWrapper;

  @override
  ConsumerState<MobileNowPlaying> createState() => _MobileNowPlayingState();
}

class _MobileNowPlayingState extends ConsumerState<MobileNowPlaying>
    with LyricsBlockHold {
  @override
  ValueListenable<bool>? settledOf(MobileNowPlaying widget) => widget.settled;

  @override
  Widget build(BuildContext context) {
    widget.flight.look = nowPlayingFlightLook(Theme.of(context).textTheme);
    final trackId = ref.watch(
      nowPlayingProvider.select((n) => n.value?.trackId),
    );
    final info = trackId == null
        ? null
        : ref.watch(trackInfoProvider(trackId)).value;
    final lineHidden = watchLineHidden();
    final tint = watchNowPlayingTint(ref, Theme.of(context).colorScheme);
    void openMenu() => unawaited(
      openNowPlayingSongMenu(context, closeNowPlaying: widget.onClose),
    );
    return CoverTintBackground(
      palette: tint.palette,
      loading: tint.loading,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        // The page has no text field; a keyboard of a dialog over it must
        // not resize it (the cover would shrink and the line turn into the
        // card behind the scrim).
        resizeToAvoidBottomInset: false,
        // The bottom bar stays counted while a keyboard covers it (the
        // insets then replace `padding.bottom`), so the cover keeps its size.
        body: SafeArea(
          maintainBottomViewPadding: true,
          child: holdPointers(
            child: _wrapBody(
              NowPlayingScrollPage(
                controller: widget.scrollController,
                lineHidden: lineHidden,
                reservedBelow: _reservedBelow(context),
                belowFoldTail: nowPlayingButtonRowHeight,
                cover: (context, budget) => _CoverHandle(
                  onClose: widget.onClose,
                  child: NowPlayingCover(
                    onSkip: holdForSkip,
                    flight: widget.flight,
                    heightBudget: budget,
                  ),
                ),
                lineHeight: NowPlayingLyricLine.heightFor(
                  context,
                  ref.watch(translationSizeProvider),
                ),
                line: _Padded(
                  child: KPanelFade(
                    progress: widget.panelProgress,
                    fadeInStart: KPanelFeel.detailFadeInStart,
                    fadeOutEnd: KPanelFeel.queueLyricFadeOutEnd,
                    child: NowPlayingLyricLine(
                      onOpenLyrics: widget.onOpenLyrics,
                    ),
                  ),
                ),
                card: _Padded(child: LyricsCard(onOpen: widget.onOpenLyrics)),
                below: Column(
                  children: [
                    _Padded(
                      child: Column(
                        children: [
                          NowPlayingTitleRow(
                            flight: widget.flight,
                            settled: widget.settled,
                            panelProgress: widget.panelProgress,
                            title: info?.title ?? '',
                            artist: info?.artist,
                            trackId: trackId,
                            onMore: openMenu,
                            onTap: info == null
                                ? null
                                : () => unawaited(
                                    openSongInfo(
                                      context,
                                      info,
                                      beforeNavigate: widget.onClose,
                                    ),
                                  ),
                          ),
                          const SizedBox(height: _titleSeekGap),
                          // A fixed size: the bar and the time lay out again
                          // on every playback tick, and that stops here
                          // instead of going through the whole page.
                          SizedBox(
                            width: double.infinity,
                            height: _seekControlsHeight(context),
                            child: NowPlayingSeekControls(
                              discSize: nowPlayingControlsHeight,
                              panelProgress: widget.panelProgress,
                              skinBleed: seekSkinBleedPage,
                              // Always given: this page has no play strip,
                              // not even while a new song's info loads.
                              onFormat: () {
                                if (info == null) return;
                                unawaited(
                                  openSongInfo(
                                    context,
                                    info,
                                    group: 'audio',
                                    beforeNavigate: widget.onClose,
                                  ),
                                );
                              },
                              controls: NowPlayingControls(
                                onSkip: holdForSkip,
                                flight: widget.flight,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: NowPlayingSoundBar.gap),
                    // Reaches past the column of the tiles on both sides.
                    const Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: KSpace.x6 - NowPlayingSoundBar.overhang,
                      ),
                      child: NowPlayingSoundBar(),
                    ),
                    const SizedBox(height: NowPlayingSoundBar.gap),
                    _Padded(
                      child: KPanelFade(
                        progress: widget.panelProgress,
                        fadeInStart: KPanelFeel.tilesFadeInStart,
                        child: NowPlayingButtonRow(onQueue: widget.onQueue),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _wrapBody(Widget body) =>
      MobileNowPlaying.debugBodyWrapper?.call(body) ?? body;
}

/// The cover as the page's handle: a mouse pull from it collapses the page
/// (the scroll view swallows mouse drags), and a screen reader gets a button
/// that does the same.
class _CoverHandle extends StatelessWidget {
  const _CoverHandle({required this.onClose, required this.child});

  final VoidCallback onClose;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: true,
    label: AppLocalizations.of(context).playbackMinimize,
    onTap: onClose,
    child: KPullArea(
      devices: const {PointerDeviceKind.mouse},
      onStart: () {
        final p = Scrollable.of(context).position;
        final scope = KPullScope.maybeOf(context);
        return scope != null &&
                p.pixels <=
                    p.minScrollExtent + math.max(precisionErrorTolerance, 1e-7)
            ? scope.start()
            : KPullDrag.dead;
      },
      child: child,
    ),
  );
}

class _Padded extends StatelessWidget {
  const _Padded({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: KSpace.x6),
    child: child,
  );
}
