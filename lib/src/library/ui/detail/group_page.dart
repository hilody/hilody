import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../media/domain/library_keys.dart';
import '../../../media/domain/play_context.dart';
import '../../domain/browse/detail_data.dart';
import '../../domain/browse/list_sort.dart';
import '../../domain/browse/song_scope.dart';
import '../../domain/library_tabs.dart';
import '../../state/browse/collection_providers.dart';
import '../../state/browse/detail_expand_providers.dart';
import '../../state/browse/detail_providers.dart';
import '../../state/browse/shelf_block_providers.dart';
import '../browse/group_play.dart';
import '../browse/library_labels.dart';
import '../browse/library_list_scaffold.dart';
import '../browse/library_navigation.dart';
import '../library_locations.dart';
import '../menus/menu_origin.dart';
import '../menus/open_menu.dart';
import 'detail_header.dart';
import 'detail_songs.dart';
import 'see_all_page.dart';

/// Which kind of group a page or see-all grid shows.
enum GroupKind { genre, language }

/// A genre or language named by a location: its song scope and, for a
/// genre, the stored key. A language [code] of null is the "unknown" group.
class GroupTarget {
  const GroupTarget._(this.kind, this.id, this.scope, this.genreKey, this.code);

  final GroupKind kind;

  /// The id as it appears in the location.
  final String id;
  final SongScope scope;
  final String? genreKey;
  final String? code;

  /// Reads [id] of a location; null when it is not a valid id.
  static GroupTarget? parse(GroupKind kind, String id) {
    if (kind == GroupKind.language && id == '_unknown') {
      return GroupTarget._(
        kind,
        id,
        const SongScope.language(null),
        null,
        null,
      );
    }
    final decoded = decodeKey(id);
    if (decoded == null || decoded.isEmpty) return null;
    return kind == GroupKind.genre
        ? GroupTarget._(kind, id, SongScope.genre(decoded), decoded, null)
        : GroupTarget._(kind, id, SongScope.language(decoded), null, decoded);
  }

  PlayContextKind get playKind => kind == GroupKind.genre
      ? PlayContextKind.genre
      : PlayContextKind.language;

  LibraryTab get tab =>
      kind == GroupKind.genre ? LibraryTab.genres : LibraryTab.languages;

  String get fallback => LibraryLocations.list(tab);
}

/// Name of a group (the genre as stored, the language in its names), loading
/// while the genre list is; data null = not found.
AsyncValue<String?> groupName(
  WidgetRef ref,
  AppLocalizations l10n,
  GroupTarget target,
) {
  if (target.kind == GroupKind.language) {
    return AsyncData(languageDisplayName(l10n, target.code));
  }
  return ref.watch(genreNameProvider(target.genreKey!));
}

/// Genre or language page: a colour banner (the name, songs and length,
/// buttons), the artist and album shelves when they have two items or more,
/// then every song. The "unknown" language page says in the banner that its
/// songs have no language tag and explains it under the banner.
class GroupPage extends ConsumerWidget {
  const GroupPage({super.key, required this.kind, required this.id});

