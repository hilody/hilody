import 'dart:async';
import 'dart:io';

import 'package:kanaru/src/online/data/cache/cover_file_ops.dart';

/// A hold a test opens by hand; every gate still closed is opened by
/// [HeldFileOps.openAll] so a failing test never leaves a trim waiting.
class Gate {
  final _done = Completer<void>();

  Future<void> get passed => _done.future;

  void open() {
    if (!_done.isCompleted) _done.complete();
  }
}

/// File operations of the cover cache that a test can hold or make fail. The
/// hook sees the operation (`rename` with the target, `delete` with the
/// path) before it runs; a future it returns holds the operation.
class HeldFileOps extends CoverFileOps {
  Future<void> Function(String op, String path)? before;

  final _gates = <Gate>[];

  Gate gate() {
    final g = Gate();
    _gates.add(g);
    return g;
  }

  void openAll() {
    for (final g in _gates) {
      g.open();
    }
  }

  /// Throws a [FileSystemException] for a rename whose target matches.
  bool Function(String target)? failRename;

  /// Throws for a listing, a size or a time of a matching path.
  bool Function(String path)? failList;
  bool Function(String path)? failLength;

  /// A stat error: the type of a matching path answers `notFound`.
  bool Function(String path)? failType;

  @override
  Future<List<FileSystemEntity>> list(Directory dir) {
    if (failList?.call(dir.path) ?? false) {
      throw FileSystemException('listing refused', dir.path);
    }
    return super.list(dir);
  }

  @override
  Future<int> length(File file) {
    if (failLength?.call(file.path) ?? false) {
      throw FileSystemException('size refused', file.path);
    }
    return super.length(file);
  }

  @override
  Future<FileSystemEntityType> type(String path) async {
    if (failType?.call(path) ?? false) return FileSystemEntityType.notFound;
    return super.type(path);
  }

  @override
  Future<void> rename(String from, String to) async {
    await before?.call('rename', to);
    if (failRename?.call(to) ?? false) {
      throw FileSystemException('rename refused', to);
    }
    await super.rename(from, to);
  }

  @override
  Future<void> delete(FileSystemEntity entity) async {
    await before?.call('delete', entity.path);
    await super.delete(entity);
  }
}
