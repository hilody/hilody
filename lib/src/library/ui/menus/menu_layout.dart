import 'package:collection/collection.dart';

import 'menu_model.dart';

/// Slots and the rows kept outside Advanced when more than five remain.
enum MenuKind {
  song({.library, .lyrics, .select, .ai, .goTo, .edit}),
  cloudSong({.library, .keepOffline, .lyrics, .select, .goTo, .edit}),
  playlistSong({.playlistRemove, .playlistMove, .lyrics, .select, .goTo}),
  historySong({.historyRemove, .lyrics, .select, .songHistory, .goTo}),
  mostPlayedSong({.library, .lyrics, .select, .songHistory, .goTo, .edit}),
  nowPlaying(
    {.translate, .hideLyrics, .showLyrics, .library, .ai, .goTo, .edit},
    tiles: [.playlist, .sleepTimer, .lyrics],
  ),
  queueSong(
    {.removeFromQueue, .library, .lyrics, .select, .goTo, .edit},
    tiles: [.playThis, .playNext, .playlist],
  ),
  album({.play, .shuffle, .ai, .goTo, .edit}),
  artist({.play, .shuffle, .ai, .goAlbum, .goTo}),
  folder({.play, .shuffle, .playDirect, .goTo}),
  playlist({.play, .shuffle, .playlistEdit, .playlistAskAi, .goTo}),
  favorites({.play, .shuffle, .playlistSaveAs, .goTo}),
  onlineCard({.play, .shuffle, .library, .playlistSaveAs, .goTo}),
  onlinePage({.play, .shuffle, .library, .radio, .goTo}),
  cloudPage({.play, .shuffle, .library, .keepOffline}),
  selection({.play, .shuffle, .edit, .keepOffline}),
  short(null),
  savedQueue(null, tiles: [.play, .queueAppend, .playlist]),
  listPage(null, tiles: [.play, .shuffle, .playlist]);

  const MenuKind(
    this.outside, {
    this.tiles = const [.playNext, .queueAppend, .playlist],
  });
  final Set<MenuItemId>? outside;
  final List<MenuItemId> tiles;
}

/// Recombine both levels before placing rows, including any promoted by an
/// earlier call. Destination and clipboard pages keep their builder's order.
MenuSpec placeMenu(MenuSpec spec, MenuKind kind) {
  final rows = [
    ...spec.groups.flattened,
    ...spec.advanced.flattened,
    ...spec.tileRows,
  ]..removeWhere((row) => row.soon);
  // A collection may have two offline actions with the same id.
  mergeSort(rows, compare: (a, b) => a.id.index.compareTo(b.id.index));
  // Outside the count of five: it moves no other row, and a short menu keeps
  // its five.
  final elsewhere = rows
      .where((row) => row.id == MenuItemId.otherSource)
      .toList();
  rows.removeWhere((row) => row.id == MenuItemId.otherSource);
  final tiles = rows.where((row) => kind.tiles.contains(row.id)).toList();
  rows.removeWhere((row) => kind.tiles.contains(row.id));
  final outside = kind.outside;
  assert(rows.length <= 5 || outside != null, '$kind needs an outside set');
  final root = <List<MenuItemSpec>>[];
  final advanced = <List<MenuItemSpec>>[];
  for (final row in rows) {
    final groups =
        rows.length <= 5 || outside == null || outside.contains(row.id)
        ? root
        : advanced;
    if (groups.isEmpty || groups.last.first.id.group != row.id.group) {
      groups.add([]);
    }
    groups.last.add(row);
  }
  if (elsewhere.isNotEmpty) advanced.insert(0, elsewhere);
  return spec.copyWith(
    groups: root,
    advanced: advanced,
    tiles: kind.tiles,
    tileRows: tiles,
  );
}
