import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart'
    show ValueListenable, precisionErrorTolerance, visibleForTesting;
import 'package:flutter/gestures.dart'
    show PointerDeviceKind, PointerEvent, kDoubleTapTimeout;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart' hide RepeatMode;

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../library/ui/info/open_song_info.dart';
import '../../../../lyrics/state/lyrics_hidden_provider.dart';
import '../../../../lyrics/state/playing_lyrics_providers.dart';
import '../../../../lyrics/state/translation/translation_settings.dart';
import '../../../../lyrics/ui/lyrics_card.dart';
import '../../../../lyrics/ui/now_playing_lyric_line.dart';
import '../../../../media/domain/cover_files.dart';
import '../../../../media/domain/track_art.dart';
import '../../../../media/domain/track_id.dart';
import '../../../../playback/domain/repeat_mode.dart';
import '../../../../playback/state/playback_settings_providers.dart';
import '../../../../playback/state/playback_providers.dart';
import '../../../../playback/ui/flight_source.dart';
import '../../../../playback/ui/sound/now_playing_sound_bar.dart';
import '../../../../playback/state/track_info_providers.dart';
import '../../../../playback/ui/track_cover.dart';
import '../../../settings/state/app_color_tint.dart';
import '../favorite_button.dart';
import '../now_playing_song_menu.dart';
import '../now_playing_seek_controls.dart';
import '../now_playing_seek_slot.dart';
import 'cover_swiper.dart';
import 'now_playing_button_row.dart';
import 'now_playing_controls.dart';
import 'now_playing_header.dart';
import 'queue_strip.dart'
    show
        nowPlayingArtistLineHeight,
        nowPlayingFlightLook,
        nowPlayingTitleLineHeight;
import 'now_playing_text_styles.dart';

/// Gaps of the block from the title to the button row, named once so the
/// column and the height reserved for the cover read the same numbers.
const double _titleSeekGap = KSpace.x2;

/// Gap between the controls and the tiles on a page without the sound bar.
const double _gapWithoutBar = KSpace.x5;

/// How much the cover may shrink below [NowPlayingCoverBox.minSide]: the sound
/// bar and its gaps take this much more than the old gap between the controls
/// and the tiles.
const double _coverGiveUp = NowPlayingSoundBar.blockHeight - _gapWithoutBar;

/// Height of [NowPlayingSeekControls] on the page: seek band, time row with
/// its gap, controls.
double _seekControlsHeight(BuildContext context) =>
    nowPlayingSeekSlotHeight +
    nowPlayingTimeBlockHeight(context) +
    nowPlayingControlsHeight;

/// Height from the title to the end of the button row: title block, seek
/// block, the sound bar with its gaps, button row.
double _reservedBelow(BuildContext context) =>
    _TitleRow.heightFor(context) +
    _titleSeekGap +
    _seekControlsHeight(context) +
    NowPlayingSoundBar.blockHeight +
    nowPlayingButtonRowHeight;

/// The mobile Now Playing page: header, cover, the line being sung, title,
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

class _MobileNowPlayingState extends ConsumerState<MobileNowPlaying> {
  final _pointers = <int>{};
  Timer? _skipWindow;
  bool _deferred = false;
  bool? _frozen;
  bool _wasSettled = true;
  bool _lastLineHidden = false;

  @override
  void initState() {
    super.initState();
    _wasSettled = widget.settled?.value ?? true;
    widget.settled?.addListener(_onSettledChanged);
    if (!_wasSettled) {
      _frozen = ref.read(lyricsBlockHiddenProvider) || _deferred;
    }
  }

  @override
  void didUpdateWidget(MobileNowPlaying old) {
    super.didUpdateWidget(old);
    if (old.settled != widget.settled) {
      old.settled?.removeListener(_onSettledChanged);
      _wasSettled = widget.settled?.value ?? true;
      widget.settled?.addListener(_onSettledChanged);
      if (!_wasSettled && _frozen == null) {
        _frozen = _lastLineHidden;
      } else if (_wasSettled && _frozen != null) {
        _frozen = null;
      }
    }
  }

