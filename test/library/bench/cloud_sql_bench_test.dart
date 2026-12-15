import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/database.dart';
import 'package:kanaru/src/database/track_snapshot_batch.dart';
import 'package:kanaru/src/library/data/browse/folder_rows_query.dart';
import 'package:kanaru/src/library/data/browse/menu_queries.dart';
import 'package:kanaru/src/library/data/browse/song_ids_query.dart';
import 'package:kanaru/src/library/domain/browse/list_sort.dart';
import 'package:kanaru/src/library/domain/browse/song_scope.dart';
import 'package:kanaru/src/library/domain/browse/sort_order.dart';
import 'package:kanaru/src/library/domain/scan/scan_folder.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:sqlite3/sqlite3.dart' as raw;

import 'bench_config.dart';
import 'bench_db.dart';
import 'cloud100k.dart';
import 'library_scan_write_bench.dart';
import 'paired_chains.dart';
import 'paired_format.dart';
import 'paired_replay.dart';
import 'query_capture.dart';
import 'thread_clock.dart';

// Keep direct sibling bounds on locator, as in scope_sql.
String folderSql(String sql) {
  final projected = sql.contains('t.locator >=')
      ? sql
      : sql.replaceAll('t.locator', 't.rel_path');
  return projected.replaceFirst('WHERE t.', "WHERE t.rel_path <> '' AND t.");
}

