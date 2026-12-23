import 'dart:async';

import 'package:flutter/foundation.dart' show precisionErrorTolerance;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../lyrics/domain/lyrics_status.dart';
import '../../../../lyrics/state/lyrics_cover_side_provider.dart';
import '../../../../lyrics/state/playing_lyrics_providers.dart';
import '../../../../lyrics/ui/lyrics_body.dart';
import '../../../../lyrics/ui/lyrics_searching_view.dart';
import '../../../../lyrics/ui/lyrics_state_view.dart';
import '../../../../lyrics/ui/now_playing_lyric_state.dart';
import '../../../../lyrics/ui/now_playing_lyric_tap.dart';
import '../../../../media/domain/cover_files.dart';
import '../../../../media/domain/track_art.dart';
import '../../../../playback/ui/track_cover.dart';

/// How dark the blurred cover is under the lyrics: enough for 4.5:1 text on a
/// white cover.
const double coverLyricsShade = 0.7;

/// The cover is decoded this small for the lyrics side: drawn at full size it
/// is blurred, once per song and at no cost per frame.
const double _blurDecodeSize = 8;

/// The square of the phone's Now Playing cover with its two sides: [art], or
/// the lyrics over the blurred cover. A tap turns it. On the lyrics side a
/// hold opens the lyrics screen, and a tap that no line or button takes turns
/// back.
class NowPlayingCoverSides extends ConsumerWidget {
  const NowPlayingCoverSides({
    super.key,
    required this.art,
    required this.trackArt,
    required this.side,
    required this.onOpenLyrics,
  });

  final Widget art;
  final TrackArt trackArt;
  final double side;
  final VoidCallback? onOpenLyrics;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lyricsSide = ref.watch(lyricsCoverSideProvider);
    void turn() => ref.read(lyricsCoverSideProvider.notifier).turn();
    return Stack(
      fit: StackFit.expand,
      children: [
        GestureDetector(
          // The named action of the cover speaks for the tap.
          excludeFromSemantics: true,
          onTap: turn,
          child: art,
        ),
        AnimatedSwitcher(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : KMotion.fast,
          // A lyrics side still fading out goes at once when a new one comes:
          // two would share one scroll controller.
          layoutBuilder: (current, previous) => Stack(
            fit: StackFit.expand,
            children: [if (!lyricsSide) ...previous, ?current],
          ),
          child: lyricsSide
              ? GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  excludeFromSemantics: true,
                  onTap: turn,
                  onLongPress: onOpenLyrics,
                  child: _LyricsSide(
                    trackArt: trackArt,
                    side: side,
                    onOpenLyrics: onOpenLyrics,
                  ),
                )
              : null,
        ),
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
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          ExcludeSemantics(
            child: RepaintBoundary(
              child: TrackCover(
                art: widget.trackArt,
                size: CoverSize.full,
                dimension: widget.side,
                decodeSize: _blurDecodeSize,
              ),
            ),
          ),
          ColoredBox(color: dark.scrim.withValues(alpha: coverLyricsShade)),
          DefaultTextStyle.merge(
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
    final message = lyricStateMessage(context, lyrics);
    if (state.searching) {
      return LyricsSearchingView(title: state.text, message: message!);
    }
    final action = state.action;
    final open = widget.onOpenLyrics;
    return KEmpty(
      icon: state.icon ?? KIcons.lyrics,
      title: state.text,
      message: message,
      action: action == null || open == null
          ? null
          : KErrorAction(
              label: action,
              onPressed: () => unawaited(
                _tap.run(context, ref, shown: playing, openLyrics: open),
              ),
            ),
    );
  }
}
