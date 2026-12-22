import 'package:collection/collection.dart';
import 'package:drift/drift.dart' show Value;
import 'package:logging/logging.dart';

import '../../../database/database.dart' hide TrackEdits;
import '../../../foundation/result.dart';
import '../../../media/domain/library_keys.dart';
import '../../../media/domain/track_id.dart';
import '../../domain/scan/album_grouping.dart';
import '../../domain/tags/extra_tags.dart';
import '../../domain/tags/track_edit_op.dart';
import '../../domain/tags/track_edits.dart';
import '../scan/album_resolve_pass.dart';
import '../scan/scan_writer.dart' show hasStoredTags;
import 'edited_albums.dart';
import 'edited_covers.dart';
import 'track_edits_store.dart';
import 'track_rebuilder.dart';

final _log = Logger('library.edits');

/// Saves the edits of the edit screen: one transaction for every song, their
/// album grouping and the custom covers that follow a renamed album or artist.
/// Files, servers and plugins are never written.
class TrackEditsService {
  TrackEditsService({
    required this.db,
    required this.rebuilderOf,
    required this.grouping,
    required this.runLibraryPasses,
    int Function()? now,
  }) : _now = now ?? (() => DateTime.now().millisecondsSinceEpoch);

  final AppDatabase db;

  /// The rebuilder of a `sources.kind`.
  final TrackRebuilder Function(String sourceKind) rebuilderOf;

  final AlbumGrouping Function() grouping;

  /// Regroups the albums of the given base titles, one run at a time with
  /// the scanner's. Runs after the commit, to win over a pass that was already
  /// running and read the rows as they were.
  final Future<void> Function(Set<String> baseTitleKeys) runLibraryPasses;
  final int Function() _now;

