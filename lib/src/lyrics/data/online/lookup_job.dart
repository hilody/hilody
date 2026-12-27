import 'dart:async';

import '../../../media/domain/track_id.dart';
import '../../../plugins/data/run/run_cancel.dart';
import '../../domain/online/lookup_target.dart';

/// The state of one lookup (one job key): who watches it, its timer and the
/// flags a running walk is checked against. Owned and changed only by
/// `OnlineLookups`; the walk reads it.
class LookupJob {
  LookupJob(this.target);

  final LookupTarget target;

  /// Tracks that watch the job; their rejects all apply (two tracks of one
  /// key share the lookup and its cache row).
  final tracks = <TrackId, int>{};

  /// The tracks whose rejects the last walk read. A track outside it that
  /// starts watching changes what the walk should have known.
  final read = <TrackId>{};
  int watchers = 0;
  int epoch = 0;
  RunCancel cancel = RunCancel();
  Timer? start;
  bool running = false;

  /// A row or a reject changed under the running walk: it walks again from
  /// fresh rows when it ends, and records no end from the old ones.
  bool dirty = false;

  /// Makes the walk that goes take its next step now, not at its next answer.
  void Function()? wake;

  /// Whether a walk that began at [startEpoch] is over: the job was restarted
  /// (`reset`) or nobody watches it any more. The service adds its own
  /// disposal to this.
  bool outdated(int startEpoch) => epoch != startEpoch || watchers == 0;
}
