import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../lyrics/state/playing_lyrics_providers.dart';
import '../../../../lyrics/ui/lyrics_body.dart';
import '../../../../lyrics/ui/lyrics_for_track_modal.dart';
import '../../state/desktop_view.dart';
import 'now_playing_chrome.dart';

/// Lyrics column of the desktop Now Playing. In the split view it is titled
/// like a tab but has no other tab (the queue lives in the shell's right
/// panel); in the lyrics-only view it has no tab bar, bigger lines and wider
/// margins, and leaves [bottomInset] free under the lyrics for the strip.
///
/// [mode] is the view this pane belongs to, not the current one: a pane that
/// is fading out keeps its own look.
class DesktopSidePane extends ConsumerWidget {
  const DesktopSidePane({
    super.key,
    required this.chrome,
    this.mode = NowPlayingViewMode.split,
    this.bottomInset = 0,
  });

  final NowPlayingChrome chrome;

  final NowPlayingViewMode mode;

  /// Height kept free under the lyrics. It stays when the strip hides, so the
  /// lyrics never jump.
  final double bottomInset;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final split = mode == NowPlayingViewMode.split;
    return Column(
      children: [
        if (split)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 12, 0),
            child: SizedBox(
              height: 48,
              child: Align(
                alignment: Alignment.centerLeft,
                child: DefaultTabController(
                  length: 1,
                  child: TabBar(
                    isScrollable: true,
                    tabAlignment: TabAlignment.start,
                    dividerColor: Colors.transparent,
                    tabs: [Tab(text: l10n.playbackTabLyrics)],
                  ),
                ),
              ),
            ),
          ),
        Expanded(
          child: Padding(
            padding: EdgeInsets.only(bottom: bottomInset),
            child: LyricsBody(
              surface: KLyricsSurface.tab,
              coverColumnShown: split,
              onOpenChoice: () {
                final id = ref.read(playingLyricsProvider).trackId;
                if (id == null) return;
                unawaited(
                  chrome.whilePinned(
                    () => showLyricsForTrack(context, id, followsPlaying: true),
                    stillOwned: () => context.mounted,
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}
