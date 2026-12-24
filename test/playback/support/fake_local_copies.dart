import 'dart:async';

import 'package:hilody/src/extension/domain/local_copies.dart';

/// A scripted [LocalCopies]. [reportBroken] only records: a keeper that goes
/// on offering the broken file must not make the player loop.
class FakeLocalCopies implements LocalCopies {
  @override
  Map<int, LocalCopyFile> ready = {};
  final broken = <int>[];
  final _changes = StreamController<void>.broadcast();

  @override
  Stream<void> get changes => _changes.stream;

  @override
  void reportBroken(int trackId) => broken.add(trackId);

  /// Says [ready] changed.
  void changed() => _changes.add(null);
}
