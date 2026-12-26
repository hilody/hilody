import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../lyrics/state/playing_lyrics_providers.dart';
import '../../../../lyrics/ui/lyrics_for_track_modal.dart';
import '../../../../lyrics/ui/lyrics_source_button.dart';
import '../../../../lyrics/ui/translation/translate_entry.dart';
import '../../../../library/domain/ask_ai_target.dart';
import '../../../../library/state/track_search_provider.dart';
import '../../../../library/ui/menus/ask_ai_entry.dart';
import '../../../../media/domain/track_id.dart';
import '../../../../playback/state/playback_providers.dart';
import '../../../../playback/state/track_info_providers.dart';
import '../../../../playback/ui/sleep_timer/sleep_timer_entries.dart';
import '../../../../playback/ui/sleep_timer/sleep_timer_modal.dart';
import '../../../../playback/ui/sound/sound_button.dart';
import '../../../../playback/ui/sound/sound_panel.dart';
import '../../../../playback/ui/sound/speed_pill.dart';
import '../favorite_button.dart';
import '../now_playing_playlist_actions.dart';
import '../now_playing_song_menu.dart';
import '../../state/desktop_view.dart';
import 'now_playing_auto_hide.dart';
import 'now_playing_chrome.dart';

/// The name of a view, as the header button's tooltip gives it.
String viewModeName(AppLocalizations l10n, NowPlayingViewMode mode) =>
    switch (mode) {
      NowPlayingViewMode.split => l10n.playbackViewSplit,
      NowPlayingViewMode.lyricsOnly => l10n.playbackViewLyricsOnly,
      NowPlayingViewMode.coverOnly => l10n.playbackViewCoverOnly,
    };

/// Height of the header strip across the top of Now Playing.
const double desktopNowPlayingHeaderHeight = 64;

/// Left: close, the view button (icon = view on screen) | favourite, sleep
/// timer, speed when changed, volume.
/// Right: add to playlist, lyrics source, translate pill, ask AI, more.
/// Shuffle and Repeat are in the track column, not here, and there are no
/// window buttons (they are on the top bar).
///
/// Sound, the ⋮ song menu, sleep timer, lyrics and translate modals pin
/// [chrome] while open.
class DesktopNowPlayingHeader extends ConsumerStatefulWidget {
  const DesktopNowPlayingHeader({
    super.key,
    required this.onClose,
    required this.mode,
    required this.onCycleMode,
    required this.chrome,
  });

  final VoidCallback onClose;

  /// The view on screen: the button shows it and names the next one.
  final NowPlayingViewMode mode;
  final VoidCallback onCycleMode;
  final NowPlayingChrome chrome;

  @override
  ConsumerState<DesktopNowPlayingHeader> createState() =>
      _DesktopNowPlayingHeaderState();
}

