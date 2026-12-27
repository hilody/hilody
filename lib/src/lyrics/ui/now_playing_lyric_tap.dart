import 'dart:async';

import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../../foundation/ui/leave_root_pages.dart';
import '../../media/domain/track_id.dart';
import '../../playback/state/now_playing_panel.dart';
import '../state/lyrics_choice_commands.dart';
import '../state/online/search_once_provider.dart';
import '../state/playing_lyrics_providers.dart';
import '../state/track_lyrics_providers.dart';
import 'lyrics_for_track_modal.dart';
import 'lyrics_settings_link.dart';
import 'now_playing_lyric_state.dart';
import 'online/open_lyrics_plugin_store.dart';

final _log = Logger('now_playing_lyric_tap');

/// Runs the taps of one lyrics block of Now Playing (on the page or in the deck).
/// Its State keeps it, so an action that is still going is not started twice.
class LyricTap {
  bool _running = false;
  int? _actedAt;

  /// Does what [shown], the lyrics on screen at the tap, offers. An action
  /// is for the song it was shown for: when another song, or another state of
  /// this one, has come meanwhile, the tap does nothing.
  Future<void> run(
    BuildContext context,
    WidgetRef ref, {
    required PlayingLyrics shown,
    required VoidCallback openLyrics,
  }) async {
    if (_running || _justActed(ref)) return;
    final l10n = AppLocalizations.of(context);
    final target = NowPlayingLyricState.of(l10n, shown).target;
    if (target == LyricTapTarget.none) return;
    if (target == LyricTapTarget.lyricsScreen) return openLyrics();
    final playing = ref.read(playingLyricsProvider);
    final id = playing.trackId;
    if (id == null ||
        id != shown.trackId ||
        NowPlayingLyricState.of(l10n, playing).target != target) {
      return;
    }
    _running = true;
    try {
      switch (target) {
        case LyricTapTarget.none || LyricTapTarget.lyricsScreen:
          break;
        case LyricTapTarget.choice:
          await showLyricsForTrack(context, id, followsPlaying: true);
        case LyricTapTarget.searchOnce:
          _markActed(ref);
          _searchOnce(ref, id, l10n, openLyrics);
        case LyricTapTarget.retry:
          _markActed(ref);
          ref.read(lyricsRetryProvider)(id);
        case LyricTapTarget.settings:
          openLyricsSourcesSettings(context, ref);
        case LyricTapTarget.store:
          openLyricsPluginStore(context, ref);
        case LyricTapTarget.turnOn:
          _markActed(ref);
          await _turnOn(context, ref, id);
      }
    } finally {
      _running = false;
    }
  }

  /// The second tap of a double tap would otherwise hit the row that an
  /// action here has just put in the place of the tapped one.
  bool _justActed(WidgetRef ref) {
    final at = _actedAt;
    if (at == null) return false;
    final since = ref.read(lyricsClockProvider)() - at;
    return since >= 0 && since < kDoubleTapTimeout.inMilliseconds;
  }

  void _markActed(WidgetRef ref) => _actedAt = ref.read(lyricsClockProvider)();

  /// Looks [id] up now. The state changes at once (searching, or the answer
  /// the app still remembers); when it does not, the file of the song could
  /// not be read and the lyrics screen says more.
  void _searchOnce(
    WidgetRef ref,
    TrackId id,
    AppLocalizations l10n,
    VoidCallback openLyrics,
  ) {
    ref.read(lyricsSearchOnceProvider.notifier).add(id);
    final now = NowPlayingLyricState.of(l10n, ref.read(playingLyricsProvider));
    if (now.target == LyricTapTarget.searchOnce) openLyrics();
  }

  /// Back to automatic selection for [id], which also shows a kept online
  /// copy again. A refused write is logged: the row still says "off".
  Future<void> _turnOn(BuildContext context, WidgetRef ref, TrackId id) async {
    try {
      await ref.read(lyricsChoiceCommandsProvider).clear(id);
    } on Object catch (error, stack) {
      _log.warning('turning the lyrics on failed', error, stack);
      return;
    }
    if (!context.mounted || ref.read(playingLyricsProvider).trackId != id) {
      return;
    }
    showAppSnackBar(context, AppLocalizations.of(context).lyricsToastTurnedOn);
  }
}

/// Settings › Lyrics at the online sources; leaves Now Playing.
void openLyricsSourcesSettings(BuildContext context, WidgetRef ref) {
  final router = GoRouter.of(context);
  final panel = ref.read(nowPlayingPanelProvider.notifier);
  fromShell(router, () {
    panel.close();
    router.go(lyricsSourcesSettingsLocation);
  });
}
