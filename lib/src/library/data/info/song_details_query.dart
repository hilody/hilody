import 'package:drift/drift.dart';
import 'package:hilody_source_api/hilody_source_api.dart'
    show CloudSourceTraits;

import '../../../database/database.dart';
import '../../../database/remote_library_folders.dart';
import '../../../media/domain/library_keys.dart';
import '../../../media/domain/remote_track_info.dart';
import '../../../media/domain/track_id.dart';
import '../../../media/domain/track_info.dart';
import '../../domain/browse/menu_targets.dart';
import '../../domain/cloud/song_folder.dart';
import '../../domain/info/release_date.dart';
import '../../domain/info/song_details.dart';
import '../../domain/tags/extra_tags.dart';
import '../../domain/tags/track_edits.dart';
import '../edits/track_edits_store.dart';
import '../track_path_sql.dart';

/// One row per track; the artists come from a second query.
///
/// Reads `present`, `missing` and `remote` rows: the info page also opens for
/// a file that went missing and for an online song, never for a hidden one. The favorite
/// mark is not joined: it lives in `playlist_entries`, and a join would
/// rerun this query on every playlist edit.
const _detailsSql =
    'SELECT t.*, td.comment, td.extra_tags, td.lrc_locator, '
    's.uid AS source_uid, s.name AS source_name, s.kind AS source_kind, '
    's.root AS plugin_root, s.account AS plugin_account, '
    'm.root AS mount_root, '
    '$trackDirSql AS dir, ps.play_count, ps.skip_count, ps.first_played_at, '
    'ps.last_played_at, '
    '(SELECT g.genre_key FROM track_genres g WHERE g.track_id = t.id '
    'ORDER BY g.position LIMIT 1) AS first_genre_key, '
    '(SELECT aa.artist_key FROM track_album_artists aa '
    'WHERE aa.track_id = t.id ORDER BY aa.position LIMIT 1) AS owner_key '
    'FROM tracks t '
    'JOIN sources s ON s.id = t.source_id '
    'LEFT JOIN source_mounts m ON m.source_id = t.source_id '
    'LEFT JOIN track_details td ON td.track_id = t.id '
    'LEFT JOIN play_stats ps ON ps.track_id = t.id '
    "WHERE t.id = ? AND t.status IN ('present', 'missing', 'remote')";

/// Live details of [id]: null while the track is gone or hidden.
/// Emits again when its rows, artists or play stats change, and skips
/// emissions equal to the previous one.
Stream<SongDetails?> watchSongDetails(
  AppDatabase db,
  TrackId id, {
  required CloudSourceTraits? Function(String kind) traitsOf,
}) {
  final vars = [Variable.withInt(id.value)];
  return db
      .customSelect(
        _detailsSql,
        variables: vars,
        readsFrom: {
          db.tracks,
          db.sources,
          db.sourceMounts,
          db.trackDetails,
          db.trackArtists,
          db.trackGenres,
          db.trackAlbumArtists,
          db.trackComposers,
          db.playStats,
          db.trackEdits,
          db.remoteLibraryFolders,
        },
      )
      .watchSingleOrNull()
      .asyncMap((row) async {
        if (row == null) return null;
        // Asked before the first await: the provider may be disposed later.
        final kind = row.read<String>('source_kind');
        final traits = _isCloud(kind) ? traitsOf(kind) : null;
        final artistRows = await db
            .customSelect(
              'SELECT artist_key, artist_name FROM track_artists '
              'WHERE track_id = ? ORDER BY position',
              variables: vars,
              readsFrom: {db.trackArtists},
            )
            .get();
        final albumArtistRows = await db
            .customSelect(
              'SELECT artist_key, artist_name FROM track_album_artists '
              'WHERE track_id = ? ORDER BY position',
              variables: vars,
              readsFrom: {db.trackAlbumArtists},
            )
            .get();
        final genreRows = await db
            .customSelect(
              'SELECT genre_key, genre_name FROM track_genres '
              'WHERE track_id = ? ORDER BY position',
              variables: vars,
              readsFrom: {db.trackGenres},
            )
            .get();
        final composerRows = await db
            .customSelect(
              'SELECT composer_key, composer_name FROM track_composers '
              'WHERE track_id = ? ORDER BY position',
              variables: vars,
              readsFrom: {db.trackComposers},
            )
            .get();
        final directly = traits?.songsDirectlyInFolder ?? false;
        final folderName = directly
            ? await libraryFolderName(
                db,
                row.read<int>('source_id'),
                firstPartOf(row.read<String>('rel_path')),
              )
            : null;
        final uid = row.read<String>('uid');
        final edit = (await readTrackEditsByUids(db, [uid]))[uid];
        return _build(
          row,
          traits: traits,
          folderName: folderName,
          editedFields: edit is UsableTrackEdit
              ? edit.edits.fields.keys.toSet()
              : const {},
          artists: [
            for (final r in artistRows)
              ArtistRef(
                ArtistKey(r.read<String>('artist_key')),
                r.read<String>('artist_name'),
              ),
          ],
          albumArtists: [
            for (final r in albumArtistRows)
              ArtistRef(
                ArtistKey(r.read<String>('artist_key')),
                r.read<String>('artist_name'),
              ),
          ],
          genres: [
            for (final r in genreRows)
              GenreRef(
                r.read<String>('genre_key'),
                r.read<String>('genre_name'),
              ),
          ],
          composers: [
            for (final r in composerRows)
              ArtistRef(
                ArtistKey(r.read<String>('composer_key')),
                r.read<String>('composer_name'),
              ),
          ],
        );
      })
      .distinct();
}

