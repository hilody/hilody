import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../../foundation/format/time_of_day_text.dart';
import '../domain/lyrics_status.dart';
import '../domain/online/lookup_outcome.dart';
import '../state/lyrics_hidden_provider.dart';
import '../state/playing_lyrics_providers.dart';
import 'lyrics_spinner.dart';

/// Where a tap on the lyrics of Now Playing leads.
enum LyricTapTarget {
  /// Nothing is loaded: no button at all.
  none,
  lyricsScreen,

  /// "Lời cho bài này".
  choice,

  /// Look this one song up, here.
  searchOnce,

  /// Look it up again, here.
  retry,

  /// Settings › Lyrics at the online sources.
  settings,

  /// The plugin store, lyrics plugins.
  store,

  /// Show the song's lyrics again, here.
  turnOn,
}

/// The short sentence that names a lyrics state. Now Playing, the lyrics
/// screen and the desktop tab all take it from here, so one situation has one
/// name. Empty while loading and for synced lyrics.
String lyricStateTitle(AppLocalizations l10n, TrackLyrics lyrics) =>
    switch (lyrics) {
      LyricsLoading() => '',
      LyricsShown(:final lyrics) => lyrics.synced ? '' : l10n.lyricsStatePlain,
      LyricsSearching() => l10n.lyricsSearchingTitle,
      // No source was asked: every installed one is off.
      LyricsNotFound(asked: 0) => l10n.lyricsStateAllOff,
      LyricsNotFound() => l10n.lyricsStateNotFound,
      LyricsNone(reason: LyricsNoneReason.autoOff) => l10n.lyricsStateNoneLocal,
      LyricsNone() || LyricsUnavailable() => l10n.lyricsStateNone,
      LyricsLookupFailed(:final reason) => switch (reason) {
        LookupFailReason.network => l10n.lyricsStateNetwork,
        LookupFailReason.noAnswer => l10n.lyricsStateNoAnswer,
        LookupFailReason.needsConfig => l10n.lyricsStateNeedsConfig,
      },
      LyricsLookupPaused() => l10n.lyricsStatePaused,
      LyricsNoSource() => l10n.lyricsStateNoSource,
      LyricsInstrumental() => l10n.lyricsStateInstrumental,
      LyricsOff() => l10n.lyricsStateOff,
    };

/// What Now Playing says about the lyrics of the playing song when there is
/// no sung line to show: a short sentence, the word of the action, and where
/// a tap leads. The line under the cover and the deck's lyrics page both use
/// it, so they say and do the same.
class NowPlayingLyricState {
  const NowPlayingLyricState._({
    this.text = '',
    this.icon,
    this.searching = false,
    this.action,
    this.target = LyricTapTarget.lyricsScreen,
  });

