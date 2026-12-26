import '../../../database/database.dart';

/// What decides whether one online song needs the network.
typedef OnlineTrackRow = ({
  int id,
  int sourceId,
  String kind,
  String uid,
  String? root,
  String? account,
  bool removed,
  bool gone,
});

/// Every cloud and plugin song the lists can play, in one query.
Future<List<OnlineTrackRow>> onlineTracks(AppDatabase db) async {
  final rows = await db
      .customSelect(
        'SELECT t.id, t.source_id, s.kind, s.uid, s.root, s.account, '
        's.deleted_at IS NOT NULL AS removed, '
        "t.scan_error IS 'cloud_gone' AS gone "
        'FROM sources s JOIN tracks t ON t.source_id = s.id '
        "WHERE s.kind <> '${SourceKind.local}' "
        "AND t.status NOT IN "
        "('${TrackStatus.missing}', '${TrackStatus.hidden}') "
        "AND (s.kind <> '${SourceKind.plugin}' "
        "OR t.status = '${TrackStatus.remote}')",
        readsFrom: {db.tracks, db.sources},
      )
      .get();
  return [
    for (final r in rows)
      (
        id: r.read<int>('id'),
        sourceId: r.read<int>('source_id'),
        kind: r.read<String>('kind'),
        uid: r.read<String>('uid'),
        root: r.readNullable<String>('root'),
        account: r.readNullable<String>('account'),
        removed: r.read<bool>('removed'),
        gone: r.read<bool>('gone'),
      ),
  ];
}
