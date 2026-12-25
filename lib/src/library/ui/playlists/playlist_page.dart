import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/playlists/playlist_ids.dart';
import '../../state/custom_cover_providers.dart';
import '../../state/playlists/playlist_page_controller.dart';
import '../../state/playlists/playlist_providers.dart';
import '../detail/detail_header.dart';
import '../library_locations.dart';
import '../playlist_common/first_picture_tint.dart';
import '../playlist_common/playlist_labels.dart';
import '../../../../l10n/gen/app_localizations.dart';
import 'page/playlist_edit_mode.dart';
import 'page/playlist_edit_toggle.dart';
import '../browse/list_filter.dart';
import '../browse/page_layer_scope.dart';
import 'page/playlist_hero.dart';
import 'page/playlist_page_states.dart';
import 'page/playlist_songs_slivers.dart';

/// One playlist, or Favorites (uid `favorites`): the frame with the cover
/// tint, the hero (a left column on a wide page) and the songs.
///
/// Favorites is also a sidebar item: on desktop its header stays a root
/// header (no back button) in every state; on mobile every playlist page is
/// a child of the tab and has one.
class PlaylistPage extends ConsumerStatefulWidget {
  const PlaylistPage({super.key, required this.uid});

  final String uid;

  @override
  ConsumerState<PlaylistPage> createState() => _PlaylistPageState();
}

class _PlaylistPageState extends ConsumerState<PlaylistPage> {
  /// Edit mode lives and dies with this page.
  final PlaylistEditMode _edit = PlaylistEditMode();

  /// The filter of the songs part; here so Back / Esc can close it.
  final ListFilter _filter = ListFilter();

  /// Owns Esc while a layer (edit mode, the filter) is open: focus sits in the
  /// page then, so the desktop shell's own Esc (history back) is not asked and
  /// the page is not left.
  final FocusNode _focus = FocusNode(
    debugLabel: 'PlaylistPage',
    skipTraversal: true,
  );

  @override
  void dispose() {
    _edit.dispose();
    _filter.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// Back and Esc close one layer: edit mode first (it restores the sort and
  /// the filter), then the filter. A drag in progress ends first; the key is
  /// still the page's.
  bool _closeTop() {
    if (_edit.editing) {
      if (!_edit.dragging) _edit.exit();
      return true;
    }
    if (_filter.open) {
      _filter.close();
      return true;
    }
    return false;
  }

  String get uid => widget.uid;

  @override
  Widget build(BuildContext context) {
    final isFavorites = uid == PlaylistUids.favorites;
    final showBack =
        !(isFavorites && FormFactor.of(context) == FormFactor.desktop);
    final async = ref.watch(playlistPageProvider(uid).select((s) => s.detail));
    final detail = async.value;
    if (detail == null) {
      return async.hasValue
          ? PlaylistNotFound(showBack: showBack)
          : PlaylistPending(
              showBack: showBack,
              // Not the page provider: it only holds what this one answers.
              onRetry: async.hasError
                  ? () => ref.invalidate(playlistDetailProvider(uid))
                  : null,
            );
    }
    final summary = detail.summary;
    // Favorites has no custom cover: its tint comes from the first picture of
    // its automatic cover (the newest favourite), a plugin cover included.
    final tint = isFavorites
        ? watchFirstPictureTint(ref, summary.autoCovers.firstOrNull)
        : watchPlaylistTint(ref, (
            kind: CustomCoverKind.playlist,
            itemKey: uid,
          ), summary.autoCovers.firstOrNull);
    return ListenableBuilder(
      listenable: Listenable.merge([_edit, _filter]),
      builder: (context, child) => PageLayerScope(
        active: _edit.editing || _filter.open,
        closeTop: _closeTop,
        focusNode: _focus,
        child: child!,
      ),
      child: ListenableBuilder(
        listenable: _edit,
        builder: (context, _) => DetailFrame(
          title: playlistDisplayName(AppLocalizations.of(context), summary),
          fallback: LibraryLocations.playlists,
          tint: tint,
          showBack: showBack,
          // Only a playlist with entries has something to edit.
          actions: [
            if (detail.entries.isNotEmpty || _edit.editing)
              PlaylistEditToggle(
                editing: _edit.editing,
                onPressed: _edit.dragging ? null : _edit.toggle,
              ),
          ],
          child: PlaylistSongsHost(
            detail: detail,
            edit: _edit,
            filter: _filter,
            pageFocus: _focus,
            builder: (context, slivers, serving, play, fastScroll) =>
                KDetailLayout(
                  fastScroll: fastScroll,
                  header: PlaylistHero(
                    detail: detail,
                    serving: serving,
                    onPlay: play,
                    editing: _edit.editing,
                  ),
                  slivers: slivers,
                ),
          ),
        ),
      ),
    );
  }
}
