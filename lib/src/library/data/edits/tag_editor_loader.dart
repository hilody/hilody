import 'package:collection/collection.dart';
import 'package:drift/drift.dart' show Variable;
import 'package:hilody_source_api/hilody_source_api.dart';

import '../../../database/database.dart' hide TrackEdits;
import '../../../database/remote_library_folders.dart';
import '../../../media/domain/library_keys.dart';
import '../../../media/domain/track_id.dart';
import '../../../media/domain/track_info.dart';
import '../../../playback/data/track_info_rows.dart';
import '../../domain/cloud/song_folder.dart';
import '../../domain/tags/tag_editor.dart';
import '../../domain/tags/track_edit_op.dart';
import '../../domain/tags/track_edits.dart';
import '../scan/scan_writer.dart' show hasStoredTags;
import '../track_path_sql.dart';
import 'track_edits_service.dart';
import 'track_edits_store.dart';
import 'track_rebuilder.dart';

/// Reads what the edit screen shows. Every read is batched: thousands of songs
/// open with a handful of queries.
class DriftTagEditorStore implements TagEditorStore {
  const DriftTagEditorStore(
    this.db, {
    required this.traitsOf,
    this.infos = loadTrackInfos,
  });

  final AppDatabase db;
  final CloudSourceTraits? Function(String kind) traitsOf;
  final Future<List<TrackInfo>> Function(AppDatabase, List<TrackId>) infos;

  @override
  Future<TagEditorData> load(List<TrackId> ids) async {
    final unique = {for (final id in ids) id.value}.toList();
    final stored = await readStoredTags(db, unique);
    final sources = <int, Source>{};
    for (final part in {
      for (final t in stored.values) t.track.sourceId,
    }.slices(500)) {
      for (final s in await (db.select(
        db.sources,
      )..where((s) => s.id.isIn(part))).get()) {
        sources[s.id] = s;
      }
    }
    final edits = await readTrackEditsByUids(db, [
      for (final t in stored.values) t.track.uid,
    ]);
    final skipped = <TrackId, TrackEditSkip>{};
    final editable = <int>[];
    for (final id in unique) {
      final tags = stored[id];
      final reason = trackEditSkipOf(
        tags,
        sources[tags?.track.sourceId],
        edits[tags?.track.uid],
      );
      if (reason == null) {
        editable.add(id);
      } else {
        skipped[TrackId(id)] = reason;
      }
    }
    final shown = {
      for (final i in await infos(db, [for (final id in editable) TrackId(id)]))
        i.id.value: i,
    };
    // A row that left the library between the two reads.
    for (final id in editable) {
      if (!shown.containsKey(id)) skipped[TrackId(id)] = TrackEditSkip.gone;
    }
    final mounts = {
      for (final m in await db.select(db.sourceMounts).get())
        m.sourceId: m.root,
    };
    // The path such a source stores holds its ids: the screen gets the text.
    final paths = <int, String>{};
    final names = <(int, String), String?>{};
    for (final id in editable) {
      final t = stored[id]!.track;
      final kind = sources[t.sourceId]!.kind;
      final traits = traitsOf(kind);
      // A cloud source this build does not have: what it stores as a path may
      // be its own ids.
      if (kind != SourceKind.local &&
          kind != SourceKind.plugin &&
          traits == null) {
        paths[id] = '';
        continue;
      }
      if (t.relPath.isEmpty || !(traits?.songsDirectlyInFolder ?? false)) {
        continue;
      }
      final key = (t.sourceId, firstPartOf(t.relPath));
      if (!names.containsKey(key)) {
        names[key] = await libraryFolderName(db, key.$1, key.$2);
      }
      paths[id] = songPathText(t.relPath, names[key]);
    }
    return TagEditorData(
      skipped: skipped,
      songs: [
        for (final id in editable)
          if (shown[id] case final info?)
            _song(
              stored[id]!,
              sources[stored[id]!.track.sourceId]!,
              edits[stored[id]!.track.uid] as UsableTrackEdit?,
              info,
              mounts[stored[id]!.track.sourceId],
              paths[id],
            ),
      ],
    );
  }

  @override
  Future<bool> anyEditable(List<TrackId> ids) async {
    // [trackEditSkipOf] without reading rows: a missing or hidden song has
    // lib = 0; unreadable saved edits are left to the screen to say.
    for (final part in ids.slices(500)) {
      final marks = List.filled(part.length, '?').join(',');
      final rows = await db
          .customSelect(
            'SELECT 1 FROM tracks t JOIN sources s ON s.id = t.source_id '
            'WHERE t.id IN ($marks) AND t.lib = 1 '
            'AND s.deleted_at IS NULL LIMIT 1',
            variables: [for (final id in part) Variable.withInt(id.value)],
          )
          .get();
      if (rows.isNotEmpty) return true;
    }
    return false;
  }

