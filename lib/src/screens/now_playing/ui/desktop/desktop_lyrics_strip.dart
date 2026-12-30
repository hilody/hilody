import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../media/domain/cover_files.dart';
import '../../../../media/domain/track_art.dart';
import '../../../../playback/state/playback_providers.dart';
import '../../../../playback/state/track_info_providers.dart';
import '../../../../playback/ui/play_pause_button.dart';
import '../../../../playback/ui/playback_time_label.dart';
import '../../../../playback/ui/track_cover.dart';
import '../../../../playback/ui/transport_buttons.dart';
import '../../state/desktop_view.dart';
import '../now_playing_seek_slot.dart';
import '../track_navigation.dart';
import 'desktop_side_pane.dart';
import 'desktop_track_column.dart';
import 'now_playing_auto_hide.dart';
import 'now_playing_chrome.dart';

/// The lyrics-only body: the lyrics with the strip over their bottom. The
/// lyrics keep the strip's height free under them for good, so they do not
/// move when the strip fades with the header.
class DesktopLyricsOnlyBody extends StatelessWidget {
  const DesktopLyricsOnlyBody({
    super.key,
    required this.chrome,
    required this.onShowSplit,
  });

  final NowPlayingChrome chrome;

  /// The strip's cover button: back to the split view.
  final VoidCallback onShowSplit;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(
          child: DesktopSidePane(
            chrome: chrome,
            mode: NowPlayingViewMode.lyricsOnly,
            bottomInset: KNowPlayingStrip.heightFor(context),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: AutoHide(
            controller: chrome,
            holdPointer: true,
            excludeWhenHidden: true,
            child: DesktopLyricsStrip(chrome: chrome, onShowSplit: onShowSplit),
          ),
        ),
      ],
    );
  }
}

/// Cover and title, the seek group, then Shuffle, Previous, Play, Next and
/// Repeat: the strip of the lyrics-only view. Not shown without a song.
class DesktopLyricsStrip extends ConsumerWidget {
  const DesktopLyricsStrip({
    super.key,
    required this.chrome,
    required this.onShowSplit,
  });

  final NowPlayingChrome chrome;
  final VoidCallback onShowSplit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trackId = ref.watch(
      nowPlayingProvider.select((n) => n.value?.trackId),
    );
    if (trackId == null) {
      return SizedBox(height: KNowPlayingStrip.heightFor(context));
    }
    return KNowPlayingStrip(
      leading: _CoverButton(onTap: onShowSplit),
      text: const _StripText(),
      elapsed: const PlaybackTimeLabel(followScrub: true),
      seek: const NowPlayingSeekSlot(skinBleed: KStripPlan.timeGap),
      total: const PlaybackTimeLabel(total: true),
      controls: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: KSpace.x1,
        children: [
          const ShuffleButton(iconSize: KIconSize.md),
          const PreviousButton(iconSize: KIconSize.lg, prominent: true),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: KSpace.x1),
            child: PlayPauseButton(
              filled: true,
              iconSize: KIconSize.md,
              size: desktopPlayDiscSize,
            ),
          ),
          const NextButton(iconSize: KIconSize.lg, prominent: true),
          RepeatButton(
            iconSize: KIconSize.md,
            menuAbove: true,
            onMenuOpen: chrome.pinFloating,
            onMenuClose: chrome.unpinFloating,
          ),
        ],
      ),
    );
  }
}

/// The 48 dp cover; it takes the user back to the split view.
class _CoverButton extends ConsumerWidget {
  const _CoverButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final label = AppLocalizations.of(context).playbackViewBackToSplit;
    final info = ref.watch(nowPlayingProvider.select((n) => n.value?.trackId));
    final art = info == null ? null : ref.watch(trackInfoProvider(info)).value;
    // No onTap here: the pressable has it, and a second one would split the
    // button into a named node and a focused one without a name.
    return Semantics(
      button: true,
      label: label,
      child: Tooltip(
        message: label,
        excludeFromSemantics: true,
        child: KPressable(
          radius: KRadius.xs,
          focusRing: true,
          onTap: onTap,
          child: TrackCover(
            art: TrackArt.ofOrNone(art),
            size: CoverSize.thumb,
            dimension: 48,
            radius: KRadius.xs,
          ),
        ),
      ),
    );
  }
}

/// Title (16) over the artists (12), one line each.
class _StripText extends ConsumerWidget {
  const _StripText();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = ref.watch(nowPlayingProvider.select((n) => n.value?.trackId));
    final info = id == null ? null : ref.watch(trackInfoProvider(id)).value;
    final theme = Theme.of(context);
    final artists = info == null ? '' : trackArtistNames(info).join(', ');
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          info?.title ?? '',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleMedium,
        ),
        if (artists.isNotEmpty)
          Text(
            artists,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
      ],
    );
  }
}
