import 'dart:async';

import 'package:flutter_riverpod/misc.dart' show KeepAliveLink;

/// Which load is running (or was cut off) on a search page.
enum SearchLoad { none, first, next }

/// How long finished results stay in memory with nobody looking.
const searchKeepAlive = Duration(minutes: 5);

/// Visibility, interrupted-load and keep-alive bookkeeping of one search
/// controller. Holds no provider state, so it is safe in Riverpod's
/// life-cycle callbacks.
class SearchLifecycle {
  SearchLifecycle(this._takeLink);

  final KeepAliveLink Function() _takeLink;
  KeepAliveLink? _link;
  Timer? _timer;

  /// False between `onCancel` and `onResume`.
  bool visible = true;
  SearchLoad inFlight = SearchLoad.none;
  SearchLoad interrupted = SearchLoad.none;

  /// Results or "no results" are on screen: keep them. Without a viewer the
  /// 5 minutes run from now.
  void hold() {
    _link ??= _takeLink();
    if (!visible) _startTimer();
  }

  /// A failure or a spinner is never kept.
  void release() {
    _timer?.cancel();
    _timer = null;
    _link?.close();
    _link = null;
  }

  /// The last viewer left (or paused).
  void cancelled() {
    visible = false;
    interrupted = inFlight;
    inFlight = SearchLoad.none;
    if (_link != null) _startTimer();
  }

  /// A viewer is back; returns the load that was cut off, if any.
  SearchLoad resumed() {
    visible = true;
    _timer?.cancel();
    _timer = null;
    final kind = interrupted;
    interrupted = SearchLoad.none;
    return kind;
  }

  /// A cut-off load that could not restart yet (the page left again).
  void keepInterrupted(SearchLoad kind) {
    if (interrupted == SearchLoad.none) interrupted = kind;
  }

  bool get holding => _link != null;

  void dispose() {
    _timer?.cancel();
    _timer = null;
    _link = null;
    visible = true;
    inFlight = SearchLoad.none;
    interrupted = SearchLoad.none;
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer(searchKeepAlive, () {
      _link?.close();
      _link = null;
    });
  }
}
