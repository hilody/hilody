import 'package:collection/collection.dart';
import 'package:drift/drift.dart' show DoUpdate, TableUpdate, Value;

import '../../../database/database.dart' hide TrackEdits;
import '../../../foundation/path/posix_path.dart';
import '../../../media/domain/library_keys.dart';
import '../../domain/scan/artist_split.dart';
import '../../domain/scan/read_rules.dart';
import '../../domain/scan/tag_read.dart';
import '../../domain/tags/extra_tags.dart';
import '../../domain/tags/track_edits.dart';
import '../scan/track_row_builder.dart';

/// The stored tags of one track: its row, name lists and details.
class StoredTags {
  const StoredTags({required this.track, required this.names, this.details});

  final Track track;
  final TrackNames names;
  final TrackDetail? details;

  List<TrackName> namesOf(TrackNameTable table) =>
      names.lists[table] ?? const [];
}

/// Reads the stored tags of [trackIds]; ids without a row are left out.
Future<Map<int, StoredTags>> readStoredTags(
  AppDatabase db,
  Iterable<int> trackIds,
) async {
  final out = <int, StoredTags>{};
  for (final part in trackIds.toSet().slices(500)) {
    final tracks = await (db.select(
      db.tracks,
    )..where((t) => t.id.isIn(part))).get();
    final details = {
      for (final d in await (db.select(
        db.trackDetails,
      )..where((d) => d.trackId.isIn(part))).get())
        d.trackId: d,
    };
    final names = {
      for (final table in TrackNameTable.values)
        table: await readTrackNames(db, table, part),
    };
    for (final track in tracks) {
      out[track.id] = StoredTags(
        track: track,
        names: TrackNames({
          for (final e in names.entries) e.key: ?e.value[track.id],
        }),
        details: details[track.id],
      );
    }
  }
  return out;
}

/// One track to write again from its original tags and the user's edits.
class TrackRebuild {
  const TrackRebuild({
    required this.stored,
    required this.base,
    required this.edits,
  });

  final StoredTags stored;

  /// The original values, without edits.
  final TrackSource base;
  final TrackEdits edits;
}

/// Rewrites the tag part of rows after a save, without a new read of the
/// file, server or plugin. One implementation per way of building rows; the
/// plugin one lives in `online/`, which this module cannot import.
abstract interface class TrackRebuilder {
  /// The original values of a row that holds no edits.
  TrackSource capture(StoredTags stored);

  /// The base album keys [base] gives without any edit.
  (String?, String?) albumBaseKeys(StoredTags stored, TrackSource base);

  /// Updates the tag columns, name lists and tag details of [items] by id,
  /// inside the caller's transaction. Scan state, status, membership, audio,
  /// covers and lyrics stay as they are.
  Future<void> rebuild(
    AppDatabase db,
    List<TrackRebuild> items, {
    required int now,
  });
}

/// What a [TrackRebuilder] built for one track. `columns` must hold tag columns
/// only.
typedef RebuiltTrack = ({
  StoredTags stored,
  TracksCompanion columns,
  TrackNames names,
  String? comment,
  String? extraTags,
});

/// Writes what a [TrackRebuilder] built and notifies. Details are written only
/// when they differ.
///
/// The rows go to the database in one call: awaited one by one, each waits for
/// its turn on the UI isolate, behind the frames being drawn.
Future<void> writeRebuiltTracks(
  AppDatabase db,
  List<RebuiltTrack> tracks,
) async {
  await db.batch((batch) {
    for (final (:stored, :columns, names: _, :comment, :extraTags) in tracks) {
      final id = stored.track.id;
      batch.update(db.tracks, columns, where: (t) => t.id.equals(id));
      if (comment == stored.details?.comment &&
          extraTags == stored.details?.extraTags) {
        continue;
      }
      final details = TrackDetailsCompanion(
        trackId: Value(id),
        comment: Value(comment),
        extraTags: Value(extraTags),
      );
      batch.insert(
        db.trackDetails,
        details,
        onConflict: DoUpdate((_) => details),
      );
    }
  });
  await writeTrackNamesBatch(db, [
    for (final t in tracks)
      (trackId: t.stored.track.id, names: t.names, fresh: false),
  ]);
  db.notifyUpdates({
    for (final t in TrackNameTable.values) TableUpdate(t.table),
    const TableUpdate('track_search'),
  });
}

/// Rebuilds rows made from tags: files on the device, cloud files and
/// Subsonic songs, all built by [buildSnapshotRow].
class TagTrackRebuilder implements TrackRebuilder {
  const TagTrackRebuilder(this._readRules);

  final LibraryReadRules Function() _readRules;

