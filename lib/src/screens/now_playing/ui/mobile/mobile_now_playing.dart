import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart'
    show ValueListenable, precisionErrorTolerance, visibleForTesting;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../library/ui/info/open_song_info.dart';
import '../../../../library/ui/menus/menu_presenter.dart';
import '../../../../media/domain/track_id.dart';
import '../../../../media/domain/track_info.dart';
import '../../../../lyrics/domain/lyrics_display_prefs.dart';
import '../../../../lyrics/state/lyrics_cover_side_provider.dart';
import '../../../../lyrics/state/lyrics_settings.dart';
import '../../../../lyrics/state/playing_lyrics_providers.dart';
import '../../../../lyrics/state/translation/translation_settings.dart';
import '../../../../lyrics/ui/now_playing_lyric_line.dart';
import '../../../../media/domain/track_art.dart';
import '../../../../playback/domain/now_playing_cover.dart';
import '../../../../playback/state/cover_top_color_provider.dart';
import '../../../../playback/state/playback_providers.dart';
import '../../../../playback/ui/flight_source.dart';
import '../../../../playback/ui/play_mark_for.dart';
import '../../../../playback/ui/playback_time_row.dart';
import '../../../../playback/ui/playback_waveform_seek_bar.dart';
import '../../../../playback/ui/sound/now_playing_sound_bar.dart';
import '../../../../playback/state/track_info_providers.dart';
import '../../../settings/state/app_color_tint.dart';
import '../../../settings/state/display_settings.dart';
import '../now_playing_song_menu.dart';
import '../now_playing_seek_controls.dart';
import '../now_playing_seek_slot.dart';
import 'cover_swipe.dart';
import 'lyrics_block_hold.dart';
import 'now_playing_arc_column.dart';
import 'now_playing_controls.dart';
import 'now_playing_cover.dart';
import 'now_playing_deck.dart';
import 'now_playing_side_column.dart';
import 'now_playing_title_row.dart';
import 'now_playing_turntable.dart';
import 'queue_strip.dart' show nowPlayingFlightLook;
import 'swipe_neighbours.dart';

final _log = Logger('MobileNowPlaying');

/// Gaps of the block from the title to the sound bar, named once so the
/// column and the height reserved for the cover read the same numbers.
const double _titleSeekGap = KSpace.x2;

/// Height of [NowPlayingSeekControls] on the page: seek band, time row with
/// its gap, controls.
double _seekControlsHeight(BuildContext context) =>
    nowPlayingSeekSlotHeight +
    nowPlayingTimeBlockHeight(context) +
    nowPlayingControlsHeight;

/// Height from the title to the end of the sound bar: title block, seek
/// block, the sound bar with its gaps.
double _reservedBelow(BuildContext context) =>
    NowPlayingTitleRow.heightFor(context) +
    _titleSeekGap +
    _seekControlsHeight(context) +
    NowPlayingSoundBar.blockHeight;

/// The mobile Now Playing page: cover, the line being sung, title, seek,
/// controls and the sound bar over the bottom deck, on the cover's tint. The
/// lyrics stand where the user chose, or in the deck where that has no room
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
    this.statusInk,
    this.beforeNavigate,
  });

  final VoidCallback onClose;

  /// Runs before the page's links and "Go to" rows open their page; null
  /// closes the page ([onClose]).
  final VoidCallback? beforeNavigate;

  /// Opens the queue from the deck; null leaves it inert.
  final VoidCallback? onQueue;

  /// The lyrics: opens the lyrics screen; null leaves it inert.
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

  /// Told which brightness the status bar's icons need over the picture of
  /// the full-bleed cover; null where the page leaves the bar to the theme.
  final ValueNotifier<Brightness?>? statusInk;

  /// Optional test hook wrapping the real [NowPlayingScrollPage] body.
  @visibleForTesting
  static Widget Function(Widget child)? debugBodyWrapper;

  @override
  ConsumerState<MobileNowPlaying> createState() => _MobileNowPlayingState();
}

