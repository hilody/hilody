import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../foundation/ui/leave_root_pages.dart';
import '../../../library/domain/ask_ai_target.dart';
import '../../../library/state/track_search_provider.dart';
import '../../../library/ui/menus/ask_ai_entry.dart';
import '../../../library/ui/menus/menu_action_runner.dart';
import '../../../library/ui/menus/menu_items.dart';
import '../../../library/ui/menus/menu_layout.dart';
import '../../../library/ui/menus/menu_model.dart';
import '../../../library/ui/menus/menu_page_presenter.dart';
import '../../../library/ui/menus/menu_presenter.dart';
import '../../../library/ui/menus/menu_renderer.dart';
import '../../../library/ui/menus/open_menu.dart';
import '../../../library/ui/menus/song_lyrics_entry.dart';
import '../../../lyrics/state/lyrics_cover_side_provider.dart';
import '../../../lyrics/state/lyrics_hidden_provider.dart';
import '../../../lyrics/state/lyrics_settings.dart';
import '../../../lyrics/state/playing_lyrics_providers.dart';
import '../../../lyrics/ui/lyrics_for_track_modal.dart';
import '../../../lyrics/ui/lyrics_place_names.dart';
import '../../../lyrics/ui/translation/translate_entry.dart';
import '../../../lyrics/ui/translation/translate_labels.dart';
import '../../../media/domain/track_info.dart';
import '../../../online/ui/match/change_version.dart';
import '../../../playback/state/now_playing_panel.dart';
import '../../../playback/state/playback_providers.dart';
import '../../../playback/state/sleep_estimates.dart';
import '../../../playback/state/sleep_timer_provider.dart';
import '../../../playback/state/track_info_providers.dart';
import '../../../playback/ui/sleep_timer/sleep_timer_modal.dart';
import '../../../playback/ui/sleep_timer/sleep_timer_texts.dart';
import '../../settings/ui/appearance/now_playing_settings_page.dart';
import 'desktop/now_playing_chrome.dart';

final _log = Logger('NowPlayingSongMenu');

/// A second tap during that wait opens nothing.
bool _opening = false;

/// Opens the playing song's menu with timer and lyrics tiles. Phones
/// also show the visibility and placement controls for lyrics.
/// On mobile an app with a chat also gets "Ask AI" there, for every kind of
/// song, in place of the song menu's own ask row.
///
/// The menu keeps the song it was opened for, even if the queue moves on while
/// it is open. It always opens: without the song's data (not in the library,
/// removed, nothing playing, a failed or slow read) it holds only the rows
/// that need none. [closeNowPlaying] closes Now Playing before a
/// "Go to" row opens its page. [chrome] (desktop) keeps the header shown for
/// as long as the menu, and any dialog opened from it, is up, whichever way it
/// ends; [returnFocus] gets focus back when the sleep timer closes.
///
/// The lyrics tile follows the playing song at tap time. With nothing
/// playing it shows the "not in your library" toast.
///
/// Never throws: callers fire it with `unawaited`, so any failure is logged and
/// shown as the "could not load" toast here.
Future<void> openNowPlayingSongMenu(
  BuildContext context, {
  VoidCallback? closeNowPlaying,
  NowPlayingChrome? chrome,
  FocusNode? returnFocus,
  bool viaKeyboard = false,
  bool coverSides = false,
}) async {
  Future<void> open() => _open(
    context,
    closeNowPlaying: closeNowPlaying,
    returnFocus: returnFocus,
    viaKeyboard: viaKeyboard,
    keyHints: chrome != null,
    coverSides: coverSides,
  );
  final root = Navigator.of(context, rootNavigator: true).context;
  final l10n = AppLocalizations.of(context);
  try {
    if (chrome == null) {
      await open();
    } else {
      // A header that left the tree meanwhile (Now Playing closed) leaves the
      // controller alone: the screen disposes it.
      await chrome.whilePinned(open, stillOwned: () => context.mounted);
    }
  } on Object catch (e, s) {
    _log.severe('the Now Playing song menu failed', e, s);
    if (root.mounted) showAppSnackBar(root, l10n.libraryMenuLoadFailed);
  }
}

