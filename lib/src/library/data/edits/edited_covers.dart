import 'package:collection/collection.dart';
import 'package:drift/drift.dart' show Variable;

import '../../../database/database.dart';
import '../../../media/domain/library_keys.dart';
import 'track_rebuilder.dart';

/// Songs that still use their album and artist keys: the ones in the Library
/// and files that are missing. Hidden duplicates, excluded and removed files
/// and online songs outside the Library do not count.
String _keepsKeys(String t) =>
    "$t.excluded_at IS NULL AND ($t.lib = 1 OR $t.status = "
    "'${TrackStatus.missing}')";

/// The names of a song that open an artist page and so can carry a cover.
const _artistTables = [
  TrackNameTable.artists,
  TrackNameTable.albumArtists,
  TrackNameTable.composers,
];

Future<Map<int, AlbumKey>> _albumKeys(
  AppDatabase db,
  String column,
  Iterable<Object> values, {
  Set<int>? shown,
}) async {
  final out = <int, AlbumKey>{};
  for (final part in values.slices(500)) {
    final rows = await db
        .customSelect(
          'SELECT id, album_artist_key, album_title_key, lib FROM tracks t '
          'WHERE ${_keepsKeys('t')} AND album_title_key IS NOT NULL '
          'AND $column IN (${List.filled(part.length, '?').join(', ')})',
          variables: [for (final v in part) Variable<Object>(v)],
        )
        .get();
    for (final r in rows) {
      if (r.read<int>('lib') == 1) shown?.add(r.read<int>('id'));
      out[r.read<int>('id')] = AlbumKey(
        r.readNullable<String>('album_artist_key') ?? '',
        r.read<String>('album_title_key'),
      );
    }
  }
  return out;
}

typedef _ArtistKeys = Map<TrackNameTable, Set<String>>;

Future<Map<int, _ArtistKeys>> _artistKeys(
  AppDatabase db,
  Iterable<int> ids,
) async {
  final out = {for (final id in ids) id: <TrackNameTable, Set<String>>{}};
  for (final table in _artistTables) {
    for (final part in ids.slices(500)) {
      final names = await readTrackNames(db, table, part);
      for (final e in names.entries) {
        out[e.key]![table] = {for (final n in e.value) n.key};
      }
    }
  }
  return out;
}

/// The album and artist keys around a save, to tell afterwards which custom
/// covers can follow their songs. The keys of other songs count as well: the
/// library passes regroup a folder when one of its songs changes.
class EditedCoverKeys {
  EditedCoverKeys._(
    this._edited,
    this._albums,
    this._artists,
    this._derivedOwners,
  );

  final Set<int> _edited;

  /// Final album key per song that shares a base album title with the save.
  final Map<int, AlbumKey> _albums;
  final Map<int, _ArtistKeys> _artists;

  /// Edited songs without an album artist tag: their album artists only
  /// repeat the artists.
  final Set<int> _derivedOwners;

  /// Call inside the save's transaction, after the rows were rebuilt and
  /// before the albums are grouped again.
  /// [before] is what the edited rows held; [baseTitles] the base album titles
  /// they had and now have.
  static Future<EditedCoverKeys> read(
    AppDatabase db,
    List<StoredTags> before,
    Set<String> baseTitles,
  ) async {
    final albums = await _albumKeys(db, 'album_base_title_key', baseTitles);
    for (final s in before) {
      final title = s.track.albumTitleKey;
      if (title == null) {
        albums.remove(s.track.id);
      } else {
        albums[s.track.id] = AlbumKey(s.track.albumArtistKey ?? '', title);
      }
    }
    return EditedCoverKeys._(
      {for (final s in before) s.track.id},
      albums,
      {
        for (final s in before)
          s.track.id: {
            for (final t in _artistTables)
              t: {for (final n in s.namesOf(t)) n.key},
          },
      },
      {
        for (final s in before)
          if (s.track.albumArtist?.trim().isEmpty ?? true) s.track.id,
      },
    );
  }

