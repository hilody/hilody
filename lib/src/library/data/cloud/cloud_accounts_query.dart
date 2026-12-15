import 'package:drift/drift.dart';

import '../../../database/database.dart';

typedef CloudAccount = ({Source source, SourceMount mount});

class CloudAccountsQuery {
  CloudAccountsQuery(this.db);
  final AppDatabase db;

  JoinedSelectStatement<HasResultSet, dynamic> _query() =>
      db.select(db.sources).join([
        innerJoin(
          db.sourceMounts,
          db.sourceMounts.sourceId.equalsExp(db.sources.id),
        ),
      ])..where(db.sources.kind.isIn([SourceKind.subsonic, SourceKind.webdav]));

  CloudAccount _read(TypedResult row) => (
    source: row.readTable(db.sources),
    mount: row.readTable(db.sourceMounts),
  );

  Future<CloudAccount?> find(String uid) =>
      (_query()..where(db.sources.uid.equals(uid)))
          .map(_read)
          .getSingleOrNull();

  Future<CloudAccount> live(String uid) async {
    final row = await find(uid);
    if (row == null || row.source.deletedAt != null) {
      throw StateError('Unknown cloud account');
    }
    return row;
  }

  Stream<List<CloudAccount>> watch() =>
      (_query()
            ..where(db.sources.deletedAt.isNull())
            ..orderBy([
              OrderingTerm.desc(db.sources.addedAt),
              OrderingTerm.desc(db.sources.id),
            ]))
          .map(_read)
          .watch();
}
