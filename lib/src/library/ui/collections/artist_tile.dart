import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../media/domain/library_keys.dart';
import '../../../media/domain/play_context.dart';
import '../../domain/browse/browse_items.dart';
import '../../domain/browse/list_sort.dart';
import '../../domain/browse/song_scope.dart';
import '../../state/browse/list_prefs_providers.dart';
import '../browse/item_covers.dart';
import '../browse/library_labels.dart';
import '../browse/library_navigation.dart';
import '../browse/play_actions.dart';
import '../library_locations.dart';
import '../menus/menu_origin.dart';
import '../menus/more_button.dart';
import '../menus/open_menu.dart';

final _log = Logger('library.artist_tile');

void _open(BuildContext context, ArtistSummary artist, ArtistRole role) {
  final key = ArtistKey.decode(artist.key);
  if (key == null) {
    _log.warning('undecodable artist key: ${artist.key}');
    return;
  }
  openLibraryPage(
    context,
    role == ArtistRole.composer
        ? LibraryLocations.composer(key)
        : LibraryLocations.artist(key),
  );
}

void _menu(
  BuildContext context,
  ArtistSummary artist,
  ArtistRole role,
  MenuOrigin origin, {
  bool viaKeyboard = false,
}) {
  final key = ArtistKey.decode(artist.key);
  if (key == null) {
    _log.warning('undecodable artist key: ${artist.key}');
    return;
  }
  if (role == ArtistRole.composer) {
    openComposerMenu(context, key, origin: origin, viaKeyboard: viaKeyboard);
  } else {
    openArtistMenu(context, key, origin: origin, viaKeyboard: viaKeyboard);
  }
}

/// Artist (or composer) row: round photo, name / `N albums` (or `Composer`) /
/// `M songs • length`, ▶ plays every song. The photo is the cover of the
/// artist's newest album that has one (the summary carries it), else a letter
/// placeholder.
class ArtistTile extends ConsumerWidget {
  const ArtistTile({
    super.key,
    required this.artist,
    this.role = ArtistRole.artist,
    this.origin = const MenuOrigin.list(),
  });

  final ArtistSummary artist;
  final ArtistRole role;

  /// The page the tile is on, so its menu never links back to it.
  final MenuOrigin origin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    return KContextRegion(
      onOpen: (at) =>
          _menu(context, artist, role, origin, viaKeyboard: at == null),
      child: KMediaCard(
        title: artist.name,
        line2: role == ArtistRole.composer
            ? l10n.libraryInfoComposer
            : l10n.libraryAlbumCount(artist.albumCount),
        line3:
            '${l10n.librarySongCount(artist.trackCount)} • '
            '${formatTotalDuration(l10n, artist.durationMs)}',
        leading: ArtistCover(
          itemKey: artist.key,
          name: artist.name,
          coverKey: artist.coverKey,
          remoteCover: artist.remoteCover,
          dimension: KMediaCard.coverSize,
        ),
        circleLeading: true,
        onAction: () => _play(ref, context),
        actionLabel: l10n.libraryPlayArtist,
        trailing: LibraryMoreButton(
          onPressed: ({required viaKeyboard}) =>
              _menu(context, artist, role, origin, viaKeyboard: viaKeyboard),
        ),
        onTap: () => _open(context, artist, role),
      ),
    );
  }

  Future<void> _play(WidgetRef ref, BuildContext context) async {
    final key = ArtistKey.decode(artist.key);
    if (key == null) {
      _log.warning('undecodable artist key: ${artist.key}');
      return;
    }
    final isComposer = role == ArtistRole.composer;
    final scope = isComposer ? SongScope.composer(key) : SongScope.artist(key);
    final item = isComposer ? 'composer:${artist.key}' : artist.key;
    await playScope(
      ref,
      context,
      scope,
      BrowseList.detailSongs,
      PlayContext(PlayContextKind.artist, ref: artist.key, label: artist.name),
      // As its page: an album artist plays what it sings, and what it owns
      // only when it sings nothing.
      orElse: role == ArtistRole.albumArtist
          ? SongScope.albumArtist(key)
          : null,
      // The order the detail page shows.
      sort: ref.read(
        detailSortProvider((list: BrowseList.detailSongs, item: item)),
      ),
    );
  }
}

/// Artist (or composer) tile of the grid: round photo, name, `N songs`.
class ArtistCard extends StatelessWidget {
  const ArtistCard({
    super.key,
    required this.artist,
    this.role = ArtistRole.artist,
    this.origin = const MenuOrigin.list(),
    this.onOpened,
    this.placeName,
  });

  final ArtistSummary artist;
  final ArtistRole role;

  /// Named before the song count, in a list that mixes several places.
  final String? placeName;

  /// The card was tapped, before its page opens.
  final VoidCallback? onOpened;

  /// The page the card is on, so its menu never links back to it.
  final MenuOrigin origin;

  @override
  Widget build(BuildContext context) {
    return KContextRegion(
      onOpen: (at) =>
          _menu(context, artist, role, origin, viaKeyboard: at == null),
      child: KGridCard(
        circle: true,
        title: artist.name,
        subtitle: [
          ?placeName,
          AppLocalizations.of(context).librarySongCount(artist.trackCount),
        ].join(' · '),
        onTap: () {
          onOpened?.call();
          _open(context, artist, role);
        },
        menuLabel: AppLocalizations.of(context).libraryMenuMore,
        onMenu: () => _menu(context, artist, role, origin, viaKeyboard: true),
        coverBuilder: (context, side) => ArtistCover(
          itemKey: artist.key,
          name: artist.name,
          coverKey: artist.coverKey,
          remoteCover: artist.remoteCover,
          dimension: side,
        ),
      ),
    );
  }
}
