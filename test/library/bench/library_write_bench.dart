import 'dart:io';

import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/track_duplicates.dart';

import 'bench_config.dart';
import 'bench_control.dart';
import 'bench_db.dart';
import 'bench_output.dart';
import 'library_scale_fixture.dart';
import 'library_scan_write_bench.dart';
import 'library_write_playlists.dart';
import 'query_capture.dart';
import 'thread_clock.dart';
import 'write_state.dart';

/// Runs per write path; the median is reported.
const int writeRuns = 3;

const _rules = DuplicateRules(
  losslessCodecs: {'flac'},
  losslessExtensions: {'flac'},
);

BenchRecord writeRecord(
  String stmt,
  String shape,
  List<Sample> samples,
  int rows,
  String state,
) => BenchRecord(
  stmt: 'write.$stmt',
  shape: shape,
  warmMs: medianOf(samples).ms,
  warmCpuMs: medianOf(samples).cpuMs,
  rows: rows,
  digest: textDigest(state),
  write: true,
);

Future<Sample> timeIt(Future<void> Function() body) => timed(body);

/// Scan insert and re-read for every shape of [config] (minutes long, so a
/// part of its own). The state read back is the row counts of the scanned
/// tables.
Future<List<String>> runScanBench(BenchConfig config, BenchOutput out) async {
  final problems = <String>[];
  for (final shape in config.shapes) {
    final dir = await Directory.systemTemp.createTemp('hilody-bench-');
    final shapeProblems = <String>[];
    final records = <BenchRecord>[];
    final control = BenchDb(File('${dir.path}/control.db'));
    try {
      await control.open();
      records.add(
        await timeControl(
          control.db,
          id: 'scan.control.before',
          shape: shape.name,
        ),
      );
      if (config.selects('write.scanInsert') ||
          config.selects('write.scanReread')) {
        final scanDir = await Directory('${dir.path}/scan')
            .create(recursive: true);
        final scans = <ScanTimes>[
          for (var i = 0; i < writeRuns; i++)
            await timeScan(scanDir, shape.local),
        ];
        final state = scans.last.state;
        if (!state.startsWith('${shape.local}/')) {
          shapeProblems.add('scan: tracks $state, expected ${shape.local}');
        }
        for (final (name, ms) in [
          ('scanInsert', [for (final s in scans) s.insert]),
          ('scanReread', [for (final s in scans) s.reread]),
        ]) {
          if (config.selectsStatement('write.$name')) {
            records.add(writeRecord(name, shape.name, ms, shape.local, state));
          }
        }
      }
      records.add(
        await timeControl(
          control.db,
          id: 'scan.control.after',
          shape: shape.name,
        ),
      );
    } finally {
      await control.close();
      await dir.delete(recursive: true);
    }
    if (config.only.isNotEmpty &&
        !records.any((r) => !isControl(r.stmt)) &&
        config.part != BenchPart.all) {
      shapeProblems.add('BENCH_ONLY selected no scan path');
    }
    await out.publish(
      records,
      config: config,
      part: BenchPart.scan,
      shape: shape.name,
      problems: shapeProblems.length,
    );
    problems.addAll(shapeProblems);
  }
  return problems;
}

/// Write costs for every shape of [config]: bulk hide of a source and its
/// return, duplicate hiding on and off, saved-queue rows (50 000 local ids
/// and every remote id), user-playlist adds. After the writes the state is
/// read back and digested, and the Library count is checked at every step;
/// a count that is not the expected one is a problem.
Future<List<String>> runWriteBench(BenchConfig config, BenchOutput out) async {
  final problems = <String>[];
  for (final shape in config.shapes) {
    final dir = await Directory.systemTemp.createTemp('hilody-bench-');
    final shapeProblems = <String>[];
    var records = <BenchRecord>[];
    try {
      records = await _writeShape(shape, dir, config, out, shapeProblems);
    } finally {
      await dir.delete(recursive: true);
    }
    if (config.only.isNotEmpty &&
        !records.any((r) => !isControl(r.stmt)) &&
        config.part != BenchPart.all) {
      shapeProblems.add('BENCH_ONLY selected no write path');
    }
    await out.publish(
      records,
      config: config,
      part: BenchPart.write,
      shape: shape.name,
      problems: shapeProblems.length,
    );
    problems.addAll(shapeProblems);
  }
  return problems;
}

