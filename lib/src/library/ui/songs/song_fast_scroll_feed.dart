import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/browse/list_sections.dart';
import '../../domain/browse/list_sort.dart';
import '../../domain/browse/song_scope.dart';
import '../../state/browse/song_list_providers.dart';
import '../../state/browse/track_window.dart';
import '../../state/browse/type_ahead_providers.dart';

/// What the fast scroller of a song list needs from the list's data: the
/// last loaded groups and count (kept while the next sort or filter loads, so
/// the bubble and sheet stay with the rows still on screen), and the desktop
/// type-ahead's id to row lookup through the list's [TrackWindow]. One per
/// song list; `SongList` and the detail pages hold one each.
class SongFastScrollFeed {
  /// The songs' window, set from `SongSlivers.onWindow`.
  TrackWindow? window;

  ListSections _sections = ListSections.none;
  int _songs = 0;
  SongScope? _scope;

  ListSections get sections => _sections;

  /// Songs in the last loaded list.
  int get songs => _songs;

  /// Reads the list's groups and count (watching them); call from `build`.
  void read(WidgetRef ref, SongListKey key) {
    if (_scope != key.scope) {
      _scope = key.scope;
      _sections = ListSections.none;
      _songs = 0;
    }
    final data = ref.watch(songListDataProvider(key)).value;
    if (data != null) {
      _sections = data.sections;
      _songs = data.ids.length;
    }
  }

  /// Global row of the first track matching [prefix] in the list [key] names,
  /// [offset] rows after the start of the scroll view; null: none, or the page
  /// changed meanwhile. [current] is the key the page shows now.
  Future<int?> typeAhead(
    WidgetRef ref, {
    required bool Function() mounted,
    required SongListKey key,
    required SongListKey Function() current,
    required String prefix,
    int offset = 0,
  }) async {
    if (!mounted()) return null;
    final id = await ref.read(songTypeAheadProvider)(key, prefix);
    final w = window;
    if (!mounted() || id == null || w == null || key != current()) return null;
    // The window must hold this key's list: after a sort or filter change it
    // keeps the old order until the new ids arrive, and the id (found in the
    // new order) would land on a wrong row.
    final ids = ref.read(songIdsProvider(key)).value;
    if (ids == null || !identical(ids, w.ids)) return null;
    final i = w.indexOf(id);
    return i < 0 ? null : offset + i;
  }
}

/// A disc order with a single disc has nothing to jump between: no groups (the
/// thumb still drags, there is no bubble and no sheet).
ListSections withoutLoneDisc(ListSections sections, SortCriterion sort) =>
    sort == SortCriterion.trackNumber && sections.runs.length < 2
    ? ListSections.none
    : sections;
