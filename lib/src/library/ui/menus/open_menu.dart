import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderContainer;

import '../../../media/domain/library_keys.dart';
import '../../../media/domain/track_info.dart';
import '../../domain/browse/folder_tree.dart';
import '../../state/browse/song_list_providers.dart'
    show trackRowLoaderProvider;
import '../info/open_song_info.dart' show showSongInfo;
import 'menu_loaders.dart';
import 'menu_model.dart';
import 'menu_origin.dart';
import 'menu_presenter.dart';
import 'song_menu.dart' show withSongPageRows;

/// Opens a menu built by [build] (data loading and spec building, off the
/// widget tree). Throwing `ItemGoneException` shows the "not found" toast and
/// no menu; any other failure shows the load-failed toast.
Future<void> openMenu(
  BuildContext context,
  Future<MenuSpec> Function(ProviderContainer container, MenuEnv env) build, {
  bool viaKeyboard = false,
}) => presentMenu(context, build, viaKeyboard: viaKeyboard);

/// Opens the menu of a song in the fixed group order. [origin] is the page
/// the song is listed on. [playlistGroup] is split into Group 1 (context) and
/// Group 5 (removal); [favoriteRow] false leaves out the body heart row when
/// [queueButtons] is false. The header's `›` (and Alt+Enter) opens the song
/// info over the menu; the heart control follows the favorite mark while the
/// menu is open.
///
/// For contextual callers (Now Playing, Queue): [leadingGroup] is Group 1
/// (Context), [selectRow] and [queueButtons] false leave out "Select" and the
/// sticky action bar, [selectReplacement] replaces the "Select" row,
/// [tailGroup] is Group 5 ("Remove from here", always last on root), and
/// [openLyrics] replaces what the lyrics row opens. The returned future waits
/// for any `MenuAction.run` chosen in the menu to finish.
///
/// [fallback] builds the menu shown when the song's data cannot be read (see
/// [presentMenu]). [stillWanted] as there.
///
/// A menu opened over the song info ([headerCloses]) has a `›` that only
/// closes the menu (the info is right under it), and [beforeNavigate] runs
/// before a "Go to" row opens its page so the info can close first.
Future<void> openSongMenu(
  BuildContext context,
  TrackInfo info, {
  MenuOrigin origin = const MenuOrigin.list(),
  bool viaKeyboard = false,
  List<MenuItemSpec> playlistGroup = const [],
  bool favoriteRow = true,
  bool headerCloses = false,
  bool reread = false,
  VoidCallback? beforeNavigate,
  bool selectRow = true,
  bool queueButtons = true,
  bool askRow = true,
  List<MenuItemSpec> leadingGroup = const [],
  MenuItemSpec? selectReplacement,
  List<MenuItemSpec> tailGroup = const [],
  Future<bool> Function(BuildContext context)? openLyrics,
  VoidCallback? cleanup,
  VoidCallback? onMenuDisposed,
  MenuSpec Function()? fallback,
  bool Function()? stillWanted,
}) {
  final liveLyrics = ValueNotifier<String>('');
  var stopped = false;
  VoidCallback? stopLyrics;
  // Also stops the load still running behind a short menu.
  void abandon() {
    stopped = true;
    stopLyrics?.call();
    stopLyrics = null;
  }

  return presentMenu(
    context,
    (container, env) async => withSongPageRows(
      await songMenuSpec(
        container,
        env,
        // [info] may predate an edit saved since the caller read it.
        reread
            ? (await container.read(trackRowLoaderProvider)([info.id]))
                      .firstOrNull ??
                  info
            : info,
        origin,
        openLyrics: openLyrics,
        beforeNavigate: beforeNavigate,
        useActionBar: queueButtons,
        liveLyricsLabel: liveLyrics,
        onLyricsWatch: (stop) => stopLyrics = stop,
        abandoned: () => stopped,
      ),
      l10n: env.l10n,
      playlistGroup: playlistGroup,
      favoriteRow: favoriteRow,
      selectRow: selectRow,
      queueButtons: queueButtons,
      askRow: askRow,
      leadingGroup: leadingGroup,
      selectReplacement: selectReplacement,
      tailGroup: tailGroup,
    ),
    viaKeyboard: viaKeyboard,
    fallback: fallback == null
        ? null
        : () {
            abandon();
            return fallback();
          },
    stillWanted: stillWanted,
    beforeNavigate: beforeNavigate,
    favoriteOf: favoriteRow ? info.id : null,
    cleanup: () {
      abandon();
      cleanup?.call();
    },
    onMenuDisposed: () {
      liveLyrics.dispose();
      onMenuDisposed?.call();
    },
    onHeaderTap: (root, viaKeyboard) {
      if (headerCloses) {
        Navigator.of(root, rootNavigator: true).pop();
      } else {
        unawaited(
          showSongInfo(
            root,
            info,
            origin: origin,
            playlistGroup: playlistGroup,
            favoriteRow: favoriteRow,
            menuBelow: true,
            viaKeyboard: viaKeyboard,
            beforeNavigate: beforeNavigate,
          ),
        );
      }
    },
  );
}

