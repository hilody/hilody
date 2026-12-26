import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../extension/state/extension_providers.dart';
import '../../../media/domain/play_context.dart';
import '../../../media/domain/track_id.dart';
import '../../../media/domain/track_info.dart';
import '../../../media/domain/track_lines.dart';
import '../../../playback/state/playback_providers.dart';
import '../../../playback/ui/play_mark_for.dart';
import '../../../playback/ui/track_block.dart';
import '../../../foundation/format/duration_clock.dart';
import '../../domain/playlists/playlist_ids.dart';
import '../../state/browse/selection_providers.dart';
import '../../state/favorites_providers.dart';
import '../browse/play_actions.dart';
import '../favorite_heart_button.dart';
import '../favorite_toggle.dart';
import '../info/open_song_info.dart';
import '../menus/menu_action_runner.dart';
import '../menus/menu_model.dart' show MenuItemSpec;
import '../menus/menu_origin.dart';
import '../menus/more_button.dart';
import '../menus/open_menu.dart';
import 'song_tile_cover.dart';
import 'song_tile_edit.dart';

export 'song_tile_edit.dart' show SongTileEdit;

/// One song row of every song list: cover, title / artists / `album • year`,
/// duration over the heart. Tap plays `ids[index]` with the list as the
/// queue. The tile watches only its own answers (is it playing, is it a
/// favourite), so a change elsewhere rebuilds nothing else.
///
/// [ids] is the list the row belongs to, as the list currently holds it, and
/// [index] the row's place in it. With [showNumber] the track number is shown
/// by the card (album pages), [numberMax] being the list's largest number.
class SongTile extends ConsumerWidget {
  const SongTile({
    super.key,
    required this.info,
    required this.index,
    required this.ids,
    required this.playContext,
    this.showNumber = false,
    this.showAlbum = true,
    this.numberMax,
    this.origin = const MenuOrigin.list(),
    this.markCurrent = true,
    this.menuExtras = const [],
    this.menuFavoriteRow = true,
    this.edit,
    this.unavailable = false,
    this.onRemove,
    this.onMenu,
    this.detailLine,
    this.detailPrefix,
    this.rank,
    this.onDelete,
    this.onUnavailableTap,
    this.onPlay,
    this.retry,
    this.showRowMark = true,
    this.detailError = false,
    this.dimmed = false,
  });

  final TrackInfo info;
  final int index;
  final List<TrackId> ids;
  final PlayContext playContext;
  final bool showNumber;

  /// False leaves the third line empty (album pages: every row is that
  /// album). A missing row's status and [detailLine] still win.
  final bool showAlbum;

  /// The largest number of the list ([rank] or track number), so every row's
  /// number column has the same width.
  final int? numberMax;

  /// The page the list is on, so the song's menu never links back to it.
  final MenuOrigin origin;

  /// False: never shown as the playing row (a track listed twice marks only
  /// its first row).
  final bool markCurrent;

  /// Rows of the page's own, a group of the song menu (⋮, right click, Menu
  /// key).
  final List<MenuItemSpec> menuExtras;

  /// False leaves the heart row out of the song menu.
  final bool menuFavoriteRow;

  /// Playlist edit mode; null = an ordinary row. While set the row has the
  /// handle and a remove (swipe either way, Delete, ✕ on desktop) and no tap,
  /// long press, menu, heart or ⋮. The widget tree keeps its shape, so turning
  /// it on or off remounts nothing.
  final SongTileEdit? edit;

  /// The file is gone from the library (a playlist entry): dashed, dimmed,
  /// "not in library", not playable, no heart, no swipes. [onRemove] is the ✕.
  final bool unavailable;

  /// Removes an [unavailable] row in normal mode (the ✕ of its action slot).
  final VoidCallback? onRemove;

  /// Replaces the song menu entirely (right click, Menu key). A missing row
  /// ([unavailable]) opens no menu without it.
  final Future<void> Function({required bool viaKeyboard})? onMenu;

  /// Third line in place of `album • year` (a missing row's "not in library"
  /// too): History says when the play began, Most played the play count.
  final String? detailLine;

