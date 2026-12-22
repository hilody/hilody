import 'dart:async';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../lyrics/state/playing_lyrics_providers.dart';
import '../../../../lyrics/ui/lyrics_body.dart';
import '../../../../lyrics/ui/lyrics_for_track_modal.dart';
import '../../../../playback/state/playback_providers.dart';
import '../../../settings/state/app_color_tint.dart';
import '../now_playing_seek_controls.dart';
import 'lyrics_screen_header.dart';
import 'lyrics_screen_route.dart';
import 'now_playing_controls.dart';

/// The mobile lyrics screen: header, the lyrics, and a footer with the seek
/// bar and the transport buttons, on the cover's tint. It closes with ⌄,
/// Back, a pull down on the header or footer, or a pull down at the top of
/// the lyrics; scrolling the lyrics never closes it. With no track left it
/// closes itself.
class LyricsScreen extends ConsumerStatefulWidget {
  const LyricsScreen({super.key, required this.route});

  final LyricsScreenRoute route;

  @override
  ConsumerState<LyricsScreen> createState() => _LyricsScreenState();
}

class _LyricsScreenState extends ConsumerState<LyricsScreen> {
  final _scroll = KPullScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _close() => closeLyricsScreen(widget.route);

  void _openChoice() {
    final id = ref.read(playingLyricsProvider).trackId;
    if (id == null) return;
    unawaited(showLyricsForTrack(context, id, followsPlaying: true));
  }

  @override
  Widget build(BuildContext context) {
    // No track left (the only entry was removed): nothing to show.
    ref.listen(
      nowPlayingProvider.select(
        (n) => n.hasValue ? n.requireValue.hasTrack : null,
      ),
      (_, hasTrack) {
        if (hasTrack == false) _close();
      },
    );
    final tint = watchNowPlayingTint(ref, Theme.of(context).colorScheme);
    KPullDrag onStart() => KPullPageRoute.startPullOf(context);
    return Semantics(
      scopesRoute: true,
      namesRoute: true,
      explicitChildNodes: true,
      label: AppLocalizations.of(context).playbackLyricsCard,
      onDismiss: _close,
      child: KPullScope(
        onStart: onStart,
        pulling: KPullPageRoute.pullingOf(context),
        child: PrimaryScrollController(
          controller: _scroll,
          automaticallyInheritForPlatforms: const {
            TargetPlatform.android,
            TargetPlatform.iOS,
          },
          child: KPullArea(
            onStart: onStart,
            devices: const {
              PointerDeviceKind.touch,
              PointerDeviceKind.stylus,
              PointerDeviceKind.invertedStylus,
            },
            child: CoverTintBackground(
              palette: tint.palette,
              loading: tint.loading,
              child: Scaffold(
                backgroundColor: Colors.transparent,
                body: SafeArea(
                  child: Column(
                    children: [
                      KPullArea(
                        onStart: onStart,
                        child: LyricsScreenHeader(onClose: _close),
                      ),
                      Expanded(
                        child: LyricsBody(
                          surface: KLyricsSurface.screen,
                          onOpenChoice: _openChoice,
                        ),
                      ),
                      KPullArea(onStart: onStart, child: const _Footer()),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Seek bar, the time row, then `Shuffle · Previous · Play/Pause (56) · Next ·
/// Repeat`.
class _Footer extends StatelessWidget {
  const _Footer();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.fromLTRB(KSpace.x6, KSpace.x2, KSpace.x6, KSpace.x4),
      child: NowPlayingSeekControls(
        discSize: lyricsFooterPlaySize,
        skinBleed: seekSkinBleedPage,
        controls: NowPlayingControls(compact: true),
      ),
    );
  }
}
