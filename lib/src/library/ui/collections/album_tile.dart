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
import '../browse/library_fast_scroll.dart';
import '../browse/library_labels.dart';
import '../browse/library_navigation.dart';
import '../browse/play_actions.dart';
import '../library_locations.dart';
import '../menus/menu_origin.dart';
import '../menus/more_button.dart';
import '../menus/open_menu.dart';

/// `artist • year` (list) or `artist · year` (grid): whichever parts exist;
/// [variousArtists] when [album.isVa]; [unknown] when neither artist nor year
/// exists.
String albumByLine(
  AlbumSummary album, {
  String separator = ' • ',
  String unknown = '',
  String? variousArtists,
}) {
  final artist = album.isVa
      ? variousArtists
      : (album.artist != null && album.artist!.isNotEmpty
            ? album.artist!
            : null);
  final line = [
    if (artist != null && artist.isNotEmpty) artist,
    if (album.year != null) '${album.year}',
  ].join(separator);
  return line.isEmpty ? unknown : line;
}

/// Subtitle for an album card in the Singles & EPs shelf: `Single · 2021` or
/// `EP · 2018` (falls back to [albumByLine] when no single/ep tag is present).
String albumReleaseTypeLine(
  AppLocalizations l10n,
  AlbumSummary album, {
  String separator = ' · ',
}) {
  final label = switch (album.releaseType?.trim().toLowerCase()) {
    'single' => l10n.libraryReleaseSingle,
    'ep' => l10n.libraryReleaseEp,
    _ => null,
  };
  if (label == null) {
    return albumByLine(
      album,
      separator: separator,
      unknown: l10n.libraryInfoUnknownArtist,
      variousArtists: l10n.libraryVariousArtists,
    );
  }
  return [label, if (album.year != null) '${album.year}'].join(separator);
}

final _log = Logger('library.album_tile');

void _open(BuildContext context, AlbumSummary album) {
  final key = AlbumKey.decode(album.key);
  if (key == null) {
    _log.warning('undecodable album key: ${album.key}');
    return;
  }
  openLibraryPage(context, LibraryLocations.album(key));
}

void _menu(
  BuildContext context,
  AlbumSummary album,
  MenuOrigin origin, {
  bool viaKeyboard = false,
}) {
  final key = AlbumKey.decode(album.key);
  if (key == null) {
    _log.warning('undecodable album key: ${album.key}');
    return;
  }
  openAlbumMenu(context, key, origin: origin, viaKeyboard: viaKeyboard);
}

/// Album row: cover, title / `artist • year` / `N songs • M min`, ▶ plays the
/// whole album. Gets its summary by value, so it watches nothing.
class AlbumTile extends ConsumerWidget {
  const AlbumTile({
    super.key,
    required this.album,
    this.origin = const MenuOrigin.list(),
    this.subtitle,
    this.showPlay = true,
    this.detailLine,
    this.detailAction,
    this.dimmed = false,
  });

  /// Second line in place of `artist • year`.
  final String? subtitle;

  /// False leaves the ▶ out.
  final bool showPlay;

  final AlbumSummary album;

  /// Third line in place of the usual one.
  final String? detailLine;

  /// A button before the ⋮.
  final Widget? detailAction;

  /// Dims the row, which still answers a tap.
  final bool dimmed;

  /// The page the tile is on, so its menu never links back to it.
  final MenuOrigin origin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    return KContextRegion(
      onOpen: (at) => _menu(context, album, origin, viaKeyboard: at == null),
      child: KMediaCard(
        dimmed: dimmed,
        title: album.title,
        line2:
            subtitle ??
            albumByLine(
              album,
              unknown: l10n.libraryInfoUnknownArtist,
              variousArtists: l10n.libraryVariousArtists,
            ),
        line3:
            detailLine ??
            l10n.libraryAlbumStats(
              album.trackCount,
              minutesOf(album.durationMs),
            ),
        leading: AlbumCover(
          itemKey: album.key,
          coverKey: album.coverKey,
          remoteCover: album.remoteCover,
          dimension: KMediaCard.coverSize,
          radius: KMediaCard.coverRadius,
        ),
        onAction: showPlay ? () => _play(ref, context) : null,
        actionLabel: l10n.libraryPlayAlbum,
        trailing: withRowAction(
          detailAction,
          LibraryMoreButton(
            onPressed: ({required viaKeyboard}) =>
                _menu(context, album, origin, viaKeyboard: viaKeyboard),
          ),
        ),
        onTap: () => _open(context, album),
      ),
    );
  }

  Future<void> _play(WidgetRef ref, BuildContext context) async {
    final key = AlbumKey.decode(album.key);
    if (key == null) {
      _log.warning('undecodable album key: ${album.key}');
      return;
    }
    await playScope(
      ref,
      context,
      SongScope.album(key),
      BrowseList.albumTracks,
      PlayContext(PlayContextKind.album, ref: album.key, label: album.title),
      // The order the album page shows.
      sort: ref.read(
        detailSortProvider((list: BrowseList.albumTracks, item: album.key)),
      ),
    );
  }
}

