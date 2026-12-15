import 'package:drift/drift.dart';

import '../../../database/database.dart';
import '../../domain/browse/song_scope.dart';

/// A growing `WHERE` clause with its bound variables. Callers add fixed SQL
/// fragments only; every value goes through a [Variable].
class SqlWhere {
  final _clauses = <String>[];
  final vars = <Variable>[];

  void add(String clause, [List<Variable> bound = const []]) {
    _clauses.add(clause);
    vars.addAll(bound);
  }

  String get sql => _clauses.join(' AND ');
}

/// The child tables [addScope] reads for [scope], to list in `readsFrom` and
/// in the tables a provider watches next to `tracks`.
Set<TableInfo> scopeTables(AppDatabase db, SongScope scope) => switch (scope) {
  ArtistSongs() => {db.trackArtists},
  GenreSongs() => {db.trackGenres},
  ComposerSongs() => {db.trackComposers},
  AlbumArtistSongs() => {db.trackAlbumArtists},
  _ => const {},
};

/// `(album_artist_key, album_title_key)` pairs of the albums one artist owns:
/// albums with a visible track that has an owner row of that key. Not
/// correlated, so SQLite builds the list once from the
/// `(artist_key, track_id)` primary key and reaches `x` by rowid (the `+lib` term hides its index, so `x` is never walked by `tracks_visible`). Binds one
/// variable (the artist key).
String ownedAlbumsSql() =>
    '(SELECT x.album_artist_key, x.album_title_key '
    'FROM track_album_artists aa JOIN tracks x ON x.id = aa.track_id '
    'WHERE aa.artist_key = ? AND x.album_artist_key IS NOT NULL '
    'AND x.album_title_key IS NOT NULL AND '
    "${visibleTrackWhere('x', useIndex: false)})";

/// Condition on `tracks t`: its album is (or, with [owned] false, is not) one
/// of [ownedAlbumsSql]. Binds one variable (the artist key). Pair it with
/// [visibleScopeWhere], so the visible-track index does not win the plan.
String ownedAlbumsClause({bool owned = true}) =>
    '(t.album_artist_key, t.album_title_key) '
    '${owned ? '' : 'NOT '}IN ${ownedAlbumsSql()}';

/// A [SqlWhere] that starts with the visible-track condition on `tracks t`.
/// When [scope] is [AlbumArtistSongs], [ArtistSongs], [GenreSongs] or
/// [ComposerSongs], or [albumKeyList] is true (a clause that keeps albums
/// from a short key list follows: [ownedAlbumsClause] or the featuring
/// list), the `lib` term hides its index, so the album key index or the
/// child-table key drives the query even without `ANALYZE`. (Without
/// statistics SQLite walks every visible track for the child-table
/// scopes: 24-27 ms at 100k tracks, 0.8 ms driven from the child key.)
SqlWhere visibleScopeWhere(SongScope scope, {bool albumKeyList = false}) {
  // A folder holds path-based files only; its songs are found through the unique
  // `(source_id, locator)` index, and the `status` term drops remote rows.
  if (scope is FolderSongs) return SqlWhere()..add(localFileWhere('t'));
  return SqlWhere()..add(
    visibleTrackWhere(
      't',
      useIndex: !(albumKeyList || scopeIsKeyDriven(scope)),
    ),
  );
}

/// Whether a short key list of [scope] (the child-table key or the album
/// keys) should drive its queries instead of a scan of the visible tracks.
bool scopeIsKeyDriven(SongScope scope) =>
    scope is AlbumArtistSongs ||
    scope is ArtistSongs ||
    scope is GenreSongs ||
    scope is ComposerSongs;

/// [visibleScopeWhere] followed by [addScope]: the visible tracks of [scope].
SqlWhere scopedVisibleWhere(SongScope scope) {
  final where = visibleScopeWhere(scope);
  addScope(where, scope);
  return where;
}

/// Narrows `tracks t` to [scope]. Needs the alias `t`.
void addScope(SqlWhere w, SongScope scope) {
  switch (scope) {
    case AllSongs():
      break;
    case AlbumSongs(:final key):
      w.add('t.album_artist_key = ? AND t.album_title_key = ?', [
        Variable.withString(key.artistKey),
        Variable.withString(key.titleKey),
      ]);
    case ArtistSongs(:final key):
      // Driven from the (artist_key, track_id) primary key.
      w.add(
        't.id IN (SELECT track_id FROM track_artists WHERE artist_key = ?)',
        [Variable.withString(key.key)],
      );
    case AlbumArtistSongs(:final key):
      w.add(ownedAlbumsClause(), [Variable.withString(key.key)]);
    case GenreSongs(:final genreKey):
      // Driven from the (genre_key, track_id) primary key; a track in
      // several genres matches each of them.
      w.add('t.id IN (SELECT track_id FROM track_genres WHERE genre_key = ?)', [
        Variable.withString(genreKey),
      ]);
    case ComposerSongs(:final key):
      w.add(
        't.id IN (SELECT track_id FROM track_composers WHERE composer_key = ?)',
        [Variable.withString(key.key)],
      );
    case LanguageSongs(:final code):
      if (code == null) {
        w.add('t.language IS NULL');
      } else {
        w.add('t.language = ?', [Variable.withString(code)]);
      }
    case FolderSongs(:final sourceId, :final folderKey, :final direct):
      w.add("t.rel_path <> ''");
      w.add('t.source_id = ?', [Variable.withInt(sourceId)]);
      final range = folderLocatorRange(folderKey);
      if (range != null) {
        w.add('t.locator >= ? AND t.locator < ?', [
          Variable.withString(range.from),
          Variable.withString(range.to),
        ]);
      }
      if (direct) {
        // No further '/' after the folder prefix. SQLite measures the prefix
        // itself: Dart's length counts UTF-16 units, substr counts characters.
        if (range == null) {
          w.add("instr(t.locator, '/') = 0");
        } else {
          w.add("instr(substr(t.locator, length(?) + 1), '/') = 0", [
            Variable.withString(range.from),
          ]);
        }
      }
  }
}
