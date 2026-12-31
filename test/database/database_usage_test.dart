import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/database_usage.dart';
import 'package:hilody/src/foundation/domain/stored_data.dart';

import 'support/test_db.dart';

class _Cache implements StoredData {
  _Cache(this.bytes);
  final int bytes;
  @override
  String get id => 'cache';
  @override
  Future<int> sizeBytes() async => bytes;
  @override
  Future<void> clear() async {}
}

void main() {
  late AppDatabase db;

  setUp(() => db = openTestDb());
  tearDown(() => db.close());

  Future<int> size([List<StoredData> caches = const []]) =>
      DatabaseUsage(db, cachesInside: caches).sizeBytes();

  test('leaves out the caches inside and is never negative', () async {
    final all = await size();
    expect(all, greaterThan(0));
    expect(await size([_Cache(100), _Cache(20)]), all - 120);
    expect(await size([_Cache(all * 2)]), 0);
  });

  test('drops once rows are deleted, without a VACUUM', () async {
    await db.customStatement('CREATE TABLE filler (body BLOB)');
    await db.customStatement('INSERT INTO filler VALUES (zeroblob(1048576))');
    final full = await size();
    await db.customStatement('DELETE FROM filler');
    expect(await size(), lessThan(full - 1000000));
  });
}
