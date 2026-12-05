import 'dart:async';

import 'package:kanaru/src/media/domain/remote_covers.dart';

/// One load of [FakeRemoteCovers]: answered by hand with [complete], or at
/// once when the port has an `answer`. Releasing an unanswered load completes
/// it as none, like the real cache.
class FakeCoverLoad implements RemoteCoverLoad {
  FakeCoverLoad(this.number, this.ref, this.urgent, this._owner);

  final int number;
  final RemoteCoverRef ref;
  final bool urgent;
  final FakeRemoteCovers _owner;
  final _done = Completer<RemoteCoverResult>();
  var released = false;

  @override
  Future<RemoteCoverResult> get result => _done.future;

  void complete(RemoteCoverResult result) {
    if (!_done.isCompleted) _done.complete(result);
  }

  @override
  void release() {
    if (released) return;
    released = true;
    _owner.events.add('release $number');
    complete(const RemoteCoverNone());
  }
}

/// A covers port that records what is asked of it.
class FakeRemoteCovers implements RemoteCovers {
  FakeRemoteCovers({this.answer, this.group = 'group-1'});

  /// Every load is answered with this at once; null = answered by hand.
  RemoteCoverResult? answer;
  String group;

  final loads = <FakeCoverLoad>[];

  /// `load n` / `release n` in the order they happened.
  final events = <String>[];
  final _changes = StreamController<RemoteCoverChange>.broadcast(sync: true);

  int get released => loads.where((l) => l.released).length;
  int get held => loads.where((l) => !l.released).length;

  void emit(RemoteCoverChange change) => _changes.add(change);

  @override
  RemoteCoverLoad load(RemoteCoverRef ref, {bool urgent = false}) {
    final load = FakeCoverLoad(loads.length + 1, ref, urgent, this);
    loads.add(load);
    events.add('load ${load.number}');
    final now = answer;
    if (now != null) load.complete(now);
    return load;
  }

  @override
  Stream<RemoteCoverChange> get changes => _changes.stream;

  @override
  String groupOf(String installId) => group;

  Future<void> close() => _changes.close();
}
