import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../extension/state/extension_providers.dart';
import '../../../extension/state/registry_entries.dart';
import '../../../media/domain/library_keys.dart';
import '../../../media/domain/play_context.dart';
import '../../../media/domain/track_id.dart';
import '../../domain/browse/browse_items.dart';
import '../../domain/browse/list_sort.dart';
import '../../domain/browse/menu_targets.dart';
import '../../domain/browse/song_scope.dart';
import '../../domain/library_tabs.dart';
import '../../state/browse/detail_providers.dart';
import '../../state/custom_cover_providers.dart';
import '../browse/item_covers.dart';
import '../browse/library_labels.dart';
import '../browse/library_navigation.dart';
import '../library_locations.dart';
import '../menus/menu_origin.dart';
import '../menus/open_menu.dart';
import 'detail_header.dart';
import 'detail_tint.dart';
import 'detail_songs.dart';

final _log = Logger('library.album_page');

/// Album page: cover, name, artist link with the year, counts and buttons (a
/// left column on a wide page), then the album's songs in track order with
/// their numbers. The page takes a soft tint from the cover it shows.
///
/// When an edit moves all its songs to another album key, the page replaces
/// its address with that of the album holding most of them.
class AlbumPage extends ConsumerStatefulWidget {
  const AlbumPage({super.key, required this.albumId});

  /// The encoded `AlbumKey` of the location.
  final String albumId;

  static final String _fallback = LibraryLocations.list(LibraryTab.albums);

  @override
  ConsumerState<AlbumPage> createState() => _AlbumPageState();
}

class _AlbumPageState extends ConsumerState<AlbumPage> {
  /// The songs the album last had; kept when it empties.
  List<TrackId> _songIds = const [];
  bool _following = false;

  /// The songs did not move to another album: they are gone.
  bool _gone = false;

  @override
  void didUpdateWidget(AlbumPage old) {
    super.didUpdateWidget(old);
    if (old.albumId == widget.albumId) return;
    _songIds = const [];
    _following = false;
    _gone = false;
  }

  Future<void> _follow(GoRouter router, LocalKey page) async {
    AlbumKey? next;
    try {
      next = await ref.read(albumHoldingProvider)(_songIds);
    } on Object catch (e, st) {
      _log.warning('finding where the album went failed', e, st);
    }
    if (!mounted) return;
    if (next == null || next.encode() == widget.albumId) {
      // Gone for real: removed songs, not moved ones.
      setState(() => _gone = true);
    } else if (router.state.pageKey == page) {
      unawaited(router.replace<void>(LibraryLocations.album(next)));
    } else {
      // Covered meanwhile: tried again when this page is on top.
      _following = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final albumId = widget.albumId;
    final fallback = AlbumPage._fallback;
    final key = AlbumKey.decode(albumId);
    if (key == null) return DetailNotFound(fallback: fallback);
    final detail = ref.watch(albumDetailProvider(key));
    final album = detail.value;
    final ids = ref.watch(albumSongIdsProvider(key)).value;
    if (ids != null && ids.isNotEmpty) _songIds = ids;
    if (album == null) {
      if (!detail.hasValue) {
        return DetailPending(
          fallback: fallback,
          onRetry: detail.hasError
              ? () => ref.invalidate(albumDetailProvider(key))
              : null,
        );
      }
      if (_gone || _songIds.isEmpty) return DetailNotFound(fallback: fallback);
      // `replace` acts on the page on top: wait until that is this one.
      final router = GoRouter.of(context);
      final page = GoRouterState.of(context).pageKey;
      return ListenableBuilder(
        listenable: router.routerDelegate,
        builder: (context, _) {
          if (!_following && router.state.pageKey == page) {
            _following = true;
            unawaited(_follow(router, page));
          }
          return DetailPending(fallback: fallback);
        },
      );
    }
    _following = false;
    _gone = false;
    final coverKey = album.coverKey;
    final tint = watchDetailTint(ref, (
      kind: CustomCoverKind.album,
      itemKey: albumId,
    ), coverKey);
    final playContext = PlayContext(
      PlayContextKind.album,
      ref: albumId,
      label: album.title,
    );
    final scope = SongScope.album(key);
    final headerLine = ref.watch(localCopiesUiProvider)?.headerLine;
    final l10n = AppLocalizations.of(context);
    return DetailFrame(
      title: album.title,
      fallback: fallback,
      tint: tint,
      child: DetailSongsHost(
        key: ValueKey(albumId),
        list: BrowseList.albumTracks,
        item: albumId,
        scope: scope,
        playContext: playContext,
        durationMs: album.durationMs,
        showNumber: true,
        numberMax: album.maxTrackNo,
        showAlbum: false,
        builder: (context, songs, fastScroll) => KDetailLayout(
          fastScroll: fastScroll,
          header: KDetailHero(
            coverBuilder: (context, side, radius) => AlbumCover(
              itemKey: albumId,
              coverKey: album.coverKey,
              remoteCover: album.remoteCover,
              dimension: side,
              radius: radius,
            ),
            title: album.title,
            line2: _artistLine(
              context,
              l10n,
              ref.watch(albumOwnersProvider(key)).value,
              album,
            ),
            line3: [
              l10n.librarySongCount(album.trackCount),
              formatTotalDuration(l10n, album.durationMs),
            ].join(' · '),
            status: headerLine == null
                ? null
                : drawLocalCopies(
                    'headerLine',
                    () => headerLine(
                      context,
                      KeepTarget(
                        trackIds: [for (final id in _songIds) id.value],
                        kind: 'album',
                        key: albumId,
                        title: album.title,
                      ),
                    ),
                  ),
            actions: DetailActions(
              scope: scope,
              list: BrowseList.albumTracks,
              item: albumId,
              playContext: playContext,
              onMenu: (c, {required viaKeyboard}) => openAlbumMenu(
                c,
                key,
                origin: const MenuOrigin.own(),
                viaKeyboard: viaKeyboard,
              ),
            ),
          ),
          slivers: songs,
        ),
      ),
    );
  }

  /// Second line: Various Artists (plain text, no link), else the album's
  /// owners as links (each opening its artist page), else plain display artist,
  /// followed by the year; null when the album has neither.
  KDetailLine? _artistLine(
    BuildContext context,
    AppLocalizations l10n,
    List<ArtistRef>? owners,
    AlbumSummary album,
  ) {
    final year = album.year?.toString();
    if (album.isVa) {
      return KDetailLine(text: l10n.libraryVariousArtists, trailing: year);
    }
    if (owners != null && owners.isNotEmpty) {
      if (owners.length == 1) {
        final only = owners.single;
        return KDetailLine(
          text: only.name,
          onTap: () =>
              openLibraryPage(context, LibraryLocations.artist(only.key)),
          trailing: year,
        );
      }
      return KDetailLine.links(
        links: [
          for (final o in owners)
            KDetailLineLink(
              text: o.name,
              onTap: () =>
                  openLibraryPage(context, LibraryLocations.artist(o.key)),
            ),
        ],
        trailing: year,
      );
    }
    final name = album.artist;
    if (name == null || name.isEmpty) {
      return year == null ? null : KDetailLine(text: year);
    }
    return KDetailLine(text: name, trailing: year);
  }
}