void main() {
  test(
    'cloud100k SQL',
    () async {
      final dir = await Directory.systemTemp.createTemp('cloud100k-');
      addTearDown(() => dir.delete(recursive: true));
      final scratch = dir.createTempSync();
      final cap = CaptureInterceptor();
      final file = File('${dir.path}/main.db');
      final bench = BenchDb(file, interceptor: cap);
      await bench.open();
      final db = bench.db;
      final (:dav, :sub) = await seedCloud(db);
      final reads = <String, List<DumpStatement>>{};
      Future<void> capture(
        String name,
        Future<dynamic> Function() run, {
        bool path = false,
      }) async {
        final got = await cap.capture(run);
        reads[name] = [
          for (final s in got.statements)
            DumpStatement(true, path ? folderSql(s.sql) : s.sql, s.args),
        ];
      }

      const all = SongScope.all();
      final order = SortOrder.by(SortCriterion.title);
      await capture('tree', () => folderRows(db, [dav]), path: true);
      await capture(
        'scope',
        () => songIds(db, SongScope.folder(dav, folder), order, ''),
        path: true,
      );
      await capture('links', () => trackLinks(db, TrackId(45001)), path: true);
      await capture('folders', () => foldersOf(db, all), path: true);
      await capture('count', () => songCount(db, all));
      await capture('list', () => songIds(db, all, order, ''));
      reads['state'] = [
        DumpStatement(
          true,
          """SELECT folder_key, folder_key='' OR folder_key=? OR instr(?,folder_key||'/')=1 AS covered FROM remote_library_folders WHERE source_id=? AND deleted_at IS NULL""",
          ['$folder/Archive', '$folder/Archive', dav],
        ),
      ];
      await bench.close();
      final d = raw.sqlite3.open(file.path);
      configureConnection(d);
      stdout.writeln(
        d
            .select(
              'SELECT source_id,status,in_library,lib,count(*) FROM tracks GROUP BY 1,2,3,4',
            )
            .toList(),
      );
      expect(
        d
            .select('SELECT count(*) FROM remote_library_folders')
            .single
            .values
            .first,
        20,
      );
      expect(
        d.select('SELECT count(*) FROM tracks WHERE lib=1').single.values.first,
        100000,
      );
      void read(String name, List<DumpStatement> statements) {
        for (final s in statements) {
          stdout.writeln(
            '$name ${s.sql} ${rawPlan(d, s)} rows=${d.select(s.sql, s.args).length}',
          );
        }
        void run() {
          for (final s in statements) {
            drainRead(d, s);
          }
        }

        run();
        final times = <double>[];
        for (var i = 0; i < 20; i++) {
          final w = Stopwatch()..start();
          run();
          times.add(w.elapsedMicroseconds / 1000);
        }
        report(name, times);
      }

      reads.forEach(read);
      final indexes = <String>[];
      for (final name in ['folders', 'list', 'simple']) {
        final original = reads[name == 'simple' ? 'folders' : name]!.single;
        // Paths are canonical. Remove the filename once, then the trailing slash.
        final s = name == 'simple'
            ? DumpStatement(
                true,
                original.sql.replaceFirst(
                  RegExp('CASE WHEN .*? END AS dir'),
                  "rtrim(rtrim(t.rel_path,replace(t.rel_path,'/','')),'/') AS dir",
                ),
                original.args,
              )
            : original;
        final expr = name != 'list'
            ? 'source_id, ${s.sql.substring(name == "simple" ? s.sql.indexOf("rtrim(") : s.sql.indexOf("CASE WHEN"), s.sql.indexOf(" AS dir"))}, rel_path, cover_key'
            : s.sql.split(' ORDER BY ').last;
        final predicate = name != 'list'
            ? "lib=1 AND status='present' AND rel_path<>''"
            : 'lib=1';
        final index = 'cloud_${name}_idx';
        final ddl =
            "CREATE INDEX $index ON tracks(${expr.replaceAll('t.', '')}) WHERE $predicate";
        indexes.add(ddl);
        stdout.writeln(ddl);
        d.execute(ddl);
        final tuned = DumpStatement(
          true,
          s.sql.replaceFirst('tracks t ', 'tracks t INDEXED BY $index '),
          s.args,
        );
        expect(resultOf(d, tuned).digest, resultOf(d, original).digest);
        read('$name.index', [tuned]);
        if (name != 'list') {
          final tree = reads['tree']!.single;
          final covered = DumpStatement(
            true,
            tree.sql.replaceFirst('tracks t ', 'tracks t INDEXED BY $index '),
            tree.args,
          );
          expect(resultOf(d, covered).digest, resultOf(d, tree).digest);
          read('tree.$name', [covered]);
        }
        d.execute('DROP INDEX $index');
      }
      d.close();
      final steps = writes(dav, sub);
      final recorded = await recordChain(file, scratch, steps);

      void plans(raw.Database sql, String variant) {
        for (final step in recorded) {
          if (!step.id.startsWith('write.')) {
            continue;
          }
          final seen = <String>{};
          for (final s in step.statements) {
            if (!seen.add(s.sql)) {
              continue;
            }
            final plan = rawPlan(sql, s);
            expect(plan, isNot(matches(r'SCAN tracks(?! USING )')));
            stdout.writeln(
              '${step.id}$variant ${s.sql.substring(0, s.sql.length.clamp(0, 65))} $plan',
            );
          }
        }
      }

      for (final variant in ['', '.index', '.simple']) {
        final candidate = switch (variant) {
          '.index' => [indexes[0], indexes[1]],
          '.simple' => [indexes[2], indexes[1]],
          _ => <String>[],
        };
        final sql = raw.sqlite3.open(file.path);
        configureConnection(sql);
        for (final ddl in candidate) {
          sql.execute(ddl);
        }

        plans(sql, variant);
        for (final ddl in candidate) {
          sql.execute('DROP INDEX ${ddl.split(' ')[2]}');
        }
        sql.close();
        final samples = <String, List<double>>{};
        for (var i = -1; i < 7; i++) {
          final copy = await openChainCopy(file, scratch);
          try {
            for (final ddl in candidate) {
              await copy.customStatement(ddl);
            }
            for (final e in steps.entries) {
              if (e.key.startsWith('write.')) {
                final t = await timed(() => e.value(copy));
                if (i >= 0) {
                  (samples[e.key] ??= []).add(t.ms);
                }
              } else {
                await e.value(copy);
              }
            }
          } finally {
            await copy.close();
          }
        }
        samples.forEach((name, t) => report('$name$variant', t));
      }
    },
    skip: BenchConfig.fromEnvironment().enabled
        ? false
        : BenchConfig.skipMessage,
    timeout: const Timeout(Duration(minutes: 10)),
  );
}

void report(String name, List<double> times) {
  times.sort();
  stdout.writeln(
    'RESULT $name ${median(times)} ${times[(times.length * .95).ceil() - 1]}',
  );
}

