/// The tag edits of the user: a field edited on this device keeps its value,
/// the others come from the file, and the rows are built again.
library;

import 'package:hilody/src/foundation/undo_break.dart';
import 'package:drift/drift.dart' show QueryRow;
import 'package:logging/logging.dart';

import '../../../database/database.dart' hide TrackEdits;
import '../../../database/playlist_entry_sql.dart' show jsonList;
import '../../../foundation/result.dart';
import '../../../library/data/edits/edited_covers.dart';
import '../../../library/data/edits/track_edits_store.dart';
import '../../../library/data/edits/track_rebuilder.dart';
import '../../../library/data/scan/album_resolve_pass.dart';
import '../../../library/data/scan/scan_writer.dart' show hasStoredTags;
import '../../../library/domain/tags/track_edits.dart';
import '../../../online/data/edits/plugin_track_rebuilder.dart';
import 'import_edits.dart' show songOfLine;
import 'import_session.dart';

final _log = Logger('backup.import');

/// One usable line, or two of one song.
typedef _Line = ({
  TrackEdits edits,
  TrackSource? source,
  String sourceKind,
  int updatedAt,
  String kind,
  bool created,
});

/// The fields of [kept] win over those of [more].
TrackEdits _merge(TrackEdits kept, TrackEdits more) => TrackEdits({
  ...more.fields,
  ...kept.fields,
}, albumId: kept.albumId ?? more.albumId);

/// Null for a line of another version or with a broken text. Nothing is logged:
/// the reason may quote the file.
_Line? _read(QueryRow row) {
  final edits = decodeTrackEdits(row.read<String>('edits'));
  final raw = row.readNullable<String>('source');
  final source = raw == null ? null : decodeTrackSource(raw);
  final sourceKind = row.read<String>('source_kind');
  if (row.read<int>('version') != trackEditsCodecVersion ||
      !TrackEditSourceKind.values.contains(sourceKind) ||
      edits is! TrackEditsDecoded ||
      (source != null && source is! TrackSourceDecoded)) {
    return null;
  }
  return (
    edits: edits.edits,
    source: source is TrackSourceDecoded ? source.source : null,
    sourceKind: sourceKind,
    updatedAt: row.read<int>('updated_at'),
    kind: row.read<String>('kind'),
    created: row.read<int>('created') == 1,
  );
}

