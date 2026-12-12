import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:kanaru/src/database/database.dart';

import 'paired_format.dart';
import 'paired_recorder.dart';
import 'thread_clock.dart';

/// One step of a write chain: the production call, on an open database.
typedef ChainStep = Future<void> Function(AppDatabase db);

/// A fresh copy of [main] in [scratch], opened with the app's setup.
Future<AppDatabase> openChainCopy(
  File main,
  Directory scratch, {
  QueryInterceptor? interceptor,
}) async {
  final copy = File('${scratch.path}/chain.db');
  for (final f in scratch.listSync()) {
    f.deleteSync();
  }
  main.copySync(copy.path);
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  final executor = NativeDatabase(copy, setup: configureConnection);
  final db = AppDatabase(
    interceptor == null ? executor : executor.interceptWith(interceptor),
  );
  await db.customSelect('SELECT 1').get();
  return db;
}

/// Runs a chain on a fresh copy and returns what each step sent.
Future<List<DumpStep>> recordChain(
  File main,
  Directory scratch,
  Map<String, ChainStep> steps,
) async {
  final recorder = StatementRecorder();
  final db = await openChainCopy(main, scratch, interceptor: recorder);
  try {
    final out = <DumpStep>[];
    for (final e in steps.entries) {
      final sink = <DumpStatement>[];
      recorder.sink = sink;
      await e.value(db);
      recorder.sink = null;
      out.add(DumpStep(e.key, sink));
    }
    return out;
  } finally {
    await db.close();
  }
}

/// Time of the `write.*` step of a chain on a fresh copy, setup steps
/// untimed and nothing recording.
Future<Sample> timeWriteStep(
  File main,
  Directory scratch,
  Map<String, ChainStep> steps,
) async {
  final db = await openChainCopy(main, scratch);
  try {
    late Sample sample;
    for (final e in steps.entries) {
      if (e.key.startsWith('write.')) {
        sample = await timed(() => e.value(db));
      } else {
        await e.value(db);
      }
    }
    return sample;
  } finally {
    await db.close();
  }
}
