import 'dart:async';

/// A place in the queue of cover fetches.
class CoverSlot {
  CoverSlot._(this._queue, this.urgent);

  final CoverJobQueue _queue;
  bool urgent;
  final _granted = Completer<bool>();
  var _holding = false;
  var _ended = false;

  /// True when the slot is given (call [release] when the work ends); false
  /// when [release] came first.
  Future<bool> get granted => _granted.future;

  /// Leaves the queue; a slot already given stays taken until its work calls
  /// [release].
  void leave() {
    if (!_holding) release();
  }

  /// Leaves the queue, or frees the slot. Idempotent.
  void release() {
    if (_ended) return;
    _ended = true;
    if (_holding) {
      _holding = false;
      _queue._running--;
      _queue._pump();
    } else {
      _queue._waiting.remove(this);
      if (!_granted.isCompleted) _granted.complete(false);
    }
  }
}

/// At most [maxRunning] cover fetches at once. Urgent requests (Now Playing,
/// the media session) go before waiting ordinary ones; each group is first
/// come, first served.
class CoverJobQueue {
  CoverJobQueue({this.maxRunning = 4});

  final int maxRunning;
  final _waiting = <CoverSlot>[];
  int _running = 0;

  int get running => _running;
  int get waiting => _waiting.length;

  CoverSlot request({bool urgent = false}) {
    final slot = CoverSlot._(this, urgent);
    if (urgent) {
      final at = _waiting.indexWhere((s) => !s.urgent);
      _waiting.insert(at < 0 ? _waiting.length : at, slot);
    } else {
      _waiting.add(slot);
    }
    _pump();
    return slot;
  }

  /// Moves a waiting ordinary [slot] behind the urgent ones. A slot that is
  /// running, finished or already urgent is left alone.
  void promote(CoverSlot slot) {
    if (slot.urgent || !_waiting.remove(slot)) return;
    slot.urgent = true;
    final at = _waiting.indexWhere((s) => !s.urgent);
    _waiting.insert(at < 0 ? _waiting.length : at, slot);
  }

  void _pump() {
    while (_running < maxRunning && _waiting.isNotEmpty) {
      final slot = _waiting.removeAt(0);
      _running++;
      slot._holding = true;
      slot._granted.complete(true);
    }
  }
}
