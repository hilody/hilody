import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../media/domain/cover_files.dart';
import '../../../media/domain/play_context.dart';
import '../../../media/domain/track_art.dart';
import '../../../media/domain/track_id.dart';
import '../../../media/domain/track_info.dart';
import '../../../media/domain/track_lines.dart';
import '../../../playback/state/playback_providers.dart';
import '../../../playback/ui/track_block.dart';
import '../../../foundation/format/duration_clock.dart';
import '../../../playback/ui/track_row_cover.dart';
import '../../../playback/ui/track_cover.dart';
import '../../state/browse/selection_providers.dart';
import '../browse/play_actions.dart';
import '../info/open_song_info.dart';
import '../menus/menu_origin.dart';
import '../menus/open_menu.dart';
import 'song_tile.dart' show SongFavoriteButton;

/// `album • length` under the artist of a song card, whichever parts exist.
String songCardDetail(TrackInfo info) {
  final album = info.album;
  final duration = info.durationMs;
  return [
    if (album != null && album.isNotEmpty) album,
    if (duration != null) formatClock(Duration(milliseconds: duration)),
  ].join(' • ');
}

/// One song of the Songs grid: a filled card with the cover (the heart on its
/// bottom-end corner), the title, the artists and `album • length`. Acts like
/// a song row: tap plays `ids[index]` with the list as the queue (or toggles
/// it while selecting, Shift / Ctrl clicks as in the rows), long press
/// selects, right click / Menu key opens the song menu (the selection menu on
/// one of several selected songs). No swipes and no ⋮, like every grid card.
///
/// An online song whose source cannot play (Free limit, plugin removed) is
/// dimmed, its third line names the source (or the removal) and a tap says
/// why instead of playing, as in the rows; the heart and the menu still work.
/// Screen readers also hear which source an online song comes from.
///
/// With [selectable] false (a shelf of the Home page) the card does not start
/// a selection: long press opens the song's menu and Ctrl/Shift clicks play.
/// When a library selection is already active, the card still reflects it and
/// taps toggle the song in the selection.
class SongGridCard extends ConsumerWidget {
  const SongGridCard({
    super.key,
    required this.info,
    required this.index,
    required this.ids,
    required this.playContext,
    this.origin = const MenuOrigin.list(),
    this.selectable = true,
  });

  final TrackInfo info;
  final int index;
  final List<TrackId> ids;
  final PlayContext playContext;

  /// The page the grid is on, so the song's menu never links back to it.
  final MenuOrigin origin;

  /// Whether long press or modifier clicks start a selection (the Songs grid).
  /// False: long press opens the menu; an active library selection still shows
  /// on the card and taps toggle it.
  final bool selectable;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final current = ref.watch(isCurrentTrackProvider(info.id));
    final selected = ref.watch(isSelectedProvider(info.id));
    final selecting = ref.watch(
      librarySelectionProvider.select((s) => !s.isEmpty),
    );
    final source = watchTrackSource(ref, info);
    final (:block, :stoppedHere) = watchRowBlock(
      ref,
      l10n,
      info,
      source,
      current: current,
    );
    return KContextRegion(
      longPressOpens: !selectable,
      onOpen: (at) => _menu(context, ref, viaKeyboard: at == null),
      child: CallbackShortcuts(
        bindings: {
          // Alt+Enter: the focused card's info (no swipe or ⋮ here).
          const SingleActivator(
            LogicalKeyboardKey.enter,
            alt: true,
            includeRepeats: false,
          ): () => unawaited(
            openSongInfo(context, info, origin: origin, viaKeyboard: true),
          ),
        },
        child: KGridCard(
          filled: true,
          title: info.title,
          subtitle: trackArtistLine(
            info,
            unknown: l10n.libraryInfoUnknownArtist,
          ),
          detail: block?.line ?? songCardDetail(info),
          dimmed: !stoppedHere && block != null,
          broken: !stoppedHere && (block?.broken ?? false),
          detailStrong: stoppedHere,
          semanticsNote: rowSemanticsNote(
            l10n,
            block,
            sourceNoteOf(l10n, info, source),
          ),
          current: current,
          currentLabel: l10n.libraryNowPlaying,
          selected: selected,
          selecting: selecting,
          // Hidden while selecting, so a tap on the corner selects too.
          coverBadge: selecting ? null : SongFavoriteButton(trackId: info.id),
          menuLabel: l10n.libraryMenuMore,
          onMenu: () => _menu(context, ref, viaKeyboard: true),
          onTap: () => _tap(ref, context, block),
          onLongPress: !selectable || selected ? null : () => _select(ref),
          coverBuilder: (context, side) => TrackRowCover(
            picture: TrackCover(
              art: TrackArt.of(info),
              size: CoverSize.thumb,
              dimension: side,
              radius: KGridCard.filledCoverRadius,
            ),
            current: current,
            mark: !stoppedHere,
            selecting: selecting,
            selected: selected,
            radius: KGridCard.filledCoverRadius,
          ),
        ),
      ),
    );
  }

  void _menu(BuildContext context, WidgetRef ref, {required bool viaKeyboard}) {
    final selection = ref.read(librarySelectionProvider);
    if (selection.set.contains(info.id) && selection.ids.length > 1) {
      unawaited(openSelectionMenu(context, viaKeyboard: viaKeyboard));
      return;
    }
    unawaited(
      openSongMenu(context, info, origin: origin, viaKeyboard: viaKeyboard),
    );
  }

  /// Same rules as a song row's tap.
  void _tap(WidgetRef ref, BuildContext context, TrackBlock? block) {
    final selection = ref.read(librarySelectionProvider.notifier);
    final selecting = !ref.read(librarySelectionProvider).isEmpty;
    // Without [selectable], modifiers do not start a selection from a shelf
    // card; once a selection is active, taps join it like every other card.
    final click = selectable || selecting
        ? songClick(selecting: selecting)
        : SongClick.play;
    switch (click) {
      case SongClick.range:
        selection.selectRangeTo(ids, info.id);
      case SongClick.toggle:
        selection.toggle(info.id);
      case SongClick.play:
        if (block != null && block.blocksPlayback) {
          showTrackBlock(
            context,
            block,
            retry: playFromLater(context, ids, index, playContext),
          );
          return;
        }
        playFrom(ref, context, ids, index, playContext);
    }
  }

  void _select(WidgetRef ref) {
    HapticFeedback.selectionClick();
    ref.read(librarySelectionProvider.notifier).toggle(info.id);
  }
}

/// A grid cell whose song is still loading (the empty card) or failed to load
/// (the card with a retry button).
class SongGridCardPlaceholder extends StatelessWidget {
  const SongGridCardPlaceholder({super.key, this.onRetry});

  /// Null: still loading.
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final retry = onRetry;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.06),
        borderRadius: KRadius.sm,
      ),
      child: retry == null
          ? const SizedBox.expand()
          : Center(
              child: KIconButton(
                icon: KIcons.refresh,
                tooltip: AppLocalizations.of(context).libraryRetry,
                onPressed: retry,
              ),
            ),
    );
  }
}