/// Widest an album card may be: cells of at most 200 with an 8 gap, so
/// columns = ⌈width / 200⌉ like the old app.
const double albumCardMaxWidth = 192;

/// Gap between album cards.
const double albumCardSpacing = KSpace.x2;

/// Every album grid (Albums page, See all): filled [AlbumCard]s, at most
/// [albumCardMaxWidth] wide.
class AlbumGrid extends StatelessWidget {
  const AlbumGrid({
    super.key,
    required this.albums,
    required this.padding,
    this.origin = const MenuOrigin.list(),
    this.fastScrollTarget,
    this.showReleaseType = false,
    this.onOpened,
  });

  final List<AlbumSummary> albums;

  /// A card was tapped, before its page opens.
  final VoidCallback? onOpened;
  final EdgeInsets padding;
  final MenuOrigin origin;

  /// Set when a fast scroller covers the grid (the Albums tab).
  final KFastScrollTargetController? fastScrollTarget;

  /// Show `Single · year` / `EP · year` instead of `artist · year` on cards.
  final bool showReleaseType;

  @override
  Widget build(BuildContext context) {
    final footer = KGridCard.footerExtent(
      MediaQuery.textScalerOf(context),
      filled: true,
    );
    Widget card(BuildContext context, int i) => AlbumCard(
      album: albums[i],
      origin: origin,
      showReleaseType: showReleaseType,
      onOpened: onOpened,
    );
    final target = fastScrollTarget;
    if (target != null) {
      return fastScrollGrid(
        target: target,
        itemCount: albums.length,
        maxTileWidth: albumCardMaxWidth,
        spacing: albumCardSpacing,
        footerExtent: footer,
        padding: padding,
        itemBuilder: card,
      );
    }
    return KCollectionGrid(
      itemCount: albums.length,
      maxTileWidth: albumCardMaxWidth,
      spacing: albumCardSpacing,
      footerExtent: footer,
      padding: padding,
      itemBuilder: card,
    );
  }
}

/// Album card of the grid: filled card, square cover, title, `artist · year`
/// (or `Single · year` / `EP · year` when [showReleaseType] is true).
class AlbumCard extends StatelessWidget {
  const AlbumCard({
    super.key,
    required this.album,
    this.origin = const MenuOrigin.list(),
    this.showReleaseType = false,
    this.onOpened,
  });

  final AlbumSummary album;

  /// The card was tapped, before its page opens.
  final VoidCallback? onOpened;

  /// The page the card is on, so its menu never links back to it.
  final MenuOrigin origin;

  /// Show the release type (`Single` / `EP`) instead of the artist name.
  final bool showReleaseType;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return KContextRegion(
      onOpen: (at) => _menu(context, album, origin, viaKeyboard: at == null),
      child: KGridCard(
        filled: true,
        title: album.title,
        subtitle: showReleaseType
            ? albumReleaseTypeLine(l10n, album)
            : albumByLine(
                album,
                separator: ' · ',
                unknown: l10n.libraryInfoUnknownArtist,
                variousArtists: l10n.libraryVariousArtists,
              ),
        onTap: () {
          onOpened?.call();
          _open(context, album);
        },
        menuLabel: AppLocalizations.of(context).libraryMenuMore,
        onMenu: () => _menu(context, album, origin, viaKeyboard: true),
        coverBuilder: (context, side) => AlbumCover(
          itemKey: album.key,
          coverKey: album.coverKey,
          remoteCover: album.remoteCover,
          dimension: side,
          radius: KGridCard.filledCoverRadius,
        ),
      ),
    );
  }
}