  @override
  TrackSource capture(StoredTags stored) {
    final rules = _readRules();
    final t = stored.track;
    final extra = decodeExtraTags(stored.details?.extraTags);
    // The columns hold a value list joined into one text. Take the reading
    // that gives the stored names again, so a kept-whole name stays whole.
    List<String> values(
      String? text,
      List<TrackName> names,
      ArtistSplitRules split,
    ) {
      if (text == null) return [for (final n in names) n.name];
      if (names.isEmpty) return [text];
      for (final candidate in [
        [text],
        text.split('; '),
      ]) {
        if (const ListEquality<TrackName>().equals(
          artistsForRow(candidate, rules: split),
          names,
        )) {
          return candidate;
        }
      }
      return [for (final n in names) n.name];
    }

    final detected = t.languageDetected == 1;
    return TrackSource.fromTagFields(
      TagFields(
        title: t.title == fileStemOf(t.locator) ? null : t.title,
        artists: values(
          t.artist,
          stored.namesOf(TrackNameTable.artists),
          rules.artistSplit,
        ),
        album: t.album,
        // Without a tag the owner list is derived from the artists.
        albumArtists: t.albumArtist == null
            ? const []
            : values(
                t.albumArtist,
                stored.namesOf(TrackNameTable.albumArtists),
                rules.artistSplit,
              ),
        genres: values(
          t.genre,
          stored.namesOf(TrackNameTable.genres),
          rules.genreSplit,
        ),
        composers: values(
          t.composer,
          stored.namesOf(TrackNameTable.composers),
          rules.artistSplit,
        ),
        year: t.year,
        releaseDate: extra.releaseDate,
        trackNo: t.trackNo,
        trackTotal: t.trackTotal,
        discNo: t.discNo,
        discTotal: t.discTotal,
        titleSort: t.titleSort == sortForm(t.title) ? null : t.titleSort,
        artistSort: t.artistSort,
        albumSort: t.albumSort,
        languageTag: detected ? null : t.language,
        detectedLanguage: detected ? t.language : null,
        comment: stored.details?.comment,
        description: extra.description,
        compilation: t.compilation,
        releaseTypes: [?t.releaseType],
        mbAlbumId: t.mbAlbumId,
        rgTrackGain: extra.rgTrackGain,
        rgTrackKind: extra.rgTrackKind,
        rgTrackPeak: extra.rgTrackPeak,
        rgAlbumGain: extra.rgAlbumGain,
        rgAlbumKind: extra.rgAlbumKind,
        rgAlbumPeak: extra.rgAlbumPeak,
      ),
    );
  }

  @override
  (String?, String?) albumBaseKeys(StoredTags stored, TrackSource base) {
    final row = _build(stored.track, base.toTagFields(), 0, _readRules()).row;
    return (row.albumBaseArtistKey.value, row.albumBaseTitleKey.value);
  }

  BuiltTrack _build(
    Track t,
    TagFields fields,
    int now,
    LibraryReadRules rules, {
    bool editedDescription = false,
  }) => buildSnapshotRow(
    uid: t.uid,
    sourceId: t.sourceId,
    sourceUid: '',
    locator: t.locator,
    relPath: t.relPath,
    mtimeMs: t.mtimeMs,
    sizeBytes: t.sizeBytes,
    revision: t.revision,
    read: TagRead(path: t.locator),
    now: now,
    tagsVersion: t.tagsVersion,
    readRules: rules,
    overrideFields: fields,
    forceWriteDetails: true,
    editedDescription: editedDescription,
  );

  @override
  Future<void> rebuild(
    AppDatabase db,
    List<TrackRebuild> items, {
    required int now,
  }) async {
    final rules = _readRules();
    final rebuilt = <RebuiltTrack>[];
    for (final item in items) {
      final t = item.stored.track;
      final built = _build(
        t,
        applyTrackEdits(item.base.toTagFields(), item.edits),
        now,
        rules,
        editedDescription: item.edits.contains(TrackEditField.description),
      );
      final row = built.row;
      final extra = decodeExtraTags(built.details!.extraTags.value);
      // ReplayGain cannot be edited: keep the stored one, which a server may
      // have filled in after the original was recorded.
      final gain = decodeExtraTags(item.stored.details?.extraTags);
      rebuilt.add((
        stored: item.stored,
        columns: TracksCompanion(
          songKey: row.songKey,
          title: row.title,
          titleSort: row.titleSort,
          titleSearch: row.titleSearch,
          artist: row.artist,
          album: row.album,
          albumArtist: row.albumArtist,
          genre: row.genre,
          composer: row.composer,
          language: row.language,
          languageDetected: row.languageDetected,
          artistSort: row.artistSort,
          albumSort: row.albumSort,
          artistSearch: row.artistSearch,
          albumSearch: row.albumSearch,
          albumArtistSearch: row.albumArtistSearch,
          genreSearch: row.genreSearch,
          composerSearch: row.composerSearch,
          // The library passes derive the final album keys after the save.
          albumArtistKey: row.albumArtistKey,
          albumTitleKey: row.albumTitleKey,
          albumBaseArtistKey: row.albumBaseArtistKey,
          albumBaseTitleKey: row.albumBaseTitleKey,
          trackNo: row.trackNo,
          trackTotal: row.trackTotal,
          discNo: row.discNo,
          discTotal: row.discTotal,
          year: row.year,
          mbAlbumId: row.mbAlbumId,
          updatedAt: Value(now),
        ),
        comment: built.details!.comment.value,
        extraTags: mergeExtraTags(
          item.stored.details?.extraTags,
          releaseDate: extra.releaseDate,
          description: extra.description,
          rgTrackGain: gain.rgTrackGain,
          rgTrackKind: gain.rgTrackKind,
          rgTrackPeak: gain.rgTrackPeak,
          rgAlbumGain: gain.rgAlbumGain,
          rgAlbumKind: gain.rgAlbumKind,
          rgAlbumPeak: gain.rgAlbumPeak,
        ),
        names: built.names,
      ));
    }
    await writeRebuiltTracks(db, rebuilt);
  }
}