/// Asked after a read: is the player the tap came from still up? A collapsed
/// one wants nothing over what is behind it.
bool Function() playerStillOpen(BuildContext context) {
  final container = ProviderScope.containerOf(context, listen: false);
  final wasOpen = container.read(nowPlayingPanelProvider).open;
  return () =>
      context.mounted &&
      (!wasOpen || container.read(nowPlayingPanelProvider).open);
}

Future<void> _open(
  BuildContext context, {
  required VoidCallback? closeNowPlaying,
  required FocusNode? returnFocus,
  required bool viaKeyboard,
  required bool keyHints,
  required bool coverSides,
}) async {
  if (_opening) return;
  final container = ProviderScope.containerOf(context, listen: false);
  final l10n = AppLocalizations.of(context);
  final texts = SleepTimerTexts.of(context);
  final wanted = playerStillOpen(context);

  TrackInfo? info;
  _opening = true;
  try {
    final id = container.read(nowPlayingProvider).value?.trackId;
    info = id == null
        ? null
        // A failing read is retried for about 38 s: do not wait for it.
        : await container
              .read(trackInfoProvider(id).future)
              .timeout(menuFallbackLimit);
  } on Object catch (e, s) {
    _log.warning('reading the playing song failed', e, s);
  } finally {
    _opening = false;
  }
  if (!context.mounted || !wanted()) return;

  // A "Go to" row closes Now Playing first: focus must not go back then.
  var navigated = false;
  final VoidCallback? beforeNavigate = closeNowPlaying == null
      ? null
      : beforeBoth(() => navigated = true, closeNowPlaying);
  // Desktop has its own button in the header.
  final askAi = keyHints ? null : container.read(askAiEntryProvider);
  var aiBlocked = false;
  if (askAi != null && info != null) {
    try {
      aiBlocked = await allBlockedFromAi(
        container.read(aiSourceFilterProvider),
        [info.id.value],
      );
    } on Object catch (e, s) {
      // The row stays: the send itself refuses a blocked song.
      _log.warning('reading whether the song is for the AI failed', e, s);
    }
    if (!context.mounted || !wanted()) return;
  }
  final sleepLabel = _SleepTimerLabel(container, texts);
  final factless = <MenuItemSpec>[
    MenuItemSpec(
      MenuItemId.sleepTimer,
      icon: KIcons.sleepTimer,
      title: l10n.playbackSleepTimer,
      liveTitle: sleepLabel,
      liveTileLabel: sleepLabel.tile,
      tileActive: sleepLabel.active,
      action: MenuAction.runOver((ctx) => showSleepTimer(ctx, stacked: true)),
    ),
    if (askAi != null)
      MenuItemSpec(
        MenuItemId.ai,
        icon: KIcons.ai,
        title: l10n.playbackAskAi,
        subtitle: aiBlocked ? l10n.libraryAiNotForSong : null,
        enabled: !aiBlocked,
        action: MenuAction.run(
          (ctx) => askAi.ask(ctx, const AskAiTarget.nowPlaying()),
        ),
      ),
    // One row for the lyrics of the phone's page: none with nothing playing.
    // With the lyrics on the cover the row turns it instead.
    if (coverSides) ...[
      if (container.read(playingLyricsProvider).trackId != null)
        _turnCoverRow(l10n, container),
    ] else if (!keyHints)
      if (container.read(lyricsBlockHiddenProvider))
        showLyricsRow(l10n, container.read(lyricsHiddenProvider.notifier).show)
      else if (container.read(playingLyricsProvider).trackId != null)
        hideLyricsRow(l10n, (ctx) => _hideLyrics(ctx, container)),
  ];
  // Desktop has no such setting.
  final placeRow = keyHints
      ? null
      : lyricsPlaceRow(
          l10n,
          lyricsPlaceName(l10n, container.read(lyricsNowPlayingPlaceProvider)),
          _openLyricsPlace,
        );
  MenuSpec shortMenu() => MenuSpec(
    header: const MenuHeader(image: MenuImage.tile, title: ''),
    groups: [
      [...factless, ?placeRow],
    ],
  );
  _TranslateSubtitle? translate;
  try {
    if (info == null) {
      await _openFactless(
        context,
        shortMenu(),
        viaKeyboard: viaKeyboard,
        cleanup: sleepLabel.stopWatching,
        onMenuDisposed: sleepLabel.dispose,
      );
      return;
    }
    // A version of a view-only source's song can be swapped from here.
    final version = await playingVersionMenu(container, l10n, info);
    if (!context.mounted || !wanted()) return;
    final translateSubtitle = translate = _TranslateSubtitle(container, l10n);
    // "Listen on another source" swaps the entry that plays now.
    final playing = container.read(nowPlayingProvider).value;
    await openSongMenu(
      context,
      info,
      queueEntryId: playing?.trackId == info.id ? playing?.entryId : null,
      viaKeyboard: viaKeyboard,
      beforeNavigate: beforeNavigate,
      stillWanted: wanted,
      fallback: () {
        translateSubtitle.stopWatching();
        return shortMenu();
      },
      selectRow: false,
      kind: MenuKind.nowPlaying,
      askRow: askAi == null,
      headerNote: version?.headerNote,
      tailGroup: [?version?.row],
      // The lyrics tile follows the playing song, as the source button does.
      openLyrics: container.read(songLyricsEntryProvider) == null
          ? null
          : (ctx) => _openLyricsOfPlaying(
              ctx,
              container,
              beforeNavigate: beforeNavigate,
            ),
      leadingGroup: [
        ...factless,
        MenuItemSpec(
          MenuItemId.translate,
          icon: KIcons.language,
          title: l10n.playbackTranslateLyrics,
          subtitle: translateSubtitle.value,
          liveSubtitle: translateSubtitle,
          // Desktop only: the `T` key toggles translation there.
          shortcut: keyHints ? 'T' : null,
          // Dimmed while the playing song has no lyrics.
          enabled: container.read(translateMenuAvailableProvider),
          action: MenuAction.runOver(
            (ctx) => _openTranslateOfPlaying(
              ctx,
              container,
              beforeNavigate: beforeNavigate,
            ),
          ),
        ),
        ?placeRow,
      ],
      cleanup: () {
        sleepLabel.stopWatching();
        translateSubtitle.stopWatching();
      },
      onMenuDisposed: () {
        sleepLabel.dispose();
        translateSubtitle.dispose();
      },
    );
  } finally {
    sleepLabel.stopWatching();
    translate?.stopWatching();
    // Esc / a finished row action: focus goes back to the ⋮ button (desktop).
    if (!navigated &&
        context.mounted &&
        returnFocus != null &&
        returnFocus.context != null &&
        returnFocus.canRequestFocus) {
      returnFocus.requestFocus();
    }
  }
}

