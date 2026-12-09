import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../domain/history/history_days.dart';
import 'home_store_provider.dart';

final _log = Logger('library.home');

/// How long a change of `tracks` keeps the next re-read waiting. The wait is
/// the duration of the last read, between [min] and [max].
class HomeRefreshTiming {
  const HomeRefreshTiming({
    this.min = const Duration(seconds: 1),
    this.max = const Duration(seconds: 5),
  });

  final Duration min;
  final Duration max;
}

/// Tests shorten the throttle through this.
final homeRefreshTimingProvider = Provider<HomeRefreshTiming>(
  (ref) => const HomeRefreshTiming(),
);

/// One version number every Home read watches: a bump means "read again".
///
/// * A play inserted or removed (the store already folds a burst into one
///   event), or a new local day: bump at once, or, when a Home read is
///   running, one bump when the running reads have ended.
/// * A change of `tracks` (a scan, an online write): the first bump comes at
///   once when nothing is running; later ones wait until no read runs and the
///   cooldown (the last read's duration, 1 to 5 s) has passed. Reads never
///   overlap a bump of their own making.
///
/// Every Home read goes through [track]. The day is checked by the page on
/// mount and on resume ([checkDay]); no timer waits for midnight. Everything
/// is cancelled when the provider is disposed.
final homeRefreshProvider = NotifierProvider.autoDispose<HomeRefresh, int>(
  HomeRefresh.new,
);

class HomeRefresh extends Notifier<int> {
  int _running = 0;
  Duration _lastRead = Duration.zero;
  bool _playPending = false;
  bool _tracksDirty = false;
  Timer? _cooldown;
  late DateTime _day;

  @override
  int build() {
    final store = ref.read(homeStoreProvider);
    _day = localDay(ref.read(homeClockProvider)());
    final plays = store.watchPlays().listen(
      (_) => _bumpOrWait(),
      onError: (Object e) =>
          _log.warning('Watching plays failed: ${e.runtimeType}'),
    );
    final tracks = store.watchTracks().listen(
      (_) {
        _tracksDirty = true;
        _tryTracksBump();
      },
      onError: (Object e) =>
          _log.warning('Watching tracks failed: ${e.runtimeType}'),
    );
    ref.onDispose(() {
      unawaited(plays.cancel());
      unawaited(tracks.cancel());
      _cooldown?.cancel();
      _cooldown = null;
    });
    return 0;
  }

  /// Runs [read] as a Home read: while it runs, changes wait for it.
  Future<T> track<T>(Future<T> read) async {
    _running++;
    final sw = Stopwatch()..start();
    try {
      return await read;
    } finally {
      _running--;
      _lastRead = sw.elapsed;
      if (_running == 0 && ref.mounted) _readsEnded();
    }
  }

  /// Bumps when the local day changed since the last check.
  void checkDay() {
    final today = localDay(ref.read(homeClockProvider)());
    if (today == _day) return;
    _day = today;
    _bumpOrWait();
  }

  void _bumpOrWait() {
    if (_running > 0) {
      _playPending = true;
    } else {
      _bump();
    }
  }

  void _readsEnded() {
    if (_playPending) {
      _playPending = false;
      _bump();
      // This bump re-reads everything a waiting `tracks` change touched.
      if (_cooldown == null) _tracksDirty = false;
    }
    _tryTracksBump();
  }

  void _tryTracksBump() {
    if (!_tracksDirty || _running > 0 || _cooldown != null) return;
    _tracksDirty = false;
    _bump();
    final timing = ref.read(homeRefreshTimingProvider);
    final wait = Duration(
      milliseconds: math.min(
        timing.max.inMilliseconds,
        math.max(timing.min.inMilliseconds, _lastRead.inMilliseconds),
      ),
    );
    _cooldown = Timer(wait, () {
      _cooldown = null;
      if (ref.mounted) _tryTracksBump();
    });
  }

  void _bump() {
    if (ref.mounted) state = state + 1;
  }
}

/// Runs [read] as a tracked Home read of [name] (see [HomeRefresh.track]). A
/// failure is logged by type only (no SQL, no titles) and rethrown, so the
/// provider that called keeps its previous value and nothing retries.
Future<T> trackedHomeRead<T>(
  Ref ref,
  String name,
  Future<T> Function() read,
) async {
  try {
    return await ref.read(homeRefreshProvider.notifier).track(read());
  } on Object catch (e) {
    _log.warning('Reading the $name shelf failed: ${e.runtimeType}');
    rethrow;
  }
}