  EditorSong _song(
    StoredTags tags,
    Source source,
    UsableTrackEdit? edit,
    TrackInfo info,
    String? root,
    String? path,
  ) {
    final t = tags.track;
    final detected = t.languageDetected == 1;
    final values = {
      for (final f in TrackEditField.values) f: currentTrackValue(tags, f),
    };
    final kind = source.kind;
    return EditorSong(
      info: info,
      type: kind == SourceKind.plugin
          ? .plugin
          : (kind == SourceKind.local ? .file : .cloud),
      sourceKind: kind,
      sourceName: source.name,
      relPath: path ?? t.relPath,
      filePath: kind == SourceKind.local
          ? trackFilePath(root, t.relPath)
          : null,
      locator: t.locator,
      hasFileName: kindHasFileNames(kind, traitsOf),
      values: values,
      saved: {
        if (edit != null)
          for (final f in edit.edits.fields.keys)
            f: edit.source == null ? null : _original(edit.source!, f),
      },
      detectedLanguage: detected ? t.language : null,
      unread:
          (traitsOf(kind)?.scansIntoLibrary ?? false) &&
          !hasStoredTags(
            t,
            hasArtists: tags.namesOf(TrackNameTable.artists).isNotEmpty,
            extraTags: tags.details?.extraTags,
          ),
      durationMs: t.durationMs,
      bitrate: t.bitrate,
      sampleRate: t.sampleRate,
      bitDepth: t.bitDepth,
      sizeBytes: t.sizeBytes,
    );
  }

  static String _original(TrackSource s, TrackEditField field) =>
      switch (field) {
        TrackEditField.title => s.titleFromFilename ? null : s.title,
        TrackEditField.artist => s.artistText ?? s.artists.join('; '),
        TrackEditField.albumArtist => s.albumArtists.join('; '),
        TrackEditField.album => s.album,
        TrackEditField.composer => s.composers.join('; '),
        TrackEditField.genre => s.genres.join('; '),
        TrackEditField.releaseDate => s.releaseDate ?? s.year?.toString(),
        TrackEditField.trackNo => s.trackNo?.toString(),
        TrackEditField.trackTotal => s.trackTotal?.toString(),
        TrackEditField.discNo => s.discNo?.toString(),
        TrackEditField.discTotal => s.discTotal?.toString(),
        TrackEditField.language => languageKey(s.languageTag),
        TrackEditField.comment => s.comment,
        TrackEditField.description => s.description,
      } ??
      '';

  @override
  Future<List<NameCount>> names(NameField field) async {
    if (field == .album) {
      final rows = await db
          .customSelect(
            'SELECT MIN(album) AS name, MIN(album_display_artist) AS detail, '
            'album_artist_key AS artist_key, COUNT(*) AS n FROM tracks '
            'WHERE lib = 1 AND album IS NOT NULL '
            'AND album_title_key IS NOT NULL '
            'GROUP BY album_artist_key, album_title_key',
          )
          .get();
      return [
        for (final r in rows)
          NameCount(
            r.read<String>('name'),
            r.read<int>('n'),
            detail: isVaArtistKey(r.readNullable<String>('artist_key') ?? '')
                ? null
                : r.readNullable<String>('detail'),
          ),
      ];
    }
    final table = switch (field) {
      .artist => TrackNameTable.artists,
      .albumArtist => TrackNameTable.albumArtists,
      .composer => TrackNameTable.composers,
      _ => TrackNameTable.genres,
    };
    final rows = await db
        .customSelect(
          'SELECT MIN(x.${table.nameColumn}) AS name, COUNT(*) AS n '
          'FROM ${table.table} x JOIN tracks t ON t.id = x.track_id '
          'WHERE t.lib = 1 GROUP BY x.${table.keyColumn}',
        )
        .get();
    return [
      for (final r in rows) NameCount(r.read<String>('name'), r.read<int>('n')),
    ];
  }

  @override
  Future<AlbumTitleCount?> album(AlbumKey key) async {
    final r = await db
        .customSelect(
          'SELECT MIN(album) AS title, COUNT(*) AS n FROM tracks '
          'WHERE lib = 1 AND album_artist_key = ? AND album_title_key = ?',
          variables: [
            Variable.withString(key.artistKey),
            Variable.withString(key.titleKey),
          ],
        )
        .getSingle();
    final title = r.readNullable<String>('title');
    return title == null ? null : (title: title, songs: r.read<int>('n'));
  }
}