MenuItemSpec _turnCoverRow(AppLocalizations l10n, ProviderContainer container) {
  void turn() => container.read(lyricsCoverSideProvider.notifier).turn();
  return container.read(lyricsCoverSideProvider)
      ? hideLyricsRow(l10n, (_) => turn())
      : showLyricsRow(l10n, turn);
}

/// Hides the lyrics until the next song, synced or not.
void _hideLyrics(BuildContext context, ProviderContainer container) {
  final hidden = container.read(lyricsHiddenProvider.notifier);
  final playing = container.read(playingLyricsProvider);
  if (!hidden.hide(playing, untilNextEntry: true)) return;
  final l10n = AppLocalizations.of(context);
  showAppSnackBar(
    context,
    l10n.lyricsHiddenNotice,
    actionLabel: l10n.lyricsUndoHide,
    onAction: hidden.show,
  );
}

/// The Now Playing settings at the lyrics row, over the player: Back returns
/// to it.
void _openLyricsPlace(BuildContext context) {
  unawaited(
    showKFullPage<void>(
      context,
      // The page draws no ground of its own: in Settings the shell does.
      builder: (_) => const Scaffold(
        body: SafeArea(
          bottom: false,
          child: NowPlayingSettingsPage(atLyrics: true),
        ),
      ),
    ),
  );
}

