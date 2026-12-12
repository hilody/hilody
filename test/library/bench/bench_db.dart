import 'dart:io';

import 'package:drift/drift.dart' show ApplyInterceptor, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:kanaru/src/database/database.dart';

import 'query_capture.dart';

/// A bench database file opened with the app's connection setup, in process
/// (no background isolate: its hop adds the same constant to both sides of a
/// comparison and would only hide a ratio).
class BenchDb {
  BenchDb(this.file, {this.interceptor});

  final File file;
  final CaptureInterceptor? interceptor;
  AppDatabase? _db;

  AppDatabase get db => _db ?? (throw StateError('closed'));

  /// Opens the file and runs one trivial statement, so the open and the
  /// schema check are done before a clock starts.
  Future<void> open() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final executor = NativeDatabase(file, setup: configureConnection);
    final opened = AppDatabase(
      interceptor == null ? executor : executor.interceptWith(interceptor!),
    );
    _db = opened;
    try {
      await opened.customSelect('PRAGMA schema_version').get();
    } catch (_) {
      _db = null;
      await opened.close();
      rethrow;
    }
  }

  Future<void> close() async {
    final d = _db;
    _db = null;
    if (d != null) await d.close();
  }

  /// Closes and opens again: SQLite's page cache starts empty (the OS file
  /// cache stays warm, so "cold" is a cold connection, not a cold disk).
  Future<void> reopen() async {
    await close();
    await open();
  }
}

/// Median of [values] (the mean of the two middle ones for an even count).
double median(List<double> values) {
  final v = [...values]..sort();
  final mid = v.length ~/ 2;
  return v.length.isOdd ? v[mid] : (v[mid - 1] + v[mid]) / 2;
}