/// Opens the menu of an album. On its own page pass [MenuOrigin.own].
Future<void> openAlbumMenu(
  BuildContext context,
  AlbumKey key, {
  MenuOrigin origin = const MenuOrigin.list(),
  bool viaKeyboard = false,
}) => presentMenu(
  context,
  (container, env) => albumMenuSpec(container, env, key, origin),
  viaKeyboard: viaKeyboard,
);

Future<void> openArtistMenu(
  BuildContext context,
  ArtistKey key, {
  MenuOrigin origin = const MenuOrigin.list(),
  bool viaKeyboard = false,
}) => presentMenu(
  context,
  (container, env) => artistMenuSpec(container, env, key, origin),
  viaKeyboard: viaKeyboard,
);

Future<void> openComposerMenu(
  BuildContext context,
  ArtistKey key, {
  MenuOrigin origin = const MenuOrigin.list(),
  bool viaKeyboard = false,
}) => presentMenu(
  context,
  (container, env) => composerMenuSpec(container, env, key, origin),
  viaKeyboard: viaKeyboard,
);

/// [genreKey] is the `track_genres.genre_key`, [name] the genre as written.
Future<void> openGenreMenu(
  BuildContext context, {
  required String genreKey,
  required String name,
  MenuOrigin origin = const MenuOrigin.list(),
  bool viaKeyboard = false,
}) => presentMenu(
  context,
  (container, env) => genreMenuSpec(container, env, genreKey, name, origin),
  viaKeyboard: viaKeyboard,
);

/// A null [code] is the group of songs without a language.
Future<void> openLanguageMenu(
  BuildContext context,
  String? code, {
  MenuOrigin origin = const MenuOrigin.list(),
  bool viaKeyboard = false,
}) => presentMenu(
  context,
  (container, env) => languageMenuSpec(container, env, code, origin),
  viaKeyboard: viaKeyboard,
);

/// [key] is the folder's path inside [folder] (`''` = the music folder);
/// [subfolders] how many folders it holds; [flat] the flat list's folder.
/// [excludeKey] is the folder "Exclude" takes when it is not [key] (a merged
/// chain row excludes its first folder); null = [key].
Future<void> openFolderMenu(
  BuildContext context, {
  required FolderRootSource folder,
  required String key,
  required String name,
  required int subfolders,
  String? excludeKey,
  bool flat = false,
  MenuOrigin origin = const MenuOrigin.list(),
  bool viaKeyboard = false,
}) => presentMenu(
  context,
  (container, env) => folderMenuSpec(
    container,
    env,
    folder: folder,
    key: key,
    name: name,
    subfolders: subfolders,
    excludeKey: excludeKey,
    flat: flat,
    origin: origin,
  ),
  viaKeyboard: viaKeyboard,
);

/// Opens the menu of the selection panel.
Future<void> openSelectionMenu(
  BuildContext context, {
  bool viaKeyboard = false,
}) => presentMenu(context, selectionMenuSpec, viaKeyboard: viaKeyboard);