  void _onSettledChanged() {
    final nowSettled = widget.settled?.value ?? true;
    if (nowSettled == _wasSettled) return;
    _wasSettled = nowSettled;
    if (!nowSettled) {
      _frozen = _lastLineHidden;
    } else if (_frozen != null) {
      if (_frozen == (ref.read(lyricsBlockHiddenProvider) || _deferred)) {
        _frozen = null;
      } else {
        setState(() => _frozen = null);
      }
    }
  }

  void _skip() {
    _skipWindow?.cancel();
    _skipWindow = Timer(kDoubleTapTimeout, _reopen);
  }

  void _release(PointerEvent event) {
    _pointers.remove(event.pointer);
    _reopen();
  }

  void _reopen() {
    if (_deferred && _pointers.isEmpty && _skipWindow?.isActive != true) {
      setState(() => _deferred = false);
    }
  }

  @override
  void dispose() {
    widget.settled?.removeListener(_onSettledChanged);
    _skipWindow?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    widget.flight.look = nowPlayingFlightLook(Theme.of(context).textTheme);
    final trackId = ref.watch(
      nowPlayingProvider.select((n) => n.value?.trackId),
    );
    final info = trackId == null
        ? null
        : ref.watch(trackInfoProvider(trackId)).value;
    // Only an entry change can move the controls under a second tap.
    ref.listen(lyricsHiddenProvider, (previous, current) {
      if (previous == null || current != null) return;
      final playing = ref.read(playingLyricsProvider);
      _deferred =
          (previous.entryId != playing.entryId ||
              previous.trackId != playing.trackId) &&
          (_pointers.isNotEmpty || _skipWindow?.isActive == true);
    });
    final hidden = ref.watch(lyricsBlockHiddenProvider);
    final rawHidden = hidden || _deferred;
    _lastLineHidden = rawHidden;
    final tint = watchNowPlayingTint(ref, Theme.of(context).colorScheme);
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
          child: Listener(
            onPointerDown: (event) => _pointers.add(event.pointer),
            onPointerUp: _release,
            onPointerCancel: _release,
            child: _wrapBody(
              NowPlayingScrollPage(
                controller: widget.scrollController,
                lineHidden: _frozen ?? rawHidden,
                header: NowPlayingHeader(
                  onClose: widget.onClose,
                  onMore: () => unawaited(
                    openNowPlayingSongMenu(
                      context,
                      closeNowPlaying: widget.onClose,
                    ),
                  ),
                  dragHandle: (child) => Builder(
                    builder: (context) => KPullArea(
                      devices: const {PointerDeviceKind.mouse},
                      onStart: () {
                        final p = Scrollable.of(context).position;
                        final scope = KPullScope.maybeOf(context);
                        return scope != null &&
                                p.pixels <=
                                    p.minScrollExtent +
                                        math.max(precisionErrorTolerance, 1e-7)
                            ? scope.start()
                            : KPullDrag.dead;
                      },
                      child: child,
                    ),
                  ),
                ),
                reservedBelow: _reservedBelow(context),
                belowFoldTail: nowPlayingButtonRowHeight,
                cover: (context, budget) => _Cover(
                  onSkip: _skip,
                  flight: widget.flight,
                  heightBudget: budget,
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
                          _TitleRow(
                            flight: widget.flight,
                            settled: widget.settled,
                            panelProgress: widget.panelProgress,
                            title: info?.title ?? '',
                            artist: info?.artist,
                            album: info?.album,
                            trackId: trackId,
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
                                onSkip: _skip,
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

class _Padded extends StatelessWidget {
  const _Padded({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: KSpace.x6),
    child: child,
  );
}

class _Cover extends ConsumerWidget {
  const _Cover({
    required this.flight,
    required this.heightBudget,
    required this.onSkip,
  });
  final VoidCallback onSkip;

  final FlightSource flight;
  final double heightBudget;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final place = ref.watch(
      nowPlayingProvider.select(
        (n) => (n.value?.entryId, n.value?.index, n.value?.length),
      ),
    );
    final (entryId, index, length) = place;
    // Both repeat-all modes wrap the last entry to the first, like Next.
    final repeat = ref.watch(repeatSettingProvider);
    final wraps = repeat.wrapsQueue;
    final trackId = ref.watch(
      nowPlayingProvider.select((n) => n.value?.trackId),
    );
    final loaded = trackId == null
        ? null
        : ref.watch(trackInfoProvider(trackId)).value;
    return CoverSwiper(
      entryId: entryId,
      // Previous wraps to the last entry only in plain repeat all.
      hasPrevious:
          index != null &&
          (index > 0 || (repeat == RepeatMode.all && (length ?? 0) > 1)),
      hasNext:
          index != null &&
          ((wraps && (length ?? 0) > 1) || index < (length ?? 0) - 1),
      onPrevious: () {
        onSkip();
        ref.read(playerControllerProvider).previous();
      },
      onNext: () {
        onSkip();
        ref.read(playerControllerProvider).next();
      },
      heightBudget: heightBudget,
      minSideGiveUp: _coverGiveUp,
      child: NowPlayingCoverBox(
        heightBudget: heightBudget,
        minSideGiveUp: _coverGiveUp,
        wrapCover: (cover) => FlightPieceHost(
          source: flight,
          piece: FlightPiece.cover,
          child: cover,
        ),
        builder: (context, side) => TrackCover(
          art: TrackArt.ofOrNone(loaded),
          size: CoverSize.full,
          dimension: side,
        ),
      ),
    );
  }
}

class _TitleRow extends StatelessWidget {
  const _TitleRow({
    required this.flight,
    this.settled,
    this.panelProgress,
    required this.title,
    required this.artist,
    required this.album,
    required this.trackId,
    this.onTap,
  });

  final FlightSource flight;
  final ValueListenable<bool>? settled;
  final ValueListenable<double>? panelProgress;
  final String title;
  final String? artist;
  final String? album;
  final TrackId? trackId;

  /// Tap on the three-line text block (excluding ♥); null leaves it inert.
  final VoidCallback? onTap;

  /// Height of the three reserved lines at the current text scale.
  static double heightFor(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scaler = MediaQuery.textScalerOf(context);
    return _lineExtent(
          scaler,
          coverTitleStyle(text)?.copyWith(height: nowPlayingTitleLineHeight),
        ) +
        _lineExtent(
          scaler,
          coverArtistStyle(text)?.copyWith(height: nowPlayingArtistLineHeight),
        ) +
        _lineExtent(scaler, coverAlbumStyle(text));
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final scaler = MediaQuery.textScalerOf(context);
    final titleStyle = coverTitleStyle(text)
        ?.copyWith(height: nowPlayingTitleLineHeight);
    final artistStyle = coverArtistStyle(text)?.copyWith(
      height: nowPlayingArtistLineHeight,
      color: scheme.onSurfaceVariant,
    );
    final albumStyle = coverAlbumStyle(text)
        ?.copyWith(color: scheme.onSurfaceVariant);
    // Always three lines high at the current text scale: a song without an
    // artist or an album keeps its empty line, and the ♥ never sets the
    // height, so the seek bar below never moves between songs.
    final titleExtent = _lineExtent(scaler, titleStyle);
    final artistExtent = _lineExtent(scaler, artistStyle);
    final albumExtent = _lineExtent(scaler, albumStyle);
    final a = (artist?.isNotEmpty ?? false) ? artist : null;
    final al = (album?.isNotEmpty ?? false) ? album : null;
    final textBlock = SizedBox(
      width: double.infinity,
      child: Align(
        alignment: AlignmentDirectional.topStart,
        child: _RouteSettled(
          settled: settled,
          builder: (context, isSettled) => ValueListenableBuilder<bool>(
            valueListenable: flight.hidden,
            builder: (context, hidden, _) {
              final active = isSettled && !hidden;
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // The flight's text piece covers only the lines drawn
                  // (the title, plus the artist when there is one): the
                  // flying text centres what it draws in this rect, so
                  // it starts and ends exactly on the title. The empty
                  // artist slot and the album stay outside.
                  FlightPieceHost(
                    source: flight,
                    piece: FlightPiece.text,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _OneLine(
                          text: title,
                          style: titleStyle,
                          height: titleExtent,
                          active: active,
                        ),
                        if (a != null)
                          _OneLine(
                            text: a,
                            style: artistStyle,
                            height: artistExtent,
                            active: active,
                            icon: KIcons.artists,
                          ),
                      ],
                    ),
                  ),
                  if (a == null) SizedBox(height: artistExtent),
                  if (al == null)
                    SizedBox(height: albumExtent)
                  else
                    _OneLine(
                      text: al,
                      style: albumStyle,
                      height: albumExtent,
                      active: active,
                      icon: KIcons.album,
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
    final labelParts = [
      if (title.isNotEmpty) title,
      if (a != null && a.isNotEmpty) a,
      if (al != null && al.isNotEmpty) al,
    ];
    return SizedBox(
      height: titleExtent + artistExtent + albumExtent,
      child: Row(
        children: [
          Expanded(
            child: KPressDim(
              onPressed: onTap,
              radius: KRadius.xs,
              semanticLabel: labelParts.join(', '),
              semanticHint: AppLocalizations.of(context).playbackOpenSongInfo,
              child: textBlock,
            ),
          ),
          if (trackId != null)
            // Centred vertically on the three-line block; never sets the height.
            KPanelFade(
              progress: panelProgress,
              fadeInStart: KPanelFeel.detailFadeInStart,
              child: Align(
                child: FavoriteButton(
                  trackId: trackId!,
                  iconSize: KIconSize.lg,
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Height of one line of [style] (its explicit line height) under [scaler].
  static double _lineExtent(TextScaler scaler, TextStyle? style) =>
      scaler.scale(style?.fontSize ?? _fallbackFontSize) * (style?.height ?? 1);

  static const double _fallbackFontSize = 14;
}

/// One line of text in a box of exactly [height]; a long text scrolls while
/// [active]. An optional leading [icon] stays still while the text scrolls and
/// is ignored by screen readers.
class _OneLine extends StatelessWidget {
  const _OneLine({
    required this.text,
    required this.style,
    required this.height,
    required this.active,
    this.icon,
  });

  final String text;
  final TextStyle? style;
  final double height;
  final bool active;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final label = Align(
      alignment: AlignmentDirectional.centerStart,
      child: KMarqueeText(text, style: style, active: active),
    );
    return SizedBox(
      height: height,
      child: icon == null
          ? label
          : Row(
              children: [
                ExcludeSemantics(
                  child: Icon(icon, size: KIconSize.xs, color: style?.color),
                ),
                const SizedBox(width: KSpace.x1),
                Expanded(child: label),
              ],
            ),
    );
  }
}

/// Tells its builder whether the enclosing route has finished its transition
/// (a missing route or animation counts as finished).
class _RouteSettled extends StatefulWidget {
  const _RouteSettled({this.settled, required this.builder});

  final ValueListenable<bool>? settled;
  final Widget Function(BuildContext context, bool settled) builder;

  @override
  State<_RouteSettled> createState() => _RouteSettledState();
}

class _RouteSettledState extends State<_RouteSettled> {
  Animation<double>? _animation;

  bool get _settled =>
      widget.settled?.value ??
      (_animation == null || _animation!.status == AnimationStatus.completed);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.settled != null) return;
    final next = ModalRoute.of(context)?.animation;
    if (next != _animation) {
      _animation?.removeStatusListener(_onStatus);
      _animation = next?..addStatusListener(_onStatus);
    }
  }

  void _onStatus(AnimationStatus _) {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _animation?.removeStatusListener(_onStatus);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final external = widget.settled;
    if (external != null) {
      return ValueListenableBuilder<bool>(
        valueListenable: external,
        builder: (context, settled, _) => widget.builder(context, settled),
      );
    }
    return widget.builder(context, _settled);
  }
}
