import 'package:drift/drift.dart' show Variable;

import '../../../database/app_database.dart';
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