  /// Applies [ops], at most one per song. A value equal to the current one
  /// creates no edit, but typing the original into an edited field keeps the
  /// field locked: only [TrackEditOp.unlock] gives it back.
  ///
  /// A song renamed into the name of an existing album joins it. When several
  /// albums have that name, [albums] answers which (see [AlbumQuestion]).
  ///
  /// Songs that cannot be edited are skipped and reported. Throws
  /// [TrackEditRefused], [TrackEditNeedsAlbum], or the database error, with
  /// nothing written.
  Future<TrackEditsSaved> save(
    List<TrackEditOp> ops, {
    Map<AlbumKey, String?> albums = const {},
  }) async {
    final ids = {for (final op in ops) op.trackId.value};
    if (ids.length != ops.length) {
      throw ArgumentError('one operation per song');
    }
    if (ops.isEmpty) return const TrackEditsSaved();
    final skipped = <TrackId, TrackEditSkip>{};
    final before = <StoredTags>[];
    final songs = <EditedSong>[];
    final titles = <String>{};
    late Future<TrackEditsSaved> Function() saved;
    await db.transaction(() async {
      final now = _now();
      final stored = await readStoredTags(db, ids);
      final sources = {
        for (final s
            in await (db.select(db.sources)..where(
                  (s) => s.id.isIn({
                    for (final t in stored.values) t.track.sourceId,
                  }),
                ))
                .get())
          s.id: s,
      };
      final edits = await readTrackEditsByUids(db, [
        for (final t in stored.values) t.track.uid,
      ]);
      final rebuilds = <TrackRebuilder, List<TrackRebuild>>{};
      final reread = <int>[];
      final refetch = <int>[];
      // Songs whose original album id is unknown, and their override so far.
      final unknownIds = <int, ({String kind, String? albumId})>{};
      for (final op in ops) {
        final tags = stored[op.trackId.value];
        final source = sources[tags?.track.sourceId];
        final edit = edits[tags?.track.uid];
        if (trackEditSkipOf(tags, source, edit) case final reason?) {
          skipped[op.trackId] = reason;
          continue;
        }
        final rebuilder = rebuilderOf(source!.kind);
        final plan = _plan(
          op,
          tags!,
          source.kind,
          edit as UsableTrackEdit?,
          rebuilder,
        );
        if (plan == null) continue;
        await _writeEdits(op.trackId, tags, source.kind, plan, now);
        songs.add(
          EditedSong(
            tags: tags,
            rebuilder: rebuilder,
            originalAlbumId: plan.idUnknown
                ? null
                : plan.rebuild.base.mbAlbumId,
            source: plan.source,
            decidesAlbum: plan.decidesAlbum,
            albumId: plan.edits.albumId,
            saveAlbumId: (albumId) {
              if (plan.idUnknown) {
                unknownIds[tags.track.id] = (
                  kind: source.kind,
                  albumId: albumId,
                );
              }
              return _writeEdits(
                op.trackId,
                tags,
                source.kind,
                plan.withAlbumId(albumId),
                now,
              );
            },
          ),
        );
        (rebuilds[rebuilder] ??= []).add(plan.rebuild);
        if (plan.reread) reread.add(tags.track.id);
        if (plan.refetch) refetch.add(tags.track.id);
        if (plan.idUnknown) {
          unknownIds[tags.track.id] = (
            kind: source.kind,
            albumId: plan.edits.albumId,
          );
        }
        before.add(tags);
      }
      if (before.isEmpty) return;
      for (final e in rebuilds.entries) {
        await e.key.rebuild(db, e.value, now: now);
      }
      titles.addAll([for (final t in before) ?t.track.albumBaseTitleKey]);
      for (final part in before.slices(500)) {
        final title = db.tracks.albumBaseTitleKey;
        final query = db.selectOnly(db.tracks, distinct: true)
          ..addColumns([title])
          ..where(db.tracks.id.isIn([for (final t in part) t.track.id]));
        titles.addAll([for (final r in await query.get()) ?r.read(title)]);
      }
      final keys = await EditedCoverKeys.read(db, before, titles);
      await assignAlbumIds(
        db,
        songs,
        grouping: grouping(),
        titles: titles,
        choices: albums,
        now: now,
      );
      // An override given up leaves the column empty: only a new read has the
      // id of the tags.
      for (final MapEntry(key: id, value: (:kind, :albumId))
          in unknownIds.entries) {
        if (albumId != null) continue;
        if (!_noFileName.contains(kind)) reread.add(id);
        if (kind == SourceKind.subsonic) refetch.add(id);
      }
      for (final part in reread.slices(500)) {
        await (db.update(db.tracks)..where((t) => t.id.isIn(part))).write(
          const TracksCompanion(tagsVersion: Value(0)),
        );
      }
      // Without a revision the next server read writes the song again.
      for (final part in refetch.slices(500)) {
        await (db.update(db.tracks)..where((t) => t.id.isIn(part))).write(
          const TracksCompanion(revision: Value(null)),
        );
      }
      // Inside the transaction: the rows hold base album keys until grouped,
      // and no later scan regroups files that did not change.
      await albumResolvePass(db, grouping: grouping(), baseTitleKeys: titles);
      final covers = await keys.settle(db);
      saved = () async {
        try {
          if (titles.isNotEmpty) await runLibraryPasses(titles);
        } on Object catch (e, st) {
          // The rows were already grouped when they were saved.
          _log.warning('regrouping after a tag save failed', e, st);
        }
        return TrackEditsSaved(
          saved: [for (final t in before) TrackId(t.track.id)],
          skipped: skipped,
          mergedInto: covers.mergedInto,
          albumCoversMoved: covers.albumsMoved,
          albumCoversKept: covers.albumsKept,
          artistCoversMoved: covers.artistsMoved,
          artistCoversKept: covers.artistsKept,
        );
      };
    });
    if (before.isEmpty) return TrackEditsSaved(skipped: skipped);
    return saved();
  }

  /// The edits of one song after [op]; null when nothing changes.
  _Plan? _plan(
    TrackEditOp op,
    StoredTags tags,
    String kind,
    UsableTrackEdit? edit,
    TrackRebuilder rebuilder,
  ) {
    final fields = {...?edit?.edits.fields};
    final unlocked = <TrackEditField>{};
    void unlock(TrackEditField field) {
      if (!fields.containsKey(field)) return;
      fields.remove(field);
      unlocked.add(field);
    }

    op.unlock.forEach(unlock);
    // Without a title a file shows its name; other songs have none to show.
    final namedByFile = !_noFileName.contains(kind);
    for (final MapEntry(key: field, :value) in op.set.entries) {
      if (field == TrackEditField.title && value == null && !namedByFile) {
        unlock(field);
      } else if (fields.containsKey(field) ||
          value != currentTrackValue(tags, field)) {
        fields[field] = value;
      }
    }
    // Without a field that decides the album there is nothing to override.
    final decidesAlbum = [
      TrackEditField.album,
      TrackEditField.albumArtist,
      TrackEditField.artist,
      if (grouping().byYear) TrackEditField.releaseDate,
    ].any(fields.containsKey);
    final next = TrackEdits(
      fields,
      albumId: decidesAlbum ? edit?.edits.albumId : null,
    );
    if (next == (edit?.edits ?? const TrackEdits.empty())) return null;

    // The row holds no edits before the first save, so its columns are the
    // original values. Later on only the stored source is.
    final TrackSource base;
    TrackSource? source;
    if (edit?.source case final known?) {
      base = source = known;
    } else {
      base = rebuilder.capture(tags);
      final read =
          kind == SourceKind.plugin ||
          hasStoredTags(
            tags.track,
            hasArtists: tags.namesOf(TrackNameTable.artists).isNotEmpty,
            extraTags: tags.details?.extraTags,
          );
      if (edit == null && read && encodeTrackSource(base).isOk) source = base;
    }
    final lost = source == null ? unlocked : const <TrackEditField>{};
    // Without the recorded source the column holds the override, not the tag.
    final idUnknown = source == null && edit?.edits.albumId != null;
    return _Plan(
      edits: next,
      source: source,
      rebuild: TrackRebuild(
        stored: tags,
        base: base,
        // The original of an unlocked field was never recorded: empty it
        // rather than show the edit as the original. A title that has no
        // file name to fall back to stays until the next refresh.
        edits: TrackEdits({
          for (final f in lost)
            if (f != TrackEditField.title || namedByFile) f: null,
          ...next.fields,
        }, albumId: next.albumId ?? (idUnknown ? '' : null)),
      ),
      reread: lost.isNotEmpty && namedByFile,
      refetch: lost.isNotEmpty && kind == SourceKind.subsonic,
      decidesAlbum: decidesAlbum,
      idUnknown: idUnknown,
    );
  }