bool _isCloud(String kind) =>
    kind != SourceKind.local && kind != SourceKind.plugin;

SongDetails _build(
  QueryRow r, {
  required CloudSourceTraits? traits,
  required String? folderName,
  required List<ArtistRef> artists,
  required List<ArtistRef> albumArtists,
  required List<GenreRef> genres,
  required List<ArtistRef> composers,
  required Set<TrackEditField> editedFields,
}) {
  final sourceKind = r.read<String>('source_kind');
  final cloud = _isCloud(sourceKind);
  final locator = r.read<String>('locator');
  final path = r.read<String>('rel_path');
  // A server id, or the path of a source this build does not have, is no path.
  final noPath = path.isEmpty || (cloud && !(traits?.hasFileNames ?? false));
  final root = r.readNullable<String>('mount_root');
  final base = trimMountRoot(root);
  final directly = traits?.songsDirectlyInFolder ?? false;
  final dir = directly
      ? songFolderOf(path, directly: true).folder
      : r.read<String>('dir');
  final sourceName = r.read<String>('source_name');
  final extra = decodeExtraTags(r.readNullable<String>('extra_tags'));
  final artistKey = r.readNullable<String>('album_artist_key');
  final isVa = artistKey != null && isVaArtistKey(artistKey);
  final ownerKey = r.readNullable<String>('owner_key');
  final titleKey = r.readNullable<String>('album_title_key');
  final albumArtist = r.readNullable<String>('album_artist');
  final remote = r.read<String>('status') == 'remote';
  final pluginRoot = r.readNullable<String>('plugin_root');
  return SongDetails(
    editedFields: editedFields,
    id: TrackId(r.read<int>('id')),
    title: r.read<String>('title'),
    coverKey: r.readNullable<String>('cover_key'),
    artists: artists,
    // A plugin song shows and links its whole text (the ids live in the extra
    // tags), with or without artist rows.
    artistText: sourceKind == 'plugin' || artists.isEmpty
        ? r.readNullable<String>('artist')
        : null,
    album: r.readNullable<String>('album'),
    albumKey: artistKey == null || titleKey == null
        ? null
        : AlbumKey(artistKey, titleKey),
    albumArtist: albumArtist,
    albumArtistKey:
        isVa || ownerKey == null || (albumArtist?.trim().isEmpty ?? true)
        ? null
        : ArtistKey(ownerKey),
    albumArtistDisplay: isVa
        ? null
        : r.readNullable<String>('album_display_artist') ?? albumArtist,
    albumArtists: isVa || (albumArtist?.trim().isEmpty ?? true)
        ? const []
        : albumArtists,
    isVa: isVa,
    genre: r.readNullable<String>('genre'),
    genreKey: r.readNullable<String>('first_genre_key'),
    genres: genres,
    composer: r.readNullable<String>('composer'),
    composers: composers,
    year: r.readNullable<int>('year'),
    releaseDate: extra.releaseDate == null
        ? null
        : parseReleaseDate(extra.releaseDate!),
    trackNo: r.readNullable<int>('track_no'),
    trackTotal: r.readNullable<int>('track_total'),
    discNo: r.readNullable<int>('disc_no'),
    discTotal: r.readNullable<int>('disc_total'),
    language: r.readNullable<String>('language'),
    languageDetected: r.read<int>('language_detected') == 1,
    comment: r.readNullable<String>('comment'),
    description: extra.description,
    lrcLocator: r.readNullable<String>('lrc_locator'),
    durationMs: r.readNullable<int>('duration_ms'),
    codec: r.readNullable<String>('codec'),
    // A remote locator is the plugin's id, not a file name.
    format: remote || path.isEmpty ? null : formatFromLocator(path),
    bitrate: r.readNullable<int>('bitrate'),
    sampleRate: r.readNullable<int>('sample_rate'),
    bitDepth: r.readNullable<int>('bit_depth'),
    channels: r.readNullable<int>('channels'),
    rgTrackGain: extra.rgTrackGain,
    rgTrackKind: extra.rgTrackKind,
    rgTrackPeak: extra.rgTrackPeak,
    rgAlbumGain: extra.rgAlbumGain,
    rgAlbumKind: extra.rgAlbumKind,
    rgAlbumPeak: extra.rgAlbumPeak,
    cloudKind: traits != null ? sourceKind : null,
    cloudSongId: traits != null && !traits.hasFileNames ? locator : null,
    cloudTagsPending:
        (traits?.scansIntoLibrary ?? false) && r.read<int>('tags_version') == 0,
    path: noPath
        ? null
        : directly
        ? songPathText(path, folderName)
        : cloud
        ? path
        : trackFilePath(root, path),
    // The page only links to the folder; it never shows a song count.
    folder: noPath || (directly && folderName == null)
        ? null
        : FolderRef(
            sourceId: r.read<int>('source_id'),
            sourceUid: r.read<String>('source_uid'),
            folderKey: dir,
            name:
                folderName ??
                (dir.isEmpty
                    ? sourceName
                    : dir.substring(dir.lastIndexOf('/') + 1)),
            wholeName: directly,
            songCount: 0,
          ),
    // Only a plugin source gives an origin; its links are the stored ones,
    // judged by whoever shows them.
    remote:
        remote &&
            r.read<String>('source_kind') == 'plugin' &&
            pluginRoot != null
        ? RemoteTrackInfo(
            sourceId: r.read<int>('source_id'),
            installId: pluginRoot,
            account: r.readNullable<String>('plugin_account'),
            locator: locator,
            coverUrl: r.readNullable<String>('cover_url'),
            webUrl: r.readNullable<String>('web_url'),
          )
        : null,
    sourceName: sourceName,
    sourceRoot: base,
    sizeBytes: r.readNullable<int>('size_bytes'),
    mtimeMs: r.readNullable<int>('mtime_ms'),
    addedAt: r.read<int>('added_at'),
    status: switch (r.read<String>('status')) {
      'missing' => SongFileStatus.missing,
      'remote' => SongFileStatus.remote,
      _ => SongFileStatus.present,
    },
    inLibrary: r.read<int>('lib') == 1,
    missingSince: r.readNullable<int>('missing_since'),
    scanError: r.readNullable<String>('scan_error'),
    rating: r.readNullable<int>('rating'),
    playCount: r.readNullable<int>('play_count') ?? 0,
    skipCount: r.readNullable<int>('skip_count') ?? 0,
    firstPlayedAt: r.readNullable<int>('first_played_at'),
    lastPlayedAt: r.readNullable<int>('last_played_at'),
  );
}
