import 'dart:io';

import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/playlist_entry_sql.dart';
import 'package:hilody/src/database/track_duplicates.dart';
import 'package:hilody/src/library/data/playlists/playlist_add_writes.dart';
import 'package:hilody/src/library/data/scan/scan_writer.dart';
import 'package:hilody/src/library/domain/playlists/playlist_models.dart';
import 'package:hilody/src/library/domain/scan/scan_folder.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:sqlite3/sqlite3.dart' as raw;

import '../../database/support/test_db.dart';
import 'bench_case.dart';
import 'bench_db.dart';
import 'library_browse_cases.dart';
import 'library_control_cases.dart';
import 'library_scale_fixture.dart';
import 'library_scan_write_bench.dart';
import 'library_song_cases.dart';
import 'paired_chains.dart';
import 'paired_format.dart';
import 'query_capture.dart';
import 'write_state.dart';

const _rules = DuplicateRules(
  losslessCodecs: {'flac'},
  losslessExtensions: {'flac'},
);

/// Writes `main.db` (the seeded library, checkpointed: no `-wal` file) and
/// `statements.json` of the code under test into [out]: the real SELECTs of
/// every read case and the real statements of every write chain, so a replay
/// needs none of this commit's production code.
Future<PairedDump> writePairedDump(
  Directory out,
  LibraryShape shape, {
  int scanFiles = 2000,
  String? commit,
}) async {
  out.createSync(recursive: true);
  final main = File('${out.path}/${PairedDump.dbName}');
  final scratch = await Directory.systemTemp.createTemp('hilody-bench-pair-');
  final sqlScratch = await Directory.systemTemp.createTemp(
    'hilody-bench-pair-',
  );
  final capture = CaptureInterceptor();
  final bench = BenchDb(main, interceptor: capture);
  try {
    await bench.open();
    final db = bench.db;
    final seeded = await seedLibraryScale(db, shape: shape);
    final picks = await pickTargets(db, seeded, shape);
    final problems = <String>[];
    final reads = await _captureReads(db, capture, picks, problems);
    if (problems.isNotEmpty) {
      throw StateError('read cases are wrong:\n${problems.join('\n')}');
    }
    final check = StateChecker(db, seeded.hasLibraryColumns, <String>[]);
    final local = await check.ids(
      "uid LIKE 'l-%' AND status = 'present' AND dup_hidden = 0",
    );
    final remote = await check.ids("status = 'remote'");
    final remoteNew = await check.ids(
      "status = 'remote'${notInLibrary(seeded)}",
    );
    final counts = await _counts(db);
    final schemaHash = textDigest(
      (await db
              .customSelect(
                "SELECT group_concat(sql, ';') AS s FROM (SELECT sql FROM "
                'sqlite_master WHERE sql IS NOT NULL ORDER BY type, name)',
              )
              .getSingle())
          .read<String>('s'),
    );
    await db.customStatement('PRAGMA wal_checkpoint(TRUNCATE)');
    await bench.close();
    for (final suffix in ['-wal', '-shm']) {
      final f = File('${main.path}$suffix');
      if (f.existsSync()) f.deleteSync();
    }

    final chains = <List<DumpStep>>[];
    Future<void> chain(
      Map<String, ChainStep> steps, {
      bool share = false,
    }) async {
      final recorded = await recordChain(main, scratch, steps);
      if (!share) {
        chains.add(recorded);
        return;
      }
      // The part of each step that is SQL, from alternating runs.
      final shares = await measureShares(
        main,
        scratch,
        sqlScratch,
        steps,
        recorded,
      );
      chains.add([
        for (final s in recorded)
          s.timed ? DumpStep(s.id, s.statements, sqlShare: shares[s.id]) : s,
      ]);
    }

    Future<void> on(AppDatabase d) =>
        applyDuplicateHiding(d, enabled: true, rules: _rules);
    Future<void> off(AppDatabase d) =>
        applyDuplicateHiding(d, enabled: false, rules: _rules);
    await chain({
      'setup.off': off,
      'write.dupHidingOn': on,
      'write.dupHidingOff': off,
    });
    final now = benchNow.millisecondsSinceEpoch;
    await chain({
      'write.sourceHide': (d) => removeSource(d, seeded.localSourceId, now),
      'write.sourceUnhide': (d) => reviveSource(
        d,
        seeded.localSourceId,
        now + 1,
        name: 'Music',
        account: null,
        configJson: '{}',
        credentialRef: null,
        scansIntoLibrary: false,
      ),
    });
    ChainStep queue(List<int> ids) =>
        (d) => d.transaction(() async {
          final id = await insertPlaylistRow(
            d,
            name: 'Queue',
            now: now,
            kind: PlaylistKind.queue,
            savedAt: now,
          );
          await appendEntries(d, id, ids, now);
        });
    final queueSize = shape.ofNominal(50000);
    await chain({
      'write.savedQueueLocal': queue(local.take(queueSize).toList()),
    }, share: true);
    await chain({
      'write.savedQueueRemote': queue(remote.take(queueSize).toList()),
    }, share: true);
    ChainStep add(List<int> ids) =>
        (d) => addToPlaylistsWrite(
          d,
          tracks: [for (final i in ids) TrackId(i)],
          playlistUids: const [],
          newPlaylistNames: ['Bench'],
          policy: DuplicatePolicy.skipExisting,
          now: now,
        );
    await chain({
      'write.playlistAddLocal': add(
        local.take(shape.ofNominal(10000)).toList(),
      ),
    }, share: true);
    await chain({
      'write.playlistAddRemote': add(
        remoteNew.take(shape.ofNominal(6000)).toList(),
      ),
    });
    late int source;
    Future<void> scan(AppDatabase d, {required bool reread}) async {
      final folder = ScanFolder(
        sourceId: source,
        sourceUid: 'src-scan',
        root: '/scan',
      );
      final files = scanFiles;
      final lastId = [...local, ...remote].reduce((a, b) => a > b ? a : b);
      for (var s = 0; s < files; s += writeBatchRows) {
        final end = s + writeBatchRows > files ? files : s + writeBatchRows;
        await writeBatch(
          d,
          source,
          scanItems(folder, s, end, storedIdBase: reread ? lastId + 1 : null),
        );
      }
    }

    await chain({
      'setup.source': (d) async {
        source = await addSource(d, uid: 'src-scan', root: '/scan');
        await addMount(d, source, root: '/scan');
      },
      'write.scanInsert': (d) => scan(d, reread: false),
      'write.scanReread': (d) => scan(d, reread: true),
    }, share: true);

    final dump = PairedDump(
      shape: shape.name,
      counts: counts,
      sqlite: raw.sqlite3.version.libVersion,
      schemaHash: schemaHash,
      commit: commit,
      reads: reads,
      chains: chains,
    );
    dump.save(out);
    return dump;
  } finally {
    await bench.close();
    await scratch.delete(recursive: true);
    await sqlScratch.delete(recursive: true);
  }
}

