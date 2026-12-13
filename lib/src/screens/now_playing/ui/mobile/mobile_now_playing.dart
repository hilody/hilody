import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show precisionErrorTolerance;
import 'package:flutter/gestures.dart'
    show
        DragStartBehavior,
        kDoubleTapTimeout,
        PointerEvent,
        PointerPanZoomStartEvent,
        VerticalDragGestureRecognizer;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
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
import '../../../../playback/state/playing_cover_colors.dart';
import '../../../../playback/state/playback_settings_providers.dart';
import '../../../../playback/state/playback_providers.dart';
import '../../../../playback/ui/flight_source.dart';
import '../../../../playback/ui/sound/now_playing_sound_bar.dart';
import '../../../../playback/ui/spring_to_rest.dart';
import '../../../../playback/state/track_info_providers.dart';
import '../../../../playback/ui/track_cover.dart';
import '../favorite_button.dart';
import '../now_playing_song_menu.dart';
import '../now_playing_seek_controls.dart';
import '../now_playing_seek_slot.dart';
import 'cover_swiper.dart';
import 'now_playing_button_row.dart';
import 'now_playing_controls.dart';
import 'now_playing_header.dart';
import 'queue_strip.dart'
    show nowPlayingArtistLineHeight, nowPlayingTitleLineHeight;
import 'now_playing_text_styles.dart';

/// Pull of the header, in dp, past which letting go closes the page.
const double nowPlayingCloseDistance = 120;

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
  });

  final VoidCallback onClose;

  /// The Queue button; null leaves it inert.
  final VoidCallback? onQueue;

  /// The lyric line or card: opens the lyrics screen; null leaves it inert.
  final VoidCallback? onOpenLyrics;

  /// The pieces that fly to the queue strip.
  final FlightSource flight;

  @override
  ConsumerState<MobileNowPlaying> createState() => _MobileNowPlayingState();
}

class _MobileNowPlayingState extends ConsumerState<MobileNowPlaying>
    with SingleTickerProviderStateMixin {
  // Unbounded: the spring that brings an unfinished pull back may overshoot.
  late final AnimationController _pull = AnimationController.unbounded(
    vsync: this,
  );

  final _pointers = <int>{};
  Timer? _skipWindow;
  bool _deferred = false;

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
    _skipWindow?.cancel();
    _pull.dispose();
    super.dispose();
  }

  void _pullUpdate(DragUpdateDetails d) {
    _pull.value = (_pull.value + d.delta.dy).clamp(0, double.infinity);
  }

  void _pullEnd(DragEndDetails _) {
    if (_pull.value > nowPlayingCloseDistance) {
      widget.onClose();
    } else {
      animateSpringTo(context, _pull, 0, KSpring.snappy);
    }
  }

  @override
  Widget build(BuildContext context) {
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
    final cover = ref.watch(playingCoverColorsProvider);
    return CoverTintBackground(
      palette: cover.palette,
      loading: cover.isPending,
      child: AnimatedBuilder(
        animation: _pull,
        builder: (context, child) =>
            Transform.translate(offset: Offset(0, _pull.value), child: child),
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
              child: NowPlayingScrollPage(
                lineHidden: hidden || _deferred,
                header: NowPlayingHeader(
                  onClose: widget.onClose,
                  onMore: () => unawaited(
                    openNowPlayingSongMenu(
                      context,
                      closeNowPlaying: widget.onClose,
                    ),
                  ),
                  dragHandle: (child) => Builder(
                    builder: (context) {
                      final position = Scrollable.of(context).position;
                      return RawGestureDetector(
                        behavior: HitTestBehavior.opaque,
                        gestures: {
                          _HeaderPull:
                              GestureRecognizerFactoryWithHandlers<_HeaderPull>(
                                _HeaderPull.new,
                                (pull) => pull
                                  ..position = position
                                  ..dragStartBehavior = DragStartBehavior.down
                                  ..onUpdate = _pullUpdate
                                  ..onEnd = _pullEnd,
                              ),
                        },
                        child: child,
                      );
                    },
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
                  child: NowPlayingLyricLine(onOpenLyrics: widget.onOpenLyrics),
                ),
                card: _Padded(child: LyricsCard(onOpen: widget.onOpenLyrics)),
                below: Column(
                  children: [
                    _Padded(
                      child: Column(
                        children: [
                          _TitleRow(
                            flight: widget.flight,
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
                      child: NowPlayingButtonRow(onQueue: widget.onQueue),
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
}

/// Decide at pointer down. A drag that brings the header back to the top
/// belongs to the scroll view until the user lifts their finger.
class _HeaderPull extends VerticalDragGestureRecognizer {
  late ScrollPosition position;

  // A bounce can leave a positive residue larger than Flutter's rounding error.
  bool get _atTop =>
      position.pixels <=
      position.minScrollExtent + math.max(precisionErrorTolerance, 1e-7);

  @override
  bool isPointerAllowed(PointerEvent event) =>
      _atTop && super.isPointerAllowed(event);

  @override
  bool isPointerPanZoomAllowed(PointerPanZoomStartEvent event) =>
      _atTop && super.isPointerPanZoomAllowed(event);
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
        builder: (context, side) => FlightPieceHost(
          source: flight,
          piece: FlightPiece.cover,
          child: TrackCover(
            art: TrackArt.ofOrNone(loaded),
            size: CoverSize.full,
            dimension: side,
          ),
        ),
      ),
    );
  }
}

class _TitleRow extends StatelessWidget {
  const _TitleRow({
    required this.flight,
    required this.title,
    required this.artist,
    required this.album,
    required this.trackId,
    this.onTap,
  });

  /// The text flies to the queue strip from here; the album and the ♥ hide
  /// with it.
  final FlightSource flight;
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
          builder: (context, settled) => ValueListenableBuilder<bool>(
            valueListenable: flight.hidden,
            builder: (context, hidden, _) {
              final active = settled && !hidden;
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
                  // Gone while the text flies, as the ♥ is.
                  Opacity(
                    opacity: hidden ? 0 : 1,
                    child: al == null
                        ? SizedBox(height: albumExtent)
                        : _OneLine(
                            text: al,
                            style: albumStyle,
                            height: albumExtent,
                            active: active,
                            icon: KIcons.album,
                          ),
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
            // Centred vertically on the three-line block, hidden with the text
            // while the queue sheet flies it. It never sets the height.
            ValueListenableBuilder<bool>(
              valueListenable: flight.hidden,
              builder: (context, hidden, child) =>
                  Opacity(opacity: hidden ? 0 : 1, child: child),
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
  const _RouteSettled({required this.builder});

  final Widget Function(BuildContext context, bool settled) builder;

  @override
  State<_RouteSettled> createState() => _RouteSettledState();
}

class _RouteSettledState extends State<_RouteSettled> {
  Animation<double>? _animation;

  bool get _settled =>
      _animation == null || _animation!.status == AnimationStatus.completed;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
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
  Widget build(BuildContext context) => widget.builder(context, _settled);
}