  final GroupKind kind;
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final target = GroupTarget.parse(kind, id);
    final fallback = LibraryLocations.list(
      kind == GroupKind.genre ? LibraryTab.genres : LibraryTab.languages,
    );
    if (target == null) return DetailNotFound(fallback: fallback);
    final l10n = AppLocalizations.of(context);
    final name = groupName(ref, l10n, target);
    final totals = ref.watch(groupTotalsProvider(target.scope));
    final title = name.value;
    final stats = totals.value;
    if (title == null || stats == null) {
      return (name.hasValue && title == null) ||
              (totals.hasValue && stats?.tracks == 0)
          ? DetailNotFound(fallback: fallback)
          : DetailPending(
              fallback: fallback,
              onRetry: !name.hasError && !totals.hasError
                  ? null
                  : () {
                      // A genre's name is worked out from the summaries.
                      ref.invalidate(genreSummariesProvider);
                      ref.invalidate(groupTotalsProvider(target.scope));
                    },
            );
    }
    if (stats.tracks == 0) return DetailNotFound(fallback: fallback);
    final shelves = ref.watch(groupShelvesProvider(target.scope)).value;
    final language = kind == GroupKind.language;
    final unknown = language && target.code == null;
    final pageKey = '${kind.name}:$id';
    final expanded = ref.watch(
      detailDescriptionExpandedProvider.select((s) => s.contains(pageKey)),
    );
    final playContext = language
        ? languagePlayContext(target.code, title)
        : genrePlayContext(target.genreKey!, title);
    return DetailFrame(
      title: title,
      fallback: fallback,
      child: DetailSongsHost(
        list: BrowseList.detailSongs,
        item: pageKey,
        scope: target.scope,
        playContext: playContext,
        durationMs: stats.durationMs,
        builder: (context, songs, fastScroll) => fastScroll.wrap(
          CustomScrollView(
            controller: fastScroll.controller,
            slivers: [
              SliverPadding(
                padding: EdgeInsets.symmetric(
                  horizontal: libraryGutter(context),
                  vertical: KSpace.x2,
                ),
                sliver: SliverToBoxAdapter(
                  child: KColorBanner(
                    seed: title,
                    icon: language
                        ? (target.code == null ? KIcons.help : KIcons.languages)
                        : KIcons.genres,
                    headline: title,
                    lines: [
                      if (unknown) l10n.libraryLanguageNoTag,
                      [
                        l10n.librarySongCount(stats.tracks),
                        formatTotalDuration(l10n, stats.durationMs),
                      ].join(' · '),
                    ],
                    actions: DetailActions(
                      scope: target.scope,
                      list: BrowseList.detailSongs,
                      item: pageKey,
                      playContext: playContext,
                      onMenu: (c, {required viaKeyboard}) => language
                          ? openLanguageMenu(
                              c,
                              target.code,
                              origin: const MenuOrigin.own(),
                              viaKeyboard: viaKeyboard,
                            )
                          : openGenreMenu(
                              c,
                              genreKey: target.genreKey!,
                              name: title,
                              origin: const MenuOrigin.own(),
                              viaKeyboard: viaKeyboard,
                            ),
                    ),
                  ),
                ),
              ),
              if (unknown)
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    libraryGutter(context),
                    KSpace.x1,
                    libraryGutter(context),
                    KSpace.x3,
                  ),
                  sliver: SliverToBoxAdapter(
                    child: KDetailDescription(
                      text: l10n.libraryLanguageUnknownNote,
                      expanded: expanded,
                      onExpandedChanged: (v) => ref
                          .read(detailDescriptionExpandedProvider.notifier)
                          .set(pageKey, v),
                      moreLabel: l10n.libraryShowMore,
                      lessLabel: l10n.libraryShowLess,
                    ),
                  ),
                ),
              ..._shelves(context, l10n, target, shelves),
              ...songs,
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _shelves(
    BuildContext context,
    AppLocalizations l10n,
    GroupTarget target,
    GroupShelves? shelves,
  ) {
    if (shelves == null) return const [];
    return [
      if (shelves.artists.length >= 2)
        SliverToBoxAdapter(
          child: ArtistShelf(
            title: l10n.libraryTabArtists,
            artists: shelves.artists,
            onSeeAll: () =>
                openLibraryPage(context, SeeAllLocations.groupArtists(target)),
          ),
        ),
      if (shelves.albums.length >= 2)
        SliverToBoxAdapter(
          child: AlbumShelf(
            title: l10n.libraryTabAlbums,
            kind: ShelfBlockKind.albums,
            albums: shelves.albums,
            onSeeAll: () =>
                openLibraryPage(context, SeeAllLocations.groupAlbums(target)),
          ),
        ),
    ];
  }
}