  Future<void> _writeEdits(
    TrackId id,
    StoredTags tags,
    String kind,
    _Plan plan,
    int now,
  ) async {
    if (plan.edits.isEmpty) {
      await deleteTrackEdit(db, tags.track.uid);
      return;
    }
    final written = await upsertTrackEdit(
      db,
      trackUid: tags.track.uid,
      edits: plan.edits,
      source: plan.source,
      sourceKind: switch (kind) {
        SourceKind.plugin => TrackEditSourceKind.plugin,
        SourceKind.subsonic => TrackEditSourceKind.subsonic,
        _ => TrackEditSourceKind.file,
      },
      now: now,
      sourceForCap: plan.rebuild.base.toTagFields(),
      existingExtraTags: tags.details?.extraTags,
    );
    if (written case Err(:final error)) throw TrackEditRefused(id, error);
  }
}

/// Why the edits of a song cannot be changed; null when they can.
TrackEditSkip? trackEditSkipOf(
  StoredTags? tags,
  Source? source,
  StoredTrackEdit? e,
) {
  if (tags == null || source == null || source.deletedAt != null) {
    return TrackEditSkip.gone;
  }
  if (tags.track.status == TrackStatus.missing) return TrackEditSkip.missing;
  if (tags.track.lib != 1) return TrackEditSkip.notInLibrary;
  return e is UnusableTrackEdit ? TrackEditSkip.unreadableEdits : null;
}

/// Kinds whose locator is a server or plugin id, never a file name.
const _noFileName = {
  SourceKind.plugin,
  SourceKind.subsonic,
  SourceKind.jellyfin,
};

class _Plan {
  const _Plan({
    required this.edits,
    required this.source,
    required this.rebuild,
    required this.reread,
    required this.refetch,
    required this.decidesAlbum,
    required this.idUnknown,
  });

  final bool decidesAlbum;

  /// The override is given up or replaced without knowing the tag's own id.
  final bool idUnknown;

  final TrackEdits edits;

  /// The original values to store; null while they are unknown.
  final TrackSource? source;
  final TrackRebuild rebuild;

  /// An original value is unknown and only a new read of the file has it.
  final bool reread;

  /// The same for a Subsonic song: only the server has it.
  final bool refetch;

  _Plan withAlbumId(String? albumId) => _Plan(
    edits: TrackEdits(edits.fields, albumId: albumId),
    source: source,
    rebuild: rebuild,
    reread: reread,
    refetch: refetch,
    decidesAlbum: decidesAlbum,
    idUnknown: idUnknown,
  );
}

/// The value of [field] as the row holds it now.
String? currentTrackValue(StoredTags tags, TrackEditField field) {
  final t = tags.track;
  final extra = decodeExtraTags(tags.details?.extraTags);
  return switch (field) {
    TrackEditField.title => t.title,
    TrackEditField.artist => t.artist,
    TrackEditField.albumArtist => t.albumArtist,
    TrackEditField.album => t.album,
    TrackEditField.composer => t.composer,
    TrackEditField.genre => t.genre,
    TrackEditField.releaseDate => extra.releaseDate ?? t.year?.toString(),
    TrackEditField.trackNo => t.trackNo?.toString(),
    TrackEditField.trackTotal => t.trackTotal?.toString(),
    TrackEditField.discNo => t.discNo?.toString(),
    TrackEditField.discTotal => t.discTotal?.toString(),
    TrackEditField.language => t.language,
    TrackEditField.comment => tags.details?.comment,
    TrackEditField.description => extra.description,
  };
}