Future<List<BenchRecord>> _writeShape(
  LibraryShape shape,
  Directory dir,
  BenchConfig config,
  BenchOutput out,
  List<String> problems,
) async {
  final started = Stopwatch()..start();
  final bench = BenchDb(File('${dir.path}/hilody.db'));
  await bench.open();
  try {
    final db = bench.db;
    if (shape.needsLibraryColumns &&
        !await tracksHaveColumns(db, ['in_library', 'excluded_at'])) {
      await out.line(
        'BENCH skip shape=${shape.name}: this schema has no in_library / '
        'excluded_at',
      );
      if (config.explicitShape) {
        problems.add('shape ${shape.name} needs in_library and excluded_at');
      }
      return const [];
    }
    final seeded = await seedLibraryScale(db, shape: shape);
    await out.line('BENCH seeded writes shape=${shape.name}');
    final check = StateChecker(db, seeded.hasLibraryColumns, problems);
    await check.check('seeded');
    final records = <BenchRecord>[
      await timeControl(db, id: 'write.control.before', shape: shape.name),
    ];
    if (config.selects('write.dupHiding')) {
      records.addAll(await _dupHiding(db, shape, check));
    }
    if (config.selects('write.source')) {
      records.addAll(
        await _sourceRemoval(db, seeded.localSourceId, shape, check),
      );
    }
    final visibleBefore = await check.visible();
    if (config.selects('write.savedQueue')) {
      records.addAll(await savedQueues(db, shape, check));
    }
    // A saved queue is not a user playlist: the Library holds what it held
    // before the queues.
    final afterQueues = await check.visible();
    if (afterQueues != visibleBefore) {
      problems.add(
        'saved queues changed the Library: $visibleBefore -> $afterQueues',
      );
    }
    if (config.selects('write.playlistAdd')) {
      records.addAll(await playlistAdds(db, shape, seeded, check));
      await check.check('after the playlist adds');
    }
    records.add(
      await timeControl(db, id: 'write.control.after', shape: shape.name),
    );
    await out.line(
      'BENCH done writes shape=${shape.name} in ${started.elapsed.inSeconds}s',
    );
    return [
      for (final r in records)
        if (isControl(r.stmt) || config.selectsStatement(r.stmt)) r,
    ];
  } finally {
    await bench.close();
  }
}

/// Duplicate hiding switched on, then off, with about half the local rows in
/// a group of copies. One uncounted cycle first, so every counted run starts
/// from "nothing hidden".
Future<List<BenchRecord>> _dupHiding(
  AppDatabase db,
  LibraryShape shape,
  StateChecker check,
) async {
  Future<void> on() => applyDuplicateHiding(db, enabled: true, rules: _rules);
  Future<void> off() => applyDuplicateHiding(db, enabled: false, rules: _rules);
  await on();
  await off();
  final onMs = <Sample>[];
  final offMs = <Sample>[];
  var hidden = 0;
  var onState = '';
  var offState = '';
  for (var i = 0; i < writeRuns; i++) {
    onMs.add(await timeIt(on));
    hidden = await check.count('dup_hidden = 1');
    if (hidden == 0) check.problems.add('duplicate hiding hid nothing');
    onState = await check.check('duplicates on');
    offMs.add(await timeIt(off));
    if (await check.count('dup_hidden = 1') != 0) {
      check.problems.add('duplicate hiding off left rows hidden');
    }
    offState = await check.check('duplicates off');
  }
  return [
    writeRecord('dupHidingOn', shape.name, onMs, hidden, onState),
    writeRecord('dupHidingOff', shape.name, offMs, hidden, offState),
  ];
}

/// Removing the local source (every row hidden) and bringing it back.
Future<List<BenchRecord>> _sourceRemoval(
  AppDatabase db,
  int sourceId,
  LibraryShape shape,
  StateChecker check,
) async {
  var now = benchNow.millisecondsSinceEpoch;
  Future<void> remove() => removeSource(db, sourceId, ++now);
  Future<void> revive() => reviveSource(
    db,
    sourceId,
    ++now,
    name: 'Music',
    account: null,
    configJson: '{}',
    credentialRef: null,
    scansIntoLibrary: false,
  );
  // Bringing a source back marks its rows `missing` until the next scan sees
  // them; put them back to `present` (not timed) so every run hides the rows
  // a live library has.
  Future<void> restore() => db.customStatement(
    "UPDATE tracks SET status = 'present', missing_since = NULL "
    "WHERE source_id = $sourceId AND status = 'missing'",
  );
  await remove();
  await revive();
  await restore();
  final removeMs = <Sample>[];
  final reviveMs = <Sample>[];
  var hidden = 0;
  var hiddenState = '';
  var backState = '';
  for (var i = 0; i < writeRuns; i++) {
    removeMs.add(await timeIt(remove));
    hidden = await check.count("status = 'hidden'");
    hiddenState = await check.check('source removed');
    reviveMs.add(await timeIt(revive));
    await restore();
    backState = await check.check('source back');
  }
  return [
    writeRecord('sourceHide', shape.name, removeMs, hidden, hiddenState),
    writeRecord('sourceUnhide', shape.name, reviveMs, hidden, backState),
  ];
}