  factory NowPlayingLyricState.of(
    AppLocalizations l10n,
    PlayingLyrics playing,
  ) {
    // "Nothing loaded" carries the same lyrics value as "automatic search
    // off"; only the missing track tells them apart.
    if (playing.trackId == null) {
      return const NowPlayingLyricState._(target: LyricTapTarget.none);
    }
    final lyrics = playing.lyrics;
    final title = lyricStateTitle(l10n, lyrics);
    return switch (lyrics) {
      LyricsLoading() => const NowPlayingLyricState._(),
      LyricsShown(:final lyrics) =>
        lyrics.synced
            ? const NowPlayingLyricState._()
            : NowPlayingLyricState._(
                icon: KIcons.lyrics,
                text: title,
                action: l10n.lyricsStatePlainAction,
              ),
      LyricsSearching() => NowPlayingLyricState._(searching: true, text: title),
      LyricsNotFound(:final asked) => NowPlayingLyricState._(
        icon: asked == 0 ? KIcons.lyrics : KIcons.search,
        text: title,
        action: l10n.lyricsStateFindMore,
        target: LyricTapTarget.choice,
      ),
      LyricsNone(reason: LyricsNoneReason.autoOff) => NowPlayingLyricState._(
        icon: KIcons.lyrics,
        text: title,
        action: l10n.lyricsStateSearchOnline,
        target: LyricTapTarget.searchOnce,
      ),
      LyricsNone() ||
      LyricsUnavailable() => NowPlayingLyricState._(text: title),
      LyricsLookupFailed(reason: LookupFailReason.needsConfig) =>
        NowPlayingLyricState._(
          icon: KIcons.errorCircle,
          text: title,
          action: l10n.lyricsStateOpenSettings,
          target: LyricTapTarget.settings,
        ),
      LyricsLookupFailed() => NowPlayingLyricState._(
        icon: KIcons.errorCircle,
        text: title,
        action: l10n.lyricsStateRetry,
        target: LyricTapTarget.retry,
      ),
      LyricsLookupPaused(:final until) => NowPlayingLyricState._(
        icon: KIcons.clock,
        text: l10n.lyricsStatePausedUntil(title, timeOfDayText(until)),
      ),
      LyricsNoSource() => NowPlayingLyricState._(
        icon: KIcons.extension,
        text: title,
        action: l10n.lyricsStateInstall,
        target: LyricTapTarget.store,
      ),
      LyricsInstrumental() => NowPlayingLyricState._(
        icon: KIcons.songs,
        text: title,
        action: l10n.lyricsStateNotInstrumental,
        target: LyricTapTarget.choice,
      ),
      LyricsOff() => NowPlayingLyricState._(
        icon: KIcons.lyricsOff,
        text: title,
        action: l10n.lyricsStateTurnOn,
        target: LyricTapTarget.turnOn,
      ),
    };
  }

  /// Empty while loading, for synced lyrics and when nothing is loaded.
  final String text;
  final IconData? icon;

  /// A ring stands in the place of the icon.
  final bool searching;

  /// The tinted word at the end of the row.
  final String? action;
  final LyricTapTarget target;

  bool get hideable => text.isNotEmpty && target != LyricTapTarget.none;
}

/// What a screen reader says for the lyrics of Now Playing in [state]:
/// "Lời bài hát · Đang tìm lời…", with the action as the last words when there
/// is one ("… Thử lại"), or the title alone without words. The action is in
/// the name because iOS ignores the tap hint.
String lyricStateLabel(AppLocalizations l10n, NowPlayingLyricState state) {
  if (state.text.isEmpty) return l10n.playbackLyricsCard;
  final named = l10n.lyricsCardLabel(l10n.playbackLyricsCard, state.text);
  final action = state.action;
  return action == null ? named : '$named. $action';
}

/// The row of a [NowPlayingLyricState] on the page. It takes
/// the same height with and without words.
class LyricStateRow extends ConsumerWidget {
  const LyricStateRow(
    this.state, {
    super.key,
    this.centered = false,
    this.compact = false,
  });

  final NowPlayingLyricState state;
  final bool centered;

  /// See [KStatusLine.compact].
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final icon = state.icon;
    final l10n = AppLocalizations.of(context);
    final playing = ref.watch(playingLyricsProvider);
    if (!state.hideable) {
      return SizedBox(
        height:
            MediaQuery.textScalerOf(context).scale(20) +
            KStatusLine.actionsHeight(context),
      );
    }
    return KStatusLine(
      centered: centered,
      compact: compact,
      secondaryAction: (
        text: l10n.lyricsHide,
        label: l10n.lyricsHideLabel,
        icon: KIcons.eyeOff,
        onPressed: () {
          final hidden = ref.read(lyricsHiddenProvider.notifier);
          if (!hidden.hide(playing)) return;
          showAppSnackBar(
            context,
            l10n.lyricsHiddenNotice,
            actionLabel: l10n.lyricsUndoHide,
            onAction: hidden.show,
          );
        },
      ),
      text: state.text,
      action: state.action,
      leading: state.searching
          ? Center(
              child: LyricsSpinner(
                size: KIconSize.xs,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            )
          : icon == null
          ? null
          : Icon(icon),
    );
  }
}