/// The menu without a song: [spec] without its header.
Future<void> _openFactless(
  BuildContext context,
  MenuSpec spec, {
  required bool viaKeyboard,
  required VoidCallback cleanup,
  required VoidCallback onMenuDisposed,
}) {
  final l10n = AppLocalizations.of(context);
  return presentMenuPage(
    context,
    (container, root) async {
      final runner = MenuActionRunner(container, root);
      return (renderMenu(spec, l10n, runner, showHeader: false), runner);
    },
    viaKeyboard: viaKeyboard,
    cleanup: cleanup,
    onMenuDisposed: onMenuDisposed,
  );
}

Future<bool> _openLyricsOfPlaying(
  BuildContext context,
  ProviderContainer container, {
  VoidCallback? beforeNavigate,
}) async {
  final id = container.read(playingLyricsProvider).trackId;
  if (id == null) {
    showAppSnackBar(
      context,
      AppLocalizations.of(context).libraryNotFoundMessage,
    );
    return false;
  }
  return showLyricsForTrack(
    context,
    id,
    followsPlaying: true,
    stacked: true,
    beforeNavigate: beforeNavigate,
  );
}

Future<bool> _openTranslateOfPlaying(
  BuildContext context,
  ProviderContainer container, {
  VoidCallback? beforeNavigate,
}) async {
  final id = container.read(playingLyricsProvider).trackId;
  if (id == null) return false;
  return openTranslateModalForPlaying(
    context,
    id,
    stacked: true,
    beforeNavigate: beforeNavigate,
  );
}

/// The translate row's second line while the menu is open: "Đang dịch sang
/// {ngôn ngữ}" / "Đang tắt", following the translation settings.
class _TranslateSubtitle extends ValueNotifier<String> {
  _TranslateSubtitle(ProviderContainer container, AppLocalizations l10n)
    : super(translateStateText(l10n, container.read(translateEntryProvider))) {
    _sub = container.listen<TranslateEntryState>(
      translateEntryProvider,
      (_, s) => value = translateStateText(l10n, s),
    );
  }

  late final ProviderSubscription<TranslateEntryState> _sub;
  bool _stopped = false;

  void stopWatching() {
    if (_stopped) return;
    _stopped = true;
    _sub.close();
  }
}

/// The sleep timer's texts while the menu is open: this notifier is the
/// full sentence, [tile] the short value of its tile (empty keeps "Sleep")
/// and [active] whether a timer runs.
class _SleepTimerLabel extends ValueNotifier<String> {
  _SleepTimerLabel(this._container, this._texts) : super('') {
    _timerSub = _container.listen<SleepTimerState>(
      sleepTimerProvider,
      (_, _) => _show(),
    );
    // The songs left of an end-of-queue timer change with the queue alone.
    _queueSub = _container.listen<QueueEndShort?>(
      queueEndShortProvider,
      (_, _) => _show(),
    );
    _show();
  }

  final ProviderContainer _container;
  final SleepTimerTexts _texts;
  final tile = ValueNotifier<String>('');
  final active = ValueNotifier<bool>(false);
  late final ProviderSubscription<SleepTimerState> _timerSub;
  late final ProviderSubscription<QueueEndShort?> _queueSub;
  bool _stopped = false;

  void _show() {
    final s = _container.read(sleepTimerProvider);
    final queue = _container.read(queueEndShortProvider);
    value = _texts.menuLabel(s, queue: queue);
    tile.value = switch (s.mode) {
      SleepTimerMode.minutes || SleepTimerMode.tracks => _texts.pillLabel(s),
      SleepTimerMode.endOfQueue when queue?.left != null => _texts.pillLabel(
        s,
        queue: queue,
      ),
      _ => '',
    };
    active.value = s.active;
  }

  void stopWatching() {
    if (_stopped) return;
    _stopped = true;
    _timerSub.close();
    _queueSub.close();
  }

  @override
  void dispose() {
    tile.dispose();
    active.dispose();
    super.dispose();
  }
}