Future<void> importTrackEdits(ImportSession s, String batch) async {
  final from = lines([
    'track',
    'edits',
    'source',
    'source_kind',
    'version',
    'updated_at',
  ]);
  final wanted = <int, _Line>{};
  for (final row in await s.rows(
    'SELECT x.*, m.track_id, c.kind, '
    'm.track_id IN (SELECT track_id FROM restore_created) AS created '
    'FROM $from AS x $songOfLine '
    'JOIN sources AS c ON c.id = t.source_id ORDER BY x.n',
    [batch],
  )) {
    final line = _read(row);
    if (line == null) {
      s.invalid++;
      continue;
    }
    final id = row.read<int>('track_id');
    final first = wanted[id];
    wanted[id] = first == null
        ? line
        : (
            edits: _merge(first.edits, line.edits),
            source: first.source,
            sourceKind: first.sourceKind,
            updatedAt: first.updatedAt,
            kind: first.kind,
            created: first.created,
          );
  }
  if (wanted.isEmpty) return;

  // Not `TrackEditsService.save`: it asks which album a renamed song joins.
  final tagRebuilder = TagTrackRebuilder(() => s.readRules);
  final pluginRebuilder = PluginTrackRebuilder(
    () => s.readRules,
    () => s.grouping,
  );
  final stored = await readStoredTags(s.db, wanted.keys);
  final device = await readTrackEditsByUids(s.db, [
    for (final tags in stored.values) tags.track.uid,
  ]);
  final rebuilds = <TrackRebuilder, List<TrackRebuild>>{};
  final rows = <EncodedTrackEdit>[];
  final before = <StoredTags>[];
  for (final MapEntry(key: id, value: line) in wanted.entries) {
    final tags = stored[id]!;
    final own = device[tags.track.uid];
    // Edits this build cannot read stay untouched.
    if (own is UnusableTrackEdit) {
      s.invalid++;
      continue;
    }
    final edit = own as UsableTrackEdit?;
    final next = edit == null
        ? line.edits
        : undoBreak == 9
        ? _merge(line.edits, edit.edits)
        : _merge(edit.edits, line.edits);
    if (next == (edit?.edits ?? const TrackEdits.empty())) continue;

    final plugin = line.kind == SourceKind.plugin;
    final rebuilder = plugin ? pluginRebuilder : tagRebuilder;
    // The original values: those this device recorded, else those of the file
    // for a song made from it, else the row when it holds read tags.
    var source =
        edit?.source ?? (edit == null && line.created ? line.source : null);
    final base = source ?? rebuilder.capture(tags);
    if (source == null &&
        edit == null &&
        !line.created &&
        (plugin ||
            hasStoredTags(
              tags.track,
              hasArtists: tags.namesOf(TrackNameTable.artists).isNotEmpty,
              extraTags: tags.details?.extraTags,
            )) &&
        encodeTrackSource(base).isOk) {
      source = base;
    }
    if (undoBreak == 10) {
      source = TrackSource.fromTagFields(
        applyTrackEdits(base.toTagFields(), next),
      );
    }
    final row = encodeTrackEdit(
      trackUid: tags.track.uid,
      edits: next,
      source: source,
      sourceKind:
          edit?.sourceKind ??
          (plugin
              ? TrackEditSourceKind.plugin
              : line.sourceKind == TrackEditSourceKind.plugin
              ? TrackEditSourceKind.file
              : line.sourceKind),
      // A new row keeps the time of the file.
      now: edit == null ? line.updatedAt : s.now,
      sourceForCap: base.toTagFields(),
      existingExtraTags: tags.details?.extraTags,
    );
    switch (row) {
      case Err():
        s.invalid++;
        continue;
      case Ok(:final value):
        rows.add(value);
    }
    (rebuilds[rebuilder] ??= []).add(
      TrackRebuild(stored: tags, base: base, edits: next),
    );
    before.add(tags);
    s.songSettings++;
  }
  if (before.isEmpty) return;
  for (final part in undoBreak == 80 ? [for (final row in rows) [row]] : [rows]) {
    await writeTrackEdits(s.db, part);
  }
  for (final MapEntry(key: rebuilder, value: items) in rebuilds.entries) {
    if (undoBreak == 81) {
      for (final item in items) {
        await rebuilder.rebuild(s.db, [item], now: s.now);
      }
    } else if (undoBreak != 11) {
      await rebuilder.rebuild(s.db, items, now: s.now);
    }
  }
  final titles = {for (final tags in before) ?tags.track.albumBaseTitleKey};
  for (final row in await s.rows(
    'SELECT DISTINCT album_base_title_key AS title FROM tracks '
    'WHERE id IN (SELECT value FROM json_each(?)) '
    'AND album_base_title_key IS NOT NULL',
    [jsonList(before.map((tags) => tags.track.id)).value],
  )) {
    titles.add(row.read<String>('title'));
  }
  // A chosen cover follows a renamed album or artist, as after a tag save.
  final covers = await EditedCoverKeys.read(s.db, before, titles);
  if (undoBreak != 43) {
    await albumResolvePass(s.db, grouping: s.grouping, baseTitleKeys: titles);
  }
  if (undoBreak != 44) await covers.settle(s.db);
  s.editedTitles.addAll(titles);
}

/// A second pass once the edits are committed, as after a tag save: a pass of a
/// scan that was running read the rows as they were.
Future<void> regroupEdited(ImportSession s) async {
  if (s.editedTitles.isEmpty) return;
  try {
    await s.regroup(s.editedTitles);
  } on Object catch (e) {
    // The rows were grouped in the transaction.
    _log.warning('regrouping after an import failed: ${e.runtimeType}');
  }
}