class _DesktopNowPlayingHeaderState
    extends ConsumerState<DesktopNowPlayingHeader> {
  /// The ⋮ button: the sleep timer opened from its menu returns focus here.
  final _moreFocus = FocusNode(debugLabel: 'desktop more menu');

  final _soundFocus = FocusNode(debugLabel: 'sound button');
  final _speedFocus = FocusNode(debugLabel: 'speed pill');
  final _soundKey = GlobalKey();
  final _speedKey = GlobalKey();
  bool _soundOpen = false;

  Future<void> _openSound(bool viaKeyboard, {bool speed = false}) async {
    // Capture the global rect once. Resetting speed can remove the anchor.
    final anchor = kAnchorRectOf(speed ? _speedKey : _soundKey);
    if (_soundOpen || anchor == null) return;
    setState(() => _soundOpen = true);
    try {
      await widget.chrome.whilePinned(
        () => showSoundPanel(
          context,
          anchor: anchor,
          viaKeyboard: viaKeyboard,
          returnFocus: speed ? _speedFocus : _soundFocus,
          fallbackFocus: _soundFocus,
        ),
        stillOwned: () => mounted,
      );
    } finally {
      if (mounted) setState(() => _soundOpen = false);
    }
  }

  @override
  void dispose() {
    _soundFocus.dispose();
    _speedFocus.dispose();
    _moreFocus.dispose();
    super.dispose();
  }

  /// Opens the modal with the header pinned. A header that left the tree
  /// meanwhile (Now Playing closed) leaves its controller alone: the screen
  /// disposes it.
  Future<void> _openSleepTimer(BuildContext context, FocusNode returnFocus) =>
      widget.chrome.whilePinned(
        () => showSleepTimer(context, returnFocus: returnFocus),
        stillOwned: () => mounted,
      );

  /// Opens "Lời cho bài này" for the playing song with the header pinned, the
  /// same way as the sleep timer.
  Future<void> _openLyrics() {
    final id = ref.read(playingLyricsProvider).trackId;
    if (id == null) return Future.value();
    return widget.chrome.whilePinned(
      () => showLyricsForTrack(context, id, followsPlaying: true),
      stillOwned: () => mounted,
    );
  }

  /// Opens "Dịch lời" for the playing song with the header pinned, the same
  /// way as the lyrics modal.
  Future<void> _openTranslate(BuildContext context, TrackId id) =>
      widget.chrome.whilePinned(
        () => showTranslateModal(context, id, followsPlaying: true),
        stillOwned: () => mounted,
      );

  @override
  Widget build(BuildContext context) {
    final chrome = widget.chrome;
    final l10n = AppLocalizations.of(context);
    final trackId = ref.watch(
      nowPlayingProvider.select((n) => n.value?.trackId),
    );
    final info = trackId == null
        ? null
        : ref.watch(trackInfoProvider(trackId)).value;
    return SizedBox(
      height: desktopNowPlayingHeaderHeight,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: KSpace.x3),
        child: Row(
          children: [
            KIconButton(
              icon: KIcons.collapse,
              tooltip: l10n.playbackMinimize,
              onPressed: widget.onClose,
            ),
            KIconButton(
              icon: switch (widget.mode) {
                NowPlayingViewMode.split => KIcons.sidebarCover,
                NowPlayingViewMode.lyricsOnly => KIcons.lyrics,
                NowPlayingViewMode.coverOnly => KIcons.image,
              },
              tooltip: l10n.playbackViewSwitchTooltip(
                viewModeName(l10n, widget.mode.next),
              ),
              onPressed: widget.onCycleMode,
            ),
            const SizedBox(
              height: KSpace.x6,
              child: VerticalDivider(width: KSpace.x4),
            ),
            if (trackId != null) FavoriteButton(trackId: trackId),
            // Each pill can ellipsize independently when both are active.
            // Their loose slots keep short labels next to the speaker.
            Expanded(
              child: Row(
                children: [
                  Flexible(
                    child: SleepTimerDesktopEntry(opener: _openSleepTimer),
                  ),
                  Flexible(
                    child: SpeedPill(
                      key: _speedKey,
                      focusNode: _speedFocus,
                      onOpen: (byKey) => _openSound(byKey, speed: true),
                    ),
                  ),
                  Expanded(
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: AutoHidePin(
                        controller: chrome,
                        holdPointer: true,
                        child: SoundButton(
                          key: _soundKey,
                          focusNode: _soundFocus,
                          panelOpen: _soundOpen,
                          onOpen: _openSound,
                          onReveal: (shown) =>
                              shown ? chrome.pin() : chrome.unpin(),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            KIconButton(
              icon: KIcons.playlistAdd,
              tooltip: l10n.playbackAddToPlaylist,
              onPressed: info == null
                  ? null
                  : () => addCurrentToPlaylist(context, info),
            ),
            LyricsSourceButton(
              onOpen: () => unawaited(_openLyrics()),
              onToggle: toggleLyricsOfPlaying(context, ref),
            ),
            // A long translation label must leave room for the speaker.
            // TranslatePill already ellipsizes and exposes the full tooltip.
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 144),
              child: Padding(
                padding: const EdgeInsets.only(left: KSpace.x1),
                child: TranslatePill(opener: _openTranslate),
              ),
            ),
            // Only when the app has the chat (there is no "coming soon" here).
            if (ref.watch(askAiEntryProvider) case final askAi?)
              if (trackId != null &&
                  (ref.watch(aiBlockedTrackProvider(trackId)).value ?? false))
                KIconButton(
                  icon: KIcons.ai,
                  tooltip: l10n.libraryAiNotForSong,
                  // A screen reader hears what the button is, then why not.
                  semanticLabel:
                      '${l10n.libraryMenuAskAiSong}, '
                      '${l10n.libraryAiNotForSong}',
                  onPressed: null,
                )
              else
                KIconButton(
                  icon: KIcons.ai,
                  tooltip: l10n.libraryMenuAskAiSong,
                  onPressed: trackId == null
                      ? null
                      : () =>
                            askAi.ask(context, const AskAiTarget.nowPlaying()),
                ),
            ViaKeyboardTracker(
              builder: (context, viaKeyboard) => KIconButton(
                // reuse-ok: more-button: needs a focusNode, which KMoreButton does not take
                icon: KIcons.moreVert,
                tooltip: l10n.playbackMore,
                focusNode: _moreFocus,
                onPressed: () => unawaited(
                  openNowPlayingSongMenu(
                    context,
                    closeNowPlaying: widget.onClose,
                    chrome: widget.chrome,
                    returnFocus: _moreFocus,
                    viaKeyboard: viaKeyboard(),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