  /// The part of [detailLine] that stays when the song's source cannot play
  /// it (the time of a play, the play count): the third line is then this,
  /// then the state ("21:42 · Plugin đã gỡ · Audius").
  final String? detailPrefix;

  /// Place in a ranking, shown by the card as a badge; the first three are
  /// emphasised. Replaces the track number.
  final int? rank;

  /// The Delete key on the focused row (outside edit mode, which removes
  /// through its own handle).
  final VoidCallback? onDelete;

  /// A tap on an [unavailable] row (no song to play). Also gives that row a
  /// ⋮ when [onMenu] is set; without it a missing row stays inert.
  final VoidCallback? onUnavailableTap;

  /// Plays in place of the default (`ids` from [index]); a tap that selects,
  /// or a song that cannot play, never reaches it.
  final VoidCallback? onPlay;

  /// What "Try again" runs for a row with its own [onPlay]. The row may be
  /// gone by then, so this holds no `ref` or `context` of it. Null: no button.
  final VoidCallback? retry;

  /// False leaves out the mark an extension draws before the third line (a
  /// list where every row would carry it).
  final bool showRowMark;

  /// The third line in the error colour; the row is not dimmed and still
  /// plays. A row that says why it cannot play ignores it.
  final bool detailError;

  /// Dims the row, which still answers a tap. A row that says why it cannot
  /// play decides its own look.
  final bool dimmed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final playing = ref.watch(isCurrentTrackProvider(info.id));
    final current = playing && markCurrent && !unavailable;
    final selected = ref.watch(isSelectedProvider(info.id));
    final duration = info.durationMs;
    void menu({bool viaKeyboard = false}) {
      final custom = onMenu;
      if (custom != null) {
        unawaited(custom(viaKeyboard: viaKeyboard));
        return;
      }
      // A missing row has no song to act on: without its own menu, none.
      if (unavailable) return;
      unawaited(
        openSongMenu(
          context,
          info,
          origin: origin,
          viaKeyboard: viaKeyboard,
          playlistGroup: menuExtras,
          favoriteRow: menuFavoriteRow,
        ),
      );
    }

