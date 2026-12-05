import 'dart:async';

import '../../../media/domain/remote_covers.dart';
import '../../../plugins/domain/net/cancel_token.dart';
import 'cover_job_queue.dart';

/// One cover being found for an item. Every load of the item joins it; it
/// ends once, with a result, and then leaves the cache's job map.
class CoverJob {
  CoverJob({
    required this.itemKey,
    required this.installId,
    required this.urgent,
    this.url,
  });

  final String itemKey;
  final String installId;

  /// The first link a load brought; a load without one may join a job that
  /// a later load gives a link.
  String? url;

  /// Asked for by Now Playing or the media session; read when the job asks
  /// for its queue place.
  bool urgent;

  /// Loads that have not released it.
  int holders = 0;

  final cancel = CancelToken();
  CoverSlot? slot;
  final done = Completer<RemoteCoverResult>();

  bool get cancelled => cancel.isCancelled;
}

/// A load of a [CoverJob]. Releasing it twice is harmless.
class CoverLoadHandle implements RemoteCoverLoad {
  CoverLoadHandle(this._job, this._onRelease);

  final CoverJob _job;
  final void Function(CoverJob job) _onRelease;
  var _released = false;

  @override
  Future<RemoteCoverResult> get result => _job.done.future;

  @override
  void release() {
    if (_released) return;
    _released = true;
    _onRelease(_job);
  }
}