Map<String, ChainStep> writes(int dav, int sub) {
  final range =
      "source_id=$dav AND locator>='${bounds.from}' AND locator<'${bounds.to}'";
  final nodes =
      "DELETE FROM remote_scan_nodes WHERE source_id=$dav AND node_key>='${bounds.from}' AND node_key<'${bounds.to}'";
  final rows = [
    for (final item in scanItems(
      ScanFolder(sourceId: dav, sourceUid: 'dav', root: '/dav'),
      0,
      64,
    ))
      item.built.row,
  ];
  Future<void> check(AppDatabase db, String predicate, int count) async {
    final r = await db
        .customSelect('SELECT count(*) AS n FROM tracks WHERE $predicate')
        .getSingle();
    expect(r.read<int>('n'), count);
  }

  return {
    'write.remove': (db) => db.transaction(() async {
      await db.customStatement(
        "UPDATE remote_library_folders SET deleted_at=2,updated_at=2 WHERE source_id=$dav AND folder_key='$folder'",
      );
      await db.customStatement(
        "UPDATE tracks SET status=CASE WHEN in_library=1 THEN 'remote' ELSE 'hidden' END,lib=in_library WHERE $range AND +status IN ('present','missing')",
      );
      await db.customStatement(nodes);
    }),
    'setup.removed': (db) async {
      await check(db, "$range AND status='remote' AND lib=1", 30);
      await check(db, "$range AND status='hidden' AND lib=0", 2970);
      await db.customStatement(
        "DELETE FROM remote_library_folders WHERE source_id=$dav AND folder_key='$folder'",
      );
    },
    'write.add': (db) => db.transaction(() async {
      await db.customStatement(
        "INSERT INTO remote_library_folders(uid,source_id,folder_key,display_path,added_at,updated_at) VALUES ('dav-$folder',$dav,'$folder','$folder',3,3)",
      );
      await db.customStatement(
        "UPDATE tracks SET status='missing',missing_since=3,lib=0 WHERE $range AND +status='hidden'",
      );
      await db.customStatement(nodes);
    }),
    'setup.added': (db) =>
        check(db, "$range AND status='missing' AND lib=0", 2970),
    'write.rebase': (db) => db.transaction(() async {
      await db.customStatement(
        "UPDATE tracks SET locator='Music/'||locator,rel_path='Music/'||rel_path WHERE source_id=$dav",
      );
    }),
    'setup.rebased': (db) => check(
      db,
      "source_id=$dav AND locator=rel_path AND locator LIKE 'Music/%'",
      50000,
    ),
    'write.ensure': (db) => db.transaction(() async {
      await db
          .customSelect(
            'SELECT folder_key FROM remote_library_folders WHERE source_id=$sub AND deleted_at IS NULL',
          )
          .get();
      final ids = <int>[];
      for (var start = 0; start < 500; start += 100) {
        final args = [
          for (var i = start; i < start + 100; i++) ...[
            'song-$i',
            'Title $i',
            'Artist $i',
            'Album ${i ~/ 12}',
            'rev-$i',
          ],
        ];
        final values = List.filled(100, "(?,?,?,?,?)").join(',');
        final r = await db.customSelect(
          """WITH batch(k,title,artist,album,rev) AS (VALUES $values)
 INSERT INTO tracks(uid,source_id,locator,rel_path,title,title_sort,title_search,artist,album,revision,status,added_at,updated_at)
 SELECT 'sub-'||k,$sub,k,'',title,lower(title),lower(title),artist,album,rev,'remote',4,4 FROM batch WHERE true
 ON CONFLICT(source_id,locator) DO UPDATE SET scan_error=CASE WHEN scan_error='cloud_gone' THEN NULL ELSE scan_error END RETURNING id""",
          variables: variablesOf(args),
        ).get();
        ids.addAll(r.map((x) => x.read<int>('id')));
      }
      await db.customStatement(
        "UPDATE tracks SET in_library=1,added_at=5 WHERE id IN (${List.filled(500, '?').join(',')}) AND +status='remote' AND in_library=0",
        ids,
      );
    }),
    'setup.ensured': (db) => check(
      db,
      "source_id=$sub AND status='remote' AND lib=1 AND in_library=1",
      5500,
    ),
    'write.single': (db) => db.transaction(() async {
      for (final row in rows) {
        await upsertTrackSnapshot(db, db.tracks, row);
      }
    }),
    'setup.reset': (db) async {
      await check(db, 'source_id=$dav', 50064);
      await db.customStatement(
        'DELETE FROM tracks WHERE source_id=$dav AND id>100500',
      );
    },
    'write.batch': (db) => db.transaction(() async {
      await upsertTrackSnapshots(db, db.tracks, rows);
    }),
    'setup.end': (db) => check(db, 'source_id=$dav', 50064),
  };
}
