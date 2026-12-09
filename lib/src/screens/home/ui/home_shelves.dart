import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/domain/home/home_windows.dart';
import '../../../library/state/home/home_shelf_providers.dart';
import '../../../library/ui/browse/library_navigation.dart';
import '../../../library/ui/collections/album_tile.dart';
import '../../../library/ui/collections/artist_tile.dart';
import '../../../library/ui/history/history_locations.dart';
import '../../../library/ui/songs/song_grid_card.dart';
import '../../../media/domain/play_context.dart';
import '../../../media/domain/track_info.dart';
import '../home_locations.dart';
import 'added_window_chips.dart';
import 'home_shelf.dart';

/// What a shelf shows for the state of its provider: the rows (the previous
/// ones while a re-read runs or after it failed), and whether a first read is
/// still on its way.
({List<T>? rows, bool loading}) _settled<T>(AsyncValue<List<T>> async) =>
    (rows: async.value, loading: !async.hasValue && !async.hasError);

void _ignore(HomeAddedChoice _) {}

/// Cards of a song shelf: a tap plays the shelf from that card on, a long
/// press opens the song's menu (the shelf has no selection).
Widget _songCard(List<TrackInfo> rows, int i, String shelfId, String title) =>
    SongGridCard(
      key: ValueKey(rows[i].id),
      info: rows[i],
      index: i,
      ids: [for (final r in rows) r.id],
      playContext: PlayContext(
        PlayContextKind.home,
        ref: shelfId,
        label: title,
      ),
      selectable: false,
    );

/// Nghe gần đây: opens the history page.
class HomeRecentShelf extends ConsumerWidget {
  const HomeRecentShelf({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final (:rows, :loading) = _settled(ref.watch(homeRecentProvider));
    return HomeShelf<TrackInfo>(
      title: l10n.homeShelfRecent,
      kind: HomeCardKind.song,
      rows: rows,
      loading: loading,
      // The body shows this shelf only while it has songs.
      emptyText: null,
      onSeeAll: () => openLibraryPage<void>(context, HistoryLocations.history),
      card: (context, rows, i) =>
          _songCard(rows, i, 'recent', l10n.homeShelfRecent),
    );
  }
}

/// Mới thêm: the window chips under the title; the page it opens follows the
/// chip in force.
class HomeAddedShelf extends ConsumerWidget {
  const HomeAddedShelf({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final choice = ref.watch(effectiveAddedChoiceProvider).value;
    final added = ref.watch(homeAddedProvider);
    // Rows read for another chip are not this chip's rows.
    final read = added.value;
    final rows = read != null && read.choice == choice ? read.rows : null;
    final loading = rows == null && !added.hasError;
    return HomeShelf<TrackInfo>(
      title: l10n.homeShelfAdded,
      kind: HomeCardKind.song,
      rows: rows,
      loading: loading,
      emptyText: l10n.homeAddedEmpty,
      onSeeAll: () =>
          openLibraryPage<void>(context, HomeLocations.added(choice)),
      // While the default is unknown the row is laid out invisibly, so the
      // shelf does not jump when it appears.
      below: Padding(
        padding: const EdgeInsets.only(bottom: KSpace.x3),
        child: choice == null
            ? const ExcludeSemantics(
                child: IgnorePointer(
                  child: Opacity(
                    opacity: 0,
                    child: AddedWindowChips(
                      selected: HomeAddedPreset(HomeAddedWindow.all),
                      onPicked: _ignore,
                    ),
                  ),
                ),
              )
            : AddedWindowChips(
                selected: choice,
                onPicked: ref.read(addedWindowChoiceProvider.notifier).choose,
              ),
      ),
      card: (context, rows, i) =>
          _songCard(rows, i, 'added', l10n.homeShelfAdded),
    );
  }
}

/// Kí ức: songs played around this day last year.
class HomeMemoriesShelf extends ConsumerWidget {
  const HomeMemoriesShelf({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final (:rows, :loading) = _settled(ref.watch(homeMemoriesProvider));
    return HomeShelf<TrackInfo>(
      title: l10n.homeShelfMemories,
      kind: HomeCardKind.song,
      rows: rows,
      loading: loading,
      emptyText: l10n.homeMemoriesEmpty,
      onSeeAll: () => openLibraryPage<void>(context, HomeLocations.memories),
      card: (context, rows, i) =>
          _songCard(rows, i, 'memories', l10n.homeShelfMemories),
    );
  }
}

/// Album gần đây.
class HomeAlbumsShelf extends ConsumerWidget {
  const HomeAlbumsShelf({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final (:rows, :loading) = _settled(ref.watch(homeAlbumsProvider));
    return HomeShelf(
      title: l10n.homeShelfAlbums,
      kind: HomeCardKind.album,
      rows: rows,
      loading: loading,
      emptyText: l10n.homeAlbumsEmpty,
      onSeeAll: () => openLibraryPage<void>(context, HomeLocations.albums),
      card: (context, rows, i) => AlbumCard(album: rows[i]),
    );
  }
}

/// Nghệ sĩ gần đây.
class HomeArtistsShelf extends ConsumerWidget {
  const HomeArtistsShelf({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final (:rows, :loading) = _settled(ref.watch(homeArtistsProvider));
    return HomeShelf(
      title: l10n.homeShelfArtists,
      kind: HomeCardKind.artist,
      rows: rows,
      loading: loading,
      emptyText: l10n.homeArtistsEmpty,
      onSeeAll: () => openLibraryPage<void>(context, HomeLocations.artists),
      card: (context, rows, i) => ArtistCard(artist: rows[i]),
    );
  }
}
