import 'dart:async';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../lyrics/state/playing_lyrics_providers.dart';
import '../../../../lyrics/ui/lyrics_body.dart';
import '../../../../lyrics/ui/lyrics_for_track_modal.dart';
import '../../../../playback/state/playback_position_provider.dart';
import '../../../../playback/state/playback_providers.dart';
import '../../../../playback/ui/play_pause_button.dart';
import '../../../../playback/ui/transport_buttons.dart';
import '../../../settings/state/app_color_tint.dart';
import '../now_playing_seek_controls.dart';
import 'lyrics_screen_header.dart';
import 'lyrics_screen_route.dart';
import 'now_playing_controls.dart';

/// The mobile lyrics screen: header, the lyrics, and a footer with the seek
/// bar and the transport buttons, on the cover's tint. On a phone held
/// sideways the buttons stand in a column beside the lyrics over a progress
/// line. It closes with ⌄, Back, a pull down on the header, footer or column,
/// or a pull down at the top of the lyrics; scrolling the lyrics never closes
/// it. With no track left it closes itself.
class LyricsScreen extends ConsumerStatefulWidget {
  const LyricsScreen({super.key, required this.route});

  final LyricsScreenRoute route;

  @override
  ConsumerState<LyricsScreen> createState() => _LyricsScreenState();
}

class _LyricsScreenState extends ConsumerState<LyricsScreen> {
  final _scroll = KPullScrollController();

  /// Whether the last build was the sideways layout.
  bool? _low;

  /// Turning the phone changes the size of plain lyrics: keeps the share that
  /// was scrolled. Synced lyrics keep their own place.
  void _keepPlace(bool low) {
    if (_low == low) return;
    final turned = _low != null;
    _low = low;
    if (!turned || !_scroll.hasClients) return;
    final position = _scroll.position;
    final share = position.maxScrollExtent <= 0
        ? 0.0
        : position.pixels / position.maxScrollExtent;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final after = _scroll.position;
      after.jumpTo(share.clamp(0.0, 1.0) * after.maxScrollExtent);
    });
  }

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
    final low = isLowLandscape(context);
    _keepPlace(low);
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
                // No text field here: the keyboard of a modal over it must
                // not squeeze the page.
                resizeToAvoidBottomInset: false,
                body: SafeArea(
                  maintainBottomViewPadding: true,
                  child: Column(
                    children: [
                      KPullArea(
                        onStart: onStart,
                        child: LyricsScreenHeader(onClose: _close, low: low),
                      ),
                      Expanded(
                        // There upright too: the lyrics keep their place in
                        // the tree, and so their state, when the phone turns.
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: LyricsBody(
                                surface: KLyricsSurface.screen,
                                onOpenChoice: _openChoice,
                              ),
                            ),
                            if (low)
                              KPullArea(
                                onStart: onStart,
                                child: const _SideButtons(),
                              ),
                          ],
                        ),
                      ),
                      if (low)
                        const _Progress()
                      else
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

/// `Previous · Play/Pause · Next` in a column beside the lyrics of a phone held
/// sideways.
class _SideButtons extends StatelessWidget {
  const _SideButtons();

  static const double _width = 80;

  /// Makes each button [kMinInteractiveDimension] both ways.
  static const EdgeInsets _padding = EdgeInsets.all(
    (kMinInteractiveDimension - KIconSize.md) / 2,
  );

  @override
  Widget build(BuildContext context) => SizedBox(
    width: _width,
    // A very low window: the gaps close up first, then the column scrolls.
    child: LayoutBuilder(
      builder: (context, box) {
        const buttons = 3 * kMinInteractiveDimension;
        final column = Column(
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: ((box.maxHeight - buttons) / 2).clamp(0.0, KSpace.x3),
          children: const [
            PreviousButton(prominent: true, padding: _padding),
            PlayPauseButton(
              filled: true,
              iconSize: KIconSize.md,
              size: kMinInteractiveDimension,
            ),
            NextButton(prominent: true, padding: _padding),
          ],
        );
        if (box.maxHeight >= buttons) return column;
        // Not the primary scroller: that one is the lyrics'.
        return SingleChildScrollView(primary: false, child: column);
      },
    ),
  );
}

/// Where the song is, to look at only; alone in watching the position.
class _Progress extends ConsumerWidget {
  const _Progress();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final position = ref.watch(playbackPositionProvider).value;
    final length = position?.seekDuration?.inMilliseconds ?? 0;
    return RepaintBoundary(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          KSpace.x6,
          KSpace.x1,
          KSpace.x6,
          KSpace.x2,
        ),
        child: KProgressLine(
          value: length <= 0 ? 0 : position!.position.inMilliseconds / length,
        ),
      ),
    );
  }
}
