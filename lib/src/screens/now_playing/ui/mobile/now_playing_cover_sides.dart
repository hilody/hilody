import 'dart:async';

import 'package:flutter/foundation.dart' show precisionErrorTolerance;
import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../lyrics/domain/lyrics_status.dart';
import '../../../../lyrics/state/lyrics_cover_side_provider.dart';
import '../../../../lyrics/state/playing_lyrics_providers.dart';
import '../../../../lyrics/ui/lyrics_body.dart';
import '../../../../lyrics/ui/lyrics_spinner.dart';
import '../../../../lyrics/ui/lyrics_text_styles.dart';
import '../../../../lyrics/ui/lyrics_state_view.dart';
import '../../../../lyrics/ui/now_playing_lyric_state.dart';
import '../../../../lyrics/ui/now_playing_lyric_tap.dart';
import '../../../../media/domain/cover_files.dart';
import '../../../../media/domain/track_art.dart';
import '../../../../playback/ui/track_cover.dart';

/// How dark the blurred cover is under the lyrics: enough for 4.5:1 text on a
/// white cover.
const double coverLyricsShade = 0.7;

const double _blurSigma = 14;

/// Keeps a line that is not sung at 3 : 1 on a white cover under the shade.
const double _unsungAlpha = 0.55;

/// The square of the phone's Now Playing cover with its two sides: [art], or
/// the lyrics over the blurred cover. A tap turns it. On the lyrics side a
/// hold opens the lyrics screen, and a tap that no line or button takes turns
/// back.
class NowPlayingCoverSides extends ConsumerStatefulWidget {
  const NowPlayingCoverSides({
    super.key,
    required this.art,
    required this.trackArt,
    required this.side,
    required this.onOpenLyrics,
    this.lyricsClip,
  });

  /// Cuts the lyrics side where the box around it does not.
  final BorderRadius? lyricsClip;

  final Widget art;
  final TrackArt trackArt;
  final double side;
  final VoidCallback? onOpenLyrics;

  @override
  ConsumerState<NowPlayingCoverSides> createState() =>
      _NowPlayingCoverSidesState();
}

class _NowPlayingCoverSidesState extends ConsumerState<NowPlayingCoverSides> {
  /// Running just after a tap turned the cover: the second tap of a double
  /// tap must not reach what has come under the finger.
  Timer? _justTurned;

  /// Whether the lyrics are moving, and whether they were when the finger went
  /// down: such a tap is about the scroll, never a turn.
  bool _moving = false;
  bool _downWhileMoving = false;

  @override
  void dispose() {
    _justTurned?.cancel();
    super.dispose();
  }

  void _turn() {
    ref.read(lyricsCoverSideProvider.notifier).turn();
    setState(() {
      _justTurned = Timer(
        kDoubleTapTimeout,
        () => setState(() => _justTurned = null),
      );
    });
  }

  bool _onScroll(ScrollNotification notification) {
    if (notification is ScrollStartNotification) {
      _moving = true;
    } else if (notification is ScrollEndNotification) {
      // The touch that stops a scroll ends it before this widget hears the
      // same touch: forget the motion only after that.
      scheduleMicrotask(() => _moving = false);
    }
    return false;
  }

  /// On the round cover the lyrics, and what listens on them, stop above the
  /// seek bar's touch band: a hold or a scroll there would take its finger.
  /// The ground still fills the cover, and a tap under the lyrics turns it
  /// through the art behind.
  Widget _overArc(BuildContext context, Widget lyrics) {
    final bleed = NowPlayingBleed.maybeOf(context);
    if (bleed?.arc == null) return lyrics;
    return Stack(
      fit: StackFit.expand,
      children: [
        IgnorePointer(
          child: CoverLyricsGround(art: widget.trackArt, side: widget.side),
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          bottom: bleed!.bottomInset,
          child: lyrics,
        ),
      ],
    );
  }

  Widget _clipped(Widget lyrics) => widget.lyricsClip == null
      ? lyrics
      : ClipRRect(borderRadius: widget.lyricsClip!, child: lyrics);

