import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/database_usage.dart';

import 'support/test_db.dart';

void main() {
  late AppDatabase db;

  setUp(() => db = openTestDb());
  tearDown(() => db.close());

  Future<int> size() => DatabaseUsage(db).sizeBytes();

  test('counts the pages in use', () async {
    expect(await size(), greaterThan(0));
  });

  test('drops once rows are deleted, without a VACUUM', () async {
    await db.customStatement('CREATE TABLE filler (body BLOB)');
    await db.customStatement('INSERT INTO filler VALUES (zeroblob(1048576))');
    final full = await size();
    await db.customStatement('DELETE FROM filler');
    expect(await size(), lessThan(full - 1000000));
  });
}