/// The distinct statements each read case sends, in order.
Future<List<DumpRead>> _captureReads(
  AppDatabase db,
  CaptureInterceptor capture,
  CasePicks picks,
  List<String> problems,
) async {
  final reads = <DumpRead>[];
  for (final c in [
    ...songListCases(db, picks),
    ...browseCases(db, picks),
    ...controlCases(db),
  ]) {
    final got = await capture.capture(c.run);
    // The checks of the plain bench: a case sends a statement, and finds rows
    // unless it may find none.
    if (got.statements.isEmpty) problems.add('${c.id}: sent no statement');
    if (c.expectRows && got.result == 0) {
      problems.add('${c.id}: found no rows');
    }
    for (var i = 0; i < got.statements.length; i++) {
      final s = got.statements[i];
      reads.add(
        DumpRead(
          got.statements.length > 1 ? '${c.id}#${i + 1}' : c.id,
          DumpStatement(true, s.sql, s.args),
        ),
      );
    }
  }
  return reads;
}

/// Row counts every commit has, so two dumps can be checked as one library.
Future<Map<String, int>> _counts(AppDatabase db) async {
  Future<int> n(String sql) async =>
      (await db.customSelect(sql).getSingle()).data.values.first as int;
  return {
    'tracks': await n('SELECT count(*) FROM tracks'),
    'local': await n("SELECT count(*) FROM tracks WHERE uid LIKE 'l-%'"),
    'remote': await n("SELECT count(*) FROM tracks WHERE status = 'remote'"),
    'trackArtists': await n('SELECT count(*) FROM track_artists'),
    'playlistEntries': await n('SELECT count(*) FROM playlist_entries'),
  };
}