    // Long press on a song selects it (the menu has ⋮, right click, Menu).
    // Swipe left queues it next, right opens its info; both stay on while a
    // selection is active. The row is keyed by track (see the song list), so
    // a swipe cannot outlive the song it began on.
    return _row(context, ref, l10n, current, selected, duration, menu);
  }

  /// Same call and toast as the menu's "Play next" button.
  void _playNext(BuildContext context) {
    final container = ProviderScope.containerOf(context, listen: false);
    final root = Navigator.of(context, rootNavigator: true).context;
    unawaited(MenuActionRunner(container, root).playNext([info.id]));
  }

  Widget _row(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations l10n,
    bool current,
    bool selected,
    int? duration,
    void Function({bool viaKeyboard}) menu,
  ) {
    final edit = this.edit;
    // An online song whose source cannot play it. A missing file wins.
    final source = watchTrackSource(ref, info);
    final (:block, :stoppedHere) = unavailable
        ? (block: null, stoppedHere: false)
        : watchRowBlock(ref, l10n, info, source, current: current);
    final selecting = ref.watch(
      librarySelectionProvider.select((s) => !s.isEmpty),
    );
    final desktop = FormFactor.of(context) == FormFactor.desktop;
    final plain = edit == null && !unavailable;
    // A row that says why it cannot play shows that, not the mark.
    final rowMark = block != null || unavailable || !showRowMark
        ? null
        : ref.watch(localCopiesUiProvider)?.rowMark;
    final removeLabel =
        origin is PlaylistOrigin &&
            (origin as PlaylistOrigin).uid == PlaylistUids.favorites
        ? l10n.playlistMenuRemoveFavorite
        : l10n.playlistMenuRemoveEntry;
    // One ✕ at most: a missing row's, or the desktop one of an edit row.
    final showEditX = edit != null && (desktop || unavailable);
    // A missing row that answers a tap and has a menu of its own.
    final reachable =
        unavailable &&
        edit == null &&
        onUnavailableTap != null &&
        onMenu != null;
    return SongTileRemovalScope(
      builder: (context, removal) => KContextRegion(
        longPressOpens: false,
        // Right click on one of several selected songs is about the selection.
        // Edit mode has no menu.
        onOpen: (at) {
          if (edit != null) return;
          final selection = ref.read(librarySelectionProvider);
          if (!unavailable &&
              selection.set.contains(info.id) &&
              selection.ids.length > 1) {
            openSelectionMenu(context, viaKeyboard: at == null);
          } else {
            menu(viaKeyboard: at == null);
          }
        },
        // Inside the region, around the card only: the swipe actions then sit
        // on the card's labelled node, the one a screen reader focuses. The
        // same widgets in every mode: only their arguments change.
        child: _swipe(
          context,
          l10n,
          edit,
          removal,
          block,
          CallbackShortcuts(
            bindings: edit == null
                ? {
                    // No key repeat: a held key removes one play.
                    const SingleActivator(
                      LogicalKeyboardKey.delete,
                      includeRepeats: false,
                    ): ?onDelete,
                    // Alt+Enter: the focused row's info, like the swipe.
                    // A missing row consumes the key and does nothing, so it
                    // never reaches the shell fallback.
                    const SingleActivator(
                      LogicalKeyboardKey.enter,
                      alt: true,
                      includeRepeats: false,
                    ): unavailable
                        ? () {}
                        : () => _openInfo(context, viaKeyboard: true),
                  }
                : {
                    // An editing row has no info: consume, do nothing.
                    const SingleActivator(
                      LogicalKeyboardKey.enter,
                      alt: true,
                      includeRepeats: false,
                    ): () {},
                    // No key repeat: a held key removes one entry.
                    const SingleActivator(
                      LogicalKeyboardKey.delete,
                      includeRepeats: false,
                    ): () =>
                        removal.fire(edit),
                  },
            child: KMediaCard(
              title: info.title,
              line2: trackArtistLine(
                info,
                unknown: l10n.libraryInfoUnknownArtist,
              ),
              line3: block != null
                  ? blockedLine(block, detailPrefix)
                  : detailLine ??
                        (unavailable
                            ? l10n.playlistNotInLibrary
                            : showAlbum
                            ? trackAlbumLine(info)
                            : null),
              line3Leading: rowMark == null
                  ? null
                  : drawLocalCopies(
                      'rowMark',
                      () => rowMark(context, info.id.value),
                    ),
              dimmed: block == null ? dimmed : !stoppedHere,
              line3Error: detailError && block == null,
              broken: !stoppedHere && (block?.broken ?? false),
              line3Strong: stoppedHere,
              semanticsNote: rowSemanticsNote(
                l10n,
                block,
                sourceNoteOf(l10n, info, source),
              ),
              // 0, not null, for a track without a number: the row still
              // counts as numbered, so in column style it gets an empty number
              // column and its cover stays out (null would bring it back).
              position: rank ?? (showNumber ? info.trackNo ?? 0 : null),
              ranked: rank != null,
              positionMax: numberMax,
              playMark: playMarkFor(ref, current: current),
              leading: SongTileCover(
                info: info,
                current: current,
                selecting: selecting,
                selected: selected,
                missing: unavailable,
                mark: !stoppedHere,
              ),
              top: duration == null
                  ? null
                  : Text(formatClock(Duration(milliseconds: duration))),
              bottom: plain
                  ? SongFavoriteButton(trackId: info.id, title: info.title)
                  : null,
              onAction: unavailable && edit == null ? onRemove : null,
              actionIcon: KIcons.close,
              actionLabel: removeLabel,
              accessory: edit == null
                  ? null
                  : songTileEditAccessory(
                      edit,
                      showRemove: showEditX,
                      onRemove: () => removal.fire(edit),
                    ),
              trailing: plain || reachable
                  ? LibraryMoreButton(onPressed: menu)
                  : null,
              current: current,
              currentLabel: currentRowLabel(
                ref,
                current: current,
                playingLabel: l10n.libraryNowPlaying,
                loadingLabel: l10n.playbackRowLoading,
              ),
              selected: selected,
              selecting: selecting,
              missing: unavailable,
              editing: edit != null,
              onLongPress: selected || !plain ? null : () => _select(ref),
              onTap: plain
                  ? () => _tap(ref, context, block)
                  : unavailable && edit == null
                  ? onUnavailableTap
                  : null,
            ),
          ),
        ),
      ),
    );
  }

  /// Opens the info with the same page rows as the tile's menu, so the
  /// info's ⋮ keeps them.
  void _openInfo(BuildContext context, {bool viaKeyboard = false}) => unawaited(
    openSongInfo(
      context,
      info,
      origin: origin,
      playlistGroup: menuExtras,
      favoriteRow: menuFavoriteRow,
      viaKeyboard: viaKeyboard,
    ),
  );

  /// Swipe left queues the song next, right opens its info (both stay on
  /// while a selection is active); in edit mode either way removes the entry;
  /// a missing row has neither. A row whose source cannot play it says why
  /// instead of queueing.
  Widget _swipe(
    BuildContext context,
    AppLocalizations l10n,
    SongTileEdit? edit,
    SongTileRemoval removal,
    TrackBlock? block,
    Widget child,
  ) {
    if (edit != null) {
      return KSwipeActions.remove(
        label: edit.removeLabel,
        // The drag handle takes the right edge, so a left swipe starts
        // further in and has less room than 70 % of the width.
        removeShare: 0.4,
        onRemove: () => removal.run(edit),
        child: child,
      );
    }
    return KSwipeActions.capped(
      enabled: !unavailable,
      end: KSwipeAction(
        icon: KIcons.playlistPlay,
        label: l10n.libraryMenuPlayNext,
        // A blocked song queues nothing: the swipe says why.
        onTrigger: block == null || !block.blocksPlayback
            ? () => _playNext(context)
            : () => showTrackBlock(context, block, retry: _retry(context)),
      ),
      start: KSwipeAction(
        icon: KIcons.info,
        label: l10n.libraryMenuSongInfo,
        // Same page rows as the tile's menu, so the info's ⋮ keeps them.
        onTrigger: () => _openInfo(context),
      ),
      child: child,
    );
  }

  /// A tap or click: with Shift it extends the selection to this row, with
  /// Ctrl / ⌘ or once something is selected it toggles the row, else it plays.
  void _tap(WidgetRef ref, BuildContext context, TrackBlock? block) {
    final selection = ref.read(librarySelectionProvider.notifier);
    switch (songClick(selecting: !ref.read(librarySelectionProvider).isEmpty)) {
      case SongClick.range:
        selection.selectRangeTo(ids, info.id);
      case SongClick.toggle:
        selection.toggle(info.id);
      case SongClick.play:
        if (block != null && block.blocksPlayback) {
          showTrackBlock(context, block, retry: _retry(context));
          return;
        }
        (onPlay ?? () => playFrom(ref, context, ids, index, playContext))();
    }
  }

  /// What a tap would have played.
  VoidCallback? _retry(BuildContext context) =>
      onPlay == null ? playFromLater(context, ids, index, playContext) : retry;

  /// Long press: starts (or adds to) the selection, with a light tick.
  void _select(WidgetRef ref) {
    HapticFeedback.selectionClick();
    ref.read(librarySelectionProvider.notifier).toggle(info.id);
  }
}

/// The ♥ of a song row: filled for a favourite, toggles on press. Watches
/// only its own answer. A press while a write runs is ignored.
class SongFavoriteButton extends ConsumerStatefulWidget {
  const SongFavoriteButton({super.key, required this.trackId, this.title});

  final TrackId trackId;
  final String? title;

  @override
  ConsumerState<SongFavoriteButton> createState() => _SongFavoriteButtonState();
}

class _SongFavoriteButtonState extends ConsumerState<SongFavoriteButton>
    with FavoriteToggle {
  @override
  void didUpdateWidget(SongFavoriteButton old) {
    super.didUpdateWidget(old);
    if (old.trackId != widget.trackId) forgetFavoriteWrite();
  }

  @override
  Widget build(BuildContext context) {
    final favorite = ref.watch(isFavoriteProvider(widget.trackId));
    return FavoriteHeartButton(
      favorite: favorite,
      onPressed: () => toggleFavorite(widget.trackId, title: widget.title),
    );
  }
}