  /// Moves each custom cover whose songs all went to one new key without a
  /// cover of its own. Every other cover stays where it is. Runs in one
  /// transaction, once the library passes settled the final keys.
  ///
  /// An artist is renamed when one name table of a song lost exactly that
  /// name and gained exactly one. Several artists that become one are a
  /// merge: each keeps its cover.
  Future<
    ({
      Map<AlbumKey, int> mergedInto,
      Map<AlbumKey, AlbumKey> albumsMoved,
      Set<AlbumKey> albumsKept,
      Map<ArtistKey, ArtistKey> artistsMoved,
      Set<ArtistKey> artistsKept,
    })
  >
  settle(AppDatabase db) => db.transaction(() async {
    final shown = <int>{};
    final albumsNow = await _albumKeys(db, 'id', {
      ..._albums.keys,
      ..._edited,
    }, shown: shown);
    // Where the other songs are now, with the albums they came from: a merge
    // is an edited song joining songs it did not share an album with.
    final others = <AlbumKey, Set<AlbumKey?>>{};
    for (final e in albumsNow.entries) {
      if (_edited.contains(e.key) || !shown.contains(e.key)) continue;
      (others[e.value] ??= {}).add(_albums[e.key]);
    }
    final merged = <AlbumKey, int>{};
    for (final id in _edited) {
      final now = albumsNow[id];
      if (now == null || now == _albums[id]) continue;
      final from = others[now];
      if (from != null && (from.length > 1 || from.single != _albums[id])) {
        merged[now] = (merged[now] ?? 0) + 1;
      }
    }

    // Old key to the keys its songs went to; null = no album, or unclear.
    final albumTargets = <AlbumKey, Set<AlbumKey?>>{};
    for (final e in _albums.entries) {
      (albumTargets[e.value] ??= {}).add(albumsNow[e.key]);
    }
    albumTargets.removeWhere((old, to) => to.length == 1 && to.single == old);
    final albums = await _move(
      db,
      CustomCoverKinds.album,
      albumTargets,
      (k) => k.encode(),
    );

    final artistsNow = await _artistKeys(db, _edited);
    final artistTargets = <ArtistKey, Set<ArtistKey?>>{};
    for (final id in _edited) {
      for (final table in _artistTables) {
        final before = _artists[id]![table] ?? const <String>{};
        final now = artistsNow[id]![table] ?? const <String>{};
        final gone = before.difference(now);
        final added = now.difference(before);
        // A derived list that empties says nothing about the name.
        if (table == TrackNameTable.albumArtists &&
            now.isEmpty &&
            _derivedOwners.contains(id)) {
          continue;
        }
        for (final key in gone) {
          (artistTargets[ArtistKey(key)] ??= {}).add(
            added.length == 1 ? ArtistKey(added.single) : null,
          );
        }
      }
    }
    final sources = <ArtistKey, int>{};
    for (final to in artistTargets.values) {
      for (final key in to.nonNulls) {
        sources[key] = (sources[key] ?? 0) + 1;
      }
    }
    for (final e in artistTargets.entries) {
      if (e.value.any((to) => (sources[to] ?? 0) > 1)) e.value.add(null);
    }
    // Only names with a cover matter; the others need no look at their songs.
    final covered = await _covers(db, CustomCoverKinds.artist);
    artistTargets.removeWhere((old, _) => !covered.containsKey(old.encode()));
    for (final old in artistTargets.keys.toList()) {
      if (await _artistInUse(db, old.key)) artistTargets.remove(old);
    }
    final artists = await _move(
      db,
      CustomCoverKinds.artist,
      artistTargets,
      (k) => k.encode(),
    );
    return (
      mergedInto: merged,
      albumsMoved: albums.moved,
      albumsKept: albums.kept,
      artistsMoved: artists.moved,
      artistsKept: artists.kept,
    );
  });
}

Future<bool> _artistInUse(AppDatabase db, String key) async {
  final rows = await db
      .customSelect(
        '${[for (final t in _artistTables) 'SELECT 1 FROM ${t.table} n JOIN tracks t ON t.id = n.track_id '
              'WHERE n.${t.keyColumn} = ?1 AND ${_keepsKeys('t')}'].join(' UNION ALL ')} LIMIT 1',
        variables: [Variable.withString(key)],
      )
      .get();
  return rows.isNotEmpty;
}

/// The custom covers of [kind]: cover key by item key.
Future<Map<String, String>> _covers(AppDatabase db, String kind) async => {
  for (final r
      in await db
          .customSelect(
            'SELECT item_key, cover_key FROM custom_covers WHERE kind = ?',
            variables: [Variable.withString(kind)],
          )
          .get())
    r.read<String>('item_key'): r.read<String>('cover_key'),
};

Future<({Map<K, K> moved, Set<K> kept})> _move<K extends Object>(
  AppDatabase db,
  String kind,
  Map<K, Set<K?>> targets,
  String Function(K key) encode,
) async {
  final moved = <K, K>{};
  final kept = <K>{};
  if (targets.isEmpty) return (moved: moved, kept: kept);
  final covers = await _covers(db, kind);
  final wanted = <K, K>{};
  for (final e in targets.entries) {
    if (!covers.containsKey(encode(e.key))) continue;
    final to = e.value.length == 1 ? e.value.single : null;
    if (to == null || covers.containsKey(encode(to))) {
      kept.add(e.key);
    } else {
      wanted[e.key] = to;
    }
  }
  for (final e in wanted.entries) {
    if (wanted.values.where((to) => to == e.value).length > 1) {
      kept.add(e.key);
      continue;
    }
    final old = encode(e.key);
    await setCustomCover(db, kind, encode(e.value), covers[old]!);
    await clearCustomCover(db, kind, old);
    moved[e.key] = e.value;
  }
  return (moved: moved, kept: kept);
}