  @override
  Widget build(BuildContext context) {
    final lyricsSide = ref.watch(lyricsCoverSideProvider);
    return AbsorbPointer(
      absorbing: _justTurned != null,
      child: Stack(
        fit: StackFit.expand,
        children: [
          GestureDetector(
            // The named action of the cover speaks for the tap.
            excludeFromSemantics: true,
            onTap: _turn,
            child: widget.art,
          ),
          AnimatedSwitcher(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : KMotion.fast,
            // A lyrics side still fading out goes at once when a new one
            // comes, so only one of them plays along.
            layoutBuilder: (current, previous) => Stack(
              fit: StackFit.expand,
              children: [if (!lyricsSide) ...previous, ?current],
            ),
            child: lyricsSide
                // Apart from the cover's button, which would read the lyrics
                // as part of its name.
                ? _clipped(
                    _overArc(
                      context,
                      Semantics(
                        container: true,
                        explicitChildNodes: true,
                        child: Listener(
                          onPointerDown: (_) => _downWhileMoving = _moving,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            excludeFromSemantics: true,
                            onTap: () {
                              if (!_downWhileMoving) _turn();
                            },
                            onLongPress: widget.onOpenLyrics,
                            child: NotificationListener<ScrollNotification>(
                              onNotification: _onScroll,
                              child: _LyricsSide(
                                trackArt: widget.trackArt,
                                side: widget.side,
                                onOpenLyrics: widget.onOpenLyrics,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  )
                : null,
          ),
        ],
      ),
    );
  }
}

/// What the lyrics stand on: the cover, blurred and darkened.
class CoverLyricsGround extends StatelessWidget {
  const CoverLyricsGround({super.key, required this.art, required this.side});

  final TrackArt art;
  final double side;

  @override
  Widget build(BuildContext context) {
    final dark = hilodyColorScheme(
      Theme.of(context).colorScheme.primary,
      Brightness.dark,
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeSemantics(
          child: TrackCover(
            art: art,
            size: CoverSize.full,
            dimension: side,
            blurSigma: _blurSigma,
          ),
        ),
        ColoredBox(color: dark.scrim.withValues(alpha: coverLyricsShade)),
      ],
    );
  }
}

class _LyricsSide extends StatefulWidget {
  const _LyricsSide({
    required this.trackArt,
    required this.side,
    required this.onOpenLyrics,
  });

  final TrackArt trackArt;
  final double side;
  final VoidCallback? onOpenLyrics;

  @override
  State<_LyricsSide> createState() => _LyricsSideState();
}

class _LyricsSideState extends State<_LyricsSide> {
  /// The lyrics' own: the page's controller drives the panel and takes one
  /// position only.
  final _scroll = KPullScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context);
    final dark = hilodyColorScheme(base.colorScheme.primary, Brightness.dark);
    final outer = KPullScope.maybeOf(context);
    // Full bleed: the text stays out of the status bar and above the fade.
    final bleed = NowPlayingBleed.maybeOf(context);
    final inset = bleed == null
        ? EdgeInsets.zero
        : EdgeInsets.only(
            top: bleed.topInset,
            bottom: bleed.arc == null ? bleed.bottomInset : 0,
          );
    // A pull down at the top of the lyrics collapses the page, when the page
    // itself has nothing left to scroll back.
    KPullDrag onStart() {
      final page = Scrollable.maybeOf(context)?.position;
      final atTop =
          page == null ||
          page.pixels <= page.minScrollExtent + precisionErrorTolerance;
      return outer != null && atTop ? outer.start() : KPullDrag.dead;
    }

    return Theme(
      data: base.copyWith(
        colorScheme: dark,
        textTheme: base.textTheme.apply(
          bodyColor: dark.onSurface,
          displayColor: dark.onSurface,
        ),
        iconTheme: base.iconTheme.copyWith(color: dark.onSurfaceVariant),
        extensions: [
          ...base.extensions.values,
          const LyricsDimFloor(_unsungAlpha),
        ],
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (bleed?.arc == null)
            CoverLyricsGround(art: widget.trackArt, side: widget.side),
          Padding(
            padding: inset,
            child: DefaultTextStyle.merge(
              style: TextStyle(color: dark.onSurface),
              // The box is inside the page: the system bar is not its own.
              child: MediaQuery.removePadding(
                context: context,
                removeBottom: true,
                child: KPullScope(
                  onStart: onStart,
                  pulling: outer?.pulling,
                  child: PrimaryScrollController(
                    controller: _scroll,
                    automaticallyInheritForPlatforms: const {
                      TargetPlatform.android,
                      TargetPlatform.iOS,
                    },
                    child: _CoverLyrics(onOpenLyrics: widget.onOpenLyrics),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The lyrics of the playing song, or what their state says with its action.
class _CoverLyrics extends ConsumerStatefulWidget {
  const _CoverLyrics({required this.onOpenLyrics});

  final VoidCallback? onOpenLyrics;

  @override
  ConsumerState<_CoverLyrics> createState() => _CoverLyricsState();
}

class _CoverLyricsState extends ConsumerState<_CoverLyrics> {
  final _tap = LyricTap();

  @override
  Widget build(BuildContext context) {
    final playing = ref.watch(playingLyricsProvider);
    final lyrics = playing.lyrics;
    if (lyrics is LyricsShown) {
      return const LyricsBody(surface: KLyricsSurface.cover);
    }
    final state = NowPlayingLyricState.of(
      AppLocalizations.of(context),
      playing,
    );
    if (state.text.isEmpty) return const SizedBox.expand();
    final action = state.action;
    final open = widget.onOpenLyrics;
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    return KCompactState(
      mark: state.searching
          ? Padding(
              padding: const EdgeInsets.all(KSpace.x1),
              child: LyricsSpinner(
                size: KCompactState.markSize - KSpace.x2,
                strokeWidth: 3,
                color: color,
                label: state.text,
              ),
            )
          : Icon(
              state.icon ?? KIcons.lyrics,
              size: KCompactState.markSize,
              color: color,
            ),
      title: state.text,
      message: lyricStateMessage(context, lyrics),
      actionLabel: action,
      onAction: action == null || open == null
          ? null
          : () => unawaited(
              _tap.run(context, ref, shown: playing, openLyrics: open),
            ),
    );
  }
}