class _MobileNowPlayingState extends ConsumerState<MobileNowPlaying>
    with SingleTickerProviderStateMixin, LyricsBlockHold {
  /// The sideways swipe on the cover; the title follows it.
  late final _swipe = CoverSwipe(vsync: this);

  /// Keeps the deck's page when it moves between pinned and scrolled.
  final _deckKey = GlobalKey();

  /// The page of the bottom deck, kept while the sideways page has no deck.
  final _deckPage = ValueNotifier<String?>(null);

  /// Whether the last build was the sideways page.
  bool _sideways = false;

  /// Set while records show, so that they may turn.
  final _records = ValueNotifier(false);

  void _showRecords(bool show) {
    if (_records.value == show) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _records.value = show;
    });
  }

  /// The lyrics kind the page last drew.
  NowPlayingLyricsKind _drawn = NowPlayingLyricsKind.card;

  /// Set while the page is scrolled so far that its ground is under the
  /// status bar.
  final _topCovered = ValueNotifier(false);

  /// The colour at the top of the picture last read, kept while the next
  /// song's is being read.
  Color? _top;

  @override
  void initState() {
    super.initState();
    _topCovered.addListener(() => setState(() {}));
  }

  /// Hands [ink] to the host after this frame, which may be laying it out.
  void _report(Brightness? ink) {
    final host = widget.statusInk;
    if (host == null || host.value == ink) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) host.value = ink;
    });
  }

  /// The brightness of the picture's top: its cover's, or the placeholder's.
  Brightness? _pictureTop(TrackId? id, TrackInfo? info) {
    if (id != null) {
      final read = ref.watch(coverTopColorProvider(id));
      if (read.value case final color?) {
        _top = color;
      } else if (!read.isLoading) {
        _top = info == null
            ? null
            : KCoverPlaceholderColors.of(
                TrackArt.ofOrNone(info).seed,
                Theme.of(context).brightness,
              ).fill;
      }
    }
    final top = _top;
    return top == null ? null : ThemeData.estimateBrightnessForColor(top);
  }

  /// The song a tap for its info is waiting for.
  TrackId? _infoWaitFor;

  /// Song info from the title or the deck. A song not read yet gets a short
  /// wait and then says why nothing opens; a tap on it during that wait does
  /// nothing. A song that is over by then opens nothing and says nothing.
  Future<void> _openInfo(TrackId id) async {
    if (_infoWaitFor == id) return;
    _infoWaitFor = id;
    final l10n = AppLocalizations.of(context);
    final wanted = playerStillOpen(context);
    TrackInfo? info;
    var failed = false;
    try {
      info = await ref
          .read(trackInfoProvider(id).future)
          .timeout(menuFallbackLimit);
    } on Object catch (e, s) {
      _log.warning('reading the song for its info failed', e, s);
      failed = true;
    } finally {
      if (_infoWaitFor == id) _infoWaitFor = null;
    }
    if (!mounted || !wanted()) return;
    // Its provider goes with it, which reads as a failure.
    if (ref.read(nowPlayingProvider).value?.trackId != id) return;
    if (info == null) {
      showAppSnackBar(
        context,
        failed ? l10n.libraryInfoLoadFailed : l10n.libraryNotFoundMessage,
      );
      return;
    }
    await openSongInfo(
      context,
      info,
      beforeNavigate: widget.beforeNavigate ?? widget.onClose,
    );
  }

  @override
  ValueListenable<bool>? settledOf(MobileNowPlaying widget) => widget.settled;

  @override
  void dispose() {
    _topCovered.dispose();
    _records.dispose();
    _deckPage.dispose();
    _swipe.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(
      nowPlayingProvider.select((n) => n.value?.entryId),
      (_, _) => _swipe.entryChanged(),
    );
    // Everything full bleed on this page follows from this; the round cover is
    // one of those where it fits.
    final kind = ref.watch(nowPlayingCoverProvider);
    final bleed =
        (kind == NowPlayingCoverKind.bleed ||
            kind == NowPlayingCoverKind.arc ||
            kind == NowPlayingCoverKind.turntable) &&
        NowPlayingBleed.drawnOn(context);
    final disc = kind == NowPlayingCoverKind.disc;
    final trackId = ref.watch(
      nowPlayingProvider.select((n) => n.value?.trackId),
    );
    final info = trackId == null
        ? null
        : ref.watch(trackInfoProvider(trackId)).value;
    final lineHidden = watchLineHidden();
    final picture = bleed ? _pictureTop(trackId, info) : null;
    // Dark icons over a light picture, and the shade that goes with them.
    final ink = picture == Brightness.light
        ? Brightness.dark
        : Brightness.light;
    final scrim = ink == Brightness.light ? Colors.black : Colors.white;
    final topInset = MediaQuery.viewPaddingOf(context).top;
    final overPicture = bleed && topInset > 0;
    // The automatic search runs while the page is open, whether or not a
    // block of it shows the lyrics. Listened to, so a change rebuilds nothing
    // here.
    ref.listen(playingLyricsProvider, (_, _) {});
    final place = switch (ref.watch(lyricsNowPlayingPlaceProvider)) {
      LyricsNowPlayingPlace.card => NowPlayingLyricsKind.card,
      LyricsNowPlayingPlace.cover => NowPlayingLyricsKind.cover,
      LyricsNowPlayingPlace.under => NowPlayingLyricsKind.under,
      LyricsNowPlayingPlace.title => NowPlayingLyricsKind.title,
    };
    final translationSize = ref.watch(translationSizeProvider);
    final lyricsSideUp =
        place == NowPlayingLyricsKind.cover &&
        ref.watch(lyricsCoverSideProvider);
    final tint = watchNowPlayingTint(ref, Theme.of(context).colorScheme);
    void openMenu() => unawaited(
      openNowPlayingSongMenu(
        context,
        closeNowPlaying: widget.beforeNavigate ?? widget.onClose,
        coverSides: _drawn == NowPlayingLyricsKind.cover,
      ),
    );
    final openInfo = trackId == null
        ? null
        : () => unawaited(_openInfo(trackId));
    void openFormat() {
      if (info == null) return;
      unawaited(
        openSongInfo(
          context,
          info,
          group: 'audio',
          beforeNavigate: widget.beforeNavigate ?? widget.onClose,
        ),
      );
    }

    final blockUnderTitle = KPanelFade(
      progress: widget.panelProgress,
      fadeInStart: KPanelFeel.detailFadeInStart,
      fadeOutEnd: KPanelFeel.queueLyricFadeOutEnd,
      child: NowPlayingLyricLine.underTitle(onOpenLyrics: widget.onOpenLyrics),
    );
    Widget titleRow(VoidCallback? onMore, {bool heart = false}) =>
        SwipeNeighbours(
          swipe: _swipe,
          builder: (context, previous, next) => NowPlayingTitleRow(
            flight: widget.flight,
            settled: widget.settled,
            panelProgress: widget.panelProgress,
            swipe: _swipe,
            previous: previous,
            next: next,
            title: info?.title ?? '',
            artist: info?.artist,
            trackId: trackId,
            onMore: onMore,
            heart: heart,
            onTap: openInfo,
          ),
        );
    final soundBar = [
      const SizedBox(height: NowPlayingSoundBar.gap),
      // Reaches past the column of the page on both sides.
      const Padding(
        padding: EdgeInsets.symmetric(
          horizontal: KSpace.x6 - NowPlayingSoundBar.overhang,
        ),
        child: NowPlayingSoundBar(),
      ),
      const SizedBox(height: NowPlayingSoundBar.gap),
    ];
    final round = !bleed || kind != NowPlayingCoverKind.arc
        ? null
        : NowPlayingArcParts(
            textHeight:
                NowPlayingTitleRow.heightFor(context) +
                KSpace.x2 +
                KTimeRow.heightFor(context),
            controlsHeight:
                nowPlayingControlsHeight + NowPlayingSoundBar.blockHeight,
            block: blockUnderTitle,
            text: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                titleRow(null),
                const SizedBox(height: KSpace.x2),
                KPanelFade(
                  progress: widget.panelProgress,
                  fadeInStart: KPanelFeel.detailFadeInStart,
                  fadeOutEnd: KPanelFeel.queueTimeFadeOutEnd,
                  child: PlaybackTimeRow(times: false, onFormat: openFormat),
                ),
              ],
            ),
            column: KPanelFade(
              progress: widget.panelProgress,
              fadeInStart: KPanelFeel.detailFadeInStart,
              child: NowPlayingArcColumn(trackId: trackId, onMore: openMenu),
            ),
            controls: Column(
              children: [
                _Padded(
                  child: SizedBox(
                    height: nowPlayingControlsHeight,
                    child: NowPlayingControls(
                      onSkip: holdForSkip,
                      flight: widget.flight,
                    ),
                  ),
                ),
                ...soundBar,
              ],
            ),
            bar: (context, geometry, onOut) =>
                PlaybackWaveformSeekBar(arc: geometry, onArcOut: onOut),
            coverFlying: widget.flight.hidden,
            panelProgress: widget.panelProgress,
          );
    final sideLayout = nowPlayingSideLayout(
      context,
      columnHeight: NowPlayingSideColumn.heightFor(context),
      bleed: kind == NowPlayingCoverKind.bleed,
    );
    if (_sideways != (sideLayout != null)) {
      _sideways = sideLayout != null;
      // The tree around the cover changes shape, which drops the finger of a
      // swipe without a release.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _swipe.cancel(this.context);
      });
    }
    // The status bar stands over picture and ground alike: the theme's tone.
    final sideScrim = Theme.of(context).brightness == Brightness.dark
        ? Colors.black
        : Colors.white;
    final side = sideLayout == null
        ? null
        : NowPlayingSideParts(
            layout: sideLayout,
            scrim: sideScrim,
            column: NowPlayingSideColumn(
              height: sideLayout.column.height,
              flight: widget.flight,
              panelProgress: widget.panelProgress,
              onClose: widget.onClose,
              onLyrics: widget.onOpenLyrics,
              onQueue: widget.onQueue,
              onMore: openMenu,
              onFormat: openFormat,
              onSkip: holdForSkip,
              title: titleRow(null, heart: true),
            ),
          );
    // What a page with a picture to the top does about the bar.
    void reportTop(bool dark) => _report(
      overPicture && !_topCovered.value
          ? (dark ? Brightness.light : ink)
          : null,
    );
    final turntable = !bleed || kind != NowPlayingCoverKind.turntable
        ? null
        : NowPlayingTurntableParts(
            seekBand: nowPlayingSeekSlotHeight + _titleSeekGap,
            below: Column(
              children: [
                _Padded(
                  child: SizedBox(
                    width: double.infinity,
                    height:
                        nowPlayingTimeBlockHeight(context) +
                        nowPlayingControlsHeight,
                    child: NowPlayingSeekControls(
                      seekSlot: false,
                      discSize: nowPlayingControlsHeight,
                      panelProgress: widget.panelProgress,
                      onFormat: openFormat,
                      controls: NowPlayingControls(
                        onSkip: holdForSkip,
                        flight: widget.flight,
                      ),
                    ),
                  ),
                ),
                ...soundBar,
              ],
            ),
            stage: (context, geometry, drawn) {
              _drawn = drawn;
              final twoSided = drawn == NowPlayingLyricsKind.cover;
              final dark = twoSided && lyricsSideUp;
              // Without a dependency: pausing must not rebuild the page.
              final turner = context
                  .getElementForInheritedWidgetOfExactType<KRecordTurn>()!;
              KRecordTurn turn() => turner.widget as KRecordTurn;
              widget.flight.look = nowPlayingFlightLook(
                Theme.of(context).textTheme,
                label: geometry.record.width * turntableLabelShare,
                turn: () => turn().angle.value,
                paused: () => !turn().turning,
              );
              // The lyrics side covers the record.
              _showRecords(!dark);
              reportTop(dark);
              return _CoverHandle(
                onClose: widget.onClose,
                twoSided: twoSided,
                onOpenLyrics: widget.onOpenLyrics,
                child: NowPlayingTurntableStage(
                  geometry: geometry,
                  flight: widget.flight,
                  swipe: _swipe,
                  onSkip: holdForSkip,
                  twoSided: twoSided,
                  onOpenLyrics: widget.onOpenLyrics,
                  panelProgress: widget.panelProgress,
                  scrim: dark ? Colors.black : scrim,
                ),
              );
            },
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
        // The deck runs under the bottom bar; the page counts it once, from
        // `viewPadding`, which a keyboard does not take away.
        body: SafeArea(
          // Sideways the page counts its margins itself.
          top: !bleed && side == null,
          left: side == null,
          right: side == null,
          bottom: false,
          child: holdPointers(
            child: _wrapBody(
              NowPlayingScrollPage(
                controller: widget.scrollController,
                lineHidden: lineHidden,
                lyrics: place,
                bleed: bleed,
                arc: round,
                turntable: turntable,
                side: side,
                scrim: scrim,
                lyricsSideUp: lyricsSideUp,
                topCovered: _topCovered,
                reservedBelow: _reservedBelow(context),
                cover: (context, budget, drawn) {
                  _drawn = drawn;
                  final twoSided = drawn == NowPlayingLyricsKind.cover;
                  // Its lyrics side is dark whatever the cover.
                  final dark = twoSided && lyricsSideUp;
                  final arc = NowPlayingBleed.maybeOf(context)?.arc;
                  final sideBleed = side?.layout.bleed ?? false;
                  widget.flight.look = nowPlayingFlightLook(
                    Theme.of(context).textTheme,
                    bleed: sideBleed || (bleed && arc == null),
                    fadeAxis: sideBleed ? Axis.horizontal : Axis.vertical,
                    arc: arc,
                    album: disc ? KDiscCover.albumSide(budget) : null,
                    // Without it a flight decodes at the window's width.
                    decodeSize: side?.layout.cover.width,
                    shade: sideBleed
                        ? (topInset > 0 ? sideScrim : null)
                        : !overPicture
                        ? null
                        : dark
                        ? Colors.black
                        : scrim,
                    shadeHeight: topInset * 2,
                  );
                  // The lyrics side covers the record.
                  _showRecords(disc && !dark);
                  reportTop(dark);
                  final Widget handle = _CoverHandle(
                    onClose: widget.onClose,
                    twoSided: twoSided,
                    onOpenLyrics: widget.onOpenLyrics,
                    child: NowPlayingCover(
                      onSkip: holdForSkip,
                      swipe: _swipe,
                      flight: widget.flight,
                      heightBudget: budget,
                      twoSided: twoSided,
                      onOpenLyrics: widget.onOpenLyrics,
                      disc: disc,
                      panelProgress: widget.panelProgress,
                    ),
                  );
                  if (side == null) return handle;
                  // A swiped cover must not pass over the column. The square
                  // box reaches its margin past the cover, the gap to the
                  // column is narrower; the half-window picture ends there.
                  return ClipRect(
                    clipper: _SideSwipeClip(
                      _swipe,
                      inset: side.layout.bleed
                          ? 0
                          : NowPlayingCoverBox.sideMargin / 2 -
                                (side.layout.column.left -
                                    side.layout.cover.right),
                    ),
                    child: handle,
                  );
                },
                lineHeight: NowPlayingLyricLine.heightFor(
                  context,
                  translationSize,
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
                title: _Padded(child: titleRow(openMenu)),
                titleLineHeight: NowPlayingLyricLine.heightFor(
                  context,
                  translationSize,
                  underTitle: true,
                ),
                titleLine: _Padded(child: blockUnderTitle),
                below: Column(
                  children: [
                    _Padded(
                      child: Column(
                        children: [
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
                              onFormat: openFormat,
                              controls: NowPlayingControls(
                                onSkip: holdForSkip,
                                flight: widget.flight,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    ...soundBar,
                  ],
                ),
                deckHeight: KBottomDeck.heightOf(
                  scaler: MediaQuery.textScalerOf(context),
                  bottomInset: 0,
                ),
                cardRow: KBottomDeck.tallRowHeights(
                  scaler: MediaQuery.textScalerOf(context),
                  text: Theme.of(context).textTheme,
                  lyrics: true,
                ),
                blockRow: KBottomDeck.tallRowHeights(
                  scaler: MediaQuery.textScalerOf(context),
                  text: Theme.of(context).textTheme,
                  lyrics: false,
                ),
                roundMin: KBottomDeck.roundLyricsRow(
                  MediaQuery.textScalerOf(context),
                ),
                // Large text needs the room over the cover.
                tallGap: MediaQuery.textScalerOf(context).scale(10) >= 16
                    ? 8
                    : 16,
                deck: (context, drawn, row) => KPanelFade(
                  key: _deckKey,
                  progress: widget.panelProgress,
                  fadeInStart: KPanelFeel.tilesFadeInStart,
                  child: NowPlayingDeck(
                    page: _deckPage,
                    row: row,
                    onQueue: widget.onQueue ?? () {},
                    onInfo: () => openInfo?.call(),
                    lyricsPage:
                        drawn == NowPlayingLyricsKind.card && !lineHidden,
                    onOpenLyrics: widget.onOpenLyrics,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _wrapBody(Widget body) => _Turner(
    flight: widget.flight,
    records: _records,
    child: MobileNowPlaying.debugBodyWrapper?.call(body) ?? body,
  );
}

/// Turns the records of the page: only while sound plays, there is a song and
/// they are what is seen. A flight and the queue stop them where they are.
class _Turner extends ConsumerWidget {
  const _Turner({
    required this.flight,
    required this.records,
    required this.child,
  });

  final FlightSource flight;
  final ValueListenable<bool> records;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playing =
        ref.watch(isPlayingProvider) &&
        !ref.watch(isWaitingForSoundProvider) &&
        ref.watch(hasCurrentTrackProvider);
    return ListenableBuilder(
      listenable: Listenable.merge([flight.hidden, records]),
      child: child,
      builder: (context, child) => KRecordTurner(
        turning: playing,
        seen: records.value && !flight.hidden.value,
        child: child!,
      ),
    );
  }
}

/// The cover as the page's handle: a mouse pull from it collapses the page
/// (the scroll view swallows mouse drags), and a screen reader gets a button
/// that does the same; with [twoSided], named actions that turn the cover and
/// open the lyrics screen.
class _CoverHandle extends ConsumerWidget {
  const _CoverHandle({
    required this.onClose,
    required this.twoSided,
    required this.onOpenLyrics,
    required this.child,
  });

  final VoidCallback onClose;
  final bool twoSided;
  final VoidCallback? onOpenLyrics;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Semantics(
    container: true,
    button: true,
    label: AppLocalizations.of(context).playbackMinimize,
    onTap: onClose,
    customSemanticsActions: !twoSided
        ? null
        : {
            CustomSemanticsAction(
              label: ref.watch(lyricsCoverSideProvider)
                  ? AppLocalizations.of(context).lyricsHideRow
                  : AppLocalizations.of(context).lyricsShowAgain,
            ): () =>
                ref.read(lyricsCoverSideProvider.notifier).turn(),
            CustomSemanticsAction(
              label: AppLocalizations.of(context).lyricsOpenScreen,
            ): ?onOpenLyrics,
          },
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

/// Cuts a swiped cover [inset] short of its box's right edge; a cover at rest
/// keeps its shadow.
class _SideSwipeClip extends CustomClipper<Rect> {
  _SideSwipeClip(this.swipe, {required this.inset}) : super(reclip: swipe);

  final CoverSwipe swipe;
  final double inset;

  /// Past any shadow, so that the other edges cut nothing.
  static const double _free = 1000;

  @override
  Rect getClip(Size size) => Rect.fromLTRB(
    -_free,
    -_free,
    swipe.distance == 0 ? size.width + _free : size.width - inset,
    size.height + _free,
  );

  @override
  bool shouldReclip(_SideSwipeClip old) =>
      old.swipe != swipe || old.inset != inset;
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
