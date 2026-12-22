import 'package:collection/collection.dart';
import 'package:drift/drift.dart' show Variable;

import '../../../database/app_database.dart';
import '../../../library/data/edits/track_edits_store.dart';
import '../../../library/domain/tags/track_edits.dart';
import '../../../media/domain/track_id.dart';
import 'card_refs.dart';

/// The artist and album ids stored for track [id], again whenever they
/// change and only then. No refs for a track without details, with no ids or
/// with a blob that cannot be read ([decodeCardRefs] never throws).
Stream<CardRefs> watchCardRefs(AppDatabase db, TrackId id) => db
    .customSelect(
      'SELECT extra_tags FROM track_details WHERE track_id = ?',
      variables: [Variable.withInt(id.value)],
      readsFrom: {db.trackDetails},
    )
    .watchSingleOrNull()
    .map((row) => decodeCardRefs(row?.readNullable<String>('extra_tags')))
    .distinct();

/// The credit of a song whose artist the user edited: the names it [shows]
/// now, and the [original] names of the plugin, null when never recorded.
typedef EditedArtists = ({List<String> shows, List<String>? original});

/// The edited credit of track [id], again whenever it changes; null while the
/// artist is not edited.
Stream<EditedArtists?> watchEditedArtists(AppDatabase db, TrackId id) => db
    .customSelect(
      'SELECT e.*, a.artist_name FROM tracks t '
      'JOIN track_edits e ON e.track_uid = t.uid '
      'LEFT JOIN track_artists a ON a.track_id = t.id '
      'WHERE t.id = ? ORDER BY a.position',
      variables: [Variable.withInt(id.value)],
      readsFrom: {db.tracks, db.trackEdits, db.trackArtists},
    )
    .watch()
    .map<EditedArtists?>((rows) {
      if (rows.isEmpty) return null;
      final r = rows.first;
      final edit = decodeTrackEditRow(
        trackUid: r.read<String>('track_uid'),
        editsJson: r.read<String>('edits'),
        sourceJson: r.readNullable<String>('source'),
        sourceKind: r.read<String>('source_kind'),
        version: r.read<int>('version'),
        updatedAt: r.read<int>('updated_at'),
      );
      if (edit is! UsableTrackEdit ||
          !edit.edits.contains(TrackEditField.artist)) {
        return null;
      }
      return (
        shows: [
          for (final row in rows) ?row.readNullable<String>('artist_name'),
        ],
        original: edit.source?.artists,
      );
    })
    .distinct(
      (a, b) =>
          (a == null) == (b == null) &&
          const ListEquality<String>().equals(a?.shows, b?.shows) &&
          const ListEquality<String>().equals(a?.original, b?.original),
    );
