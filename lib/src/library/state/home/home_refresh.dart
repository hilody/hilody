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

/// The bounds of the cooldown; a test overrides them to run it in a few
/// milliseconds.
final homeRefreshTimingProvider = Provider<HomeRefreshTiming>(
  (ref) => const HomeRefreshTiming(),
);

/// One version number every Home read watches: a bump means "read again".
///
/// The rule for everything that reads (shelf providers, see-all lists):
///
/// * **A read is one tracked unit.** [track] wraps the whole read of a shelf
///   or of a see-all list (its keys and its rows together), never half of it.
///   Reads that run together form a *batch*; a batch ends when the last one
///   does.
/// * **The answer comes before the next bump.** A batch end is handled from a
///   zero timer, after the caller has used its answer, so a bump never throws
///   away the read that just finished.
/// * **Bumps wait for the batch.** A play inserted or removed (the store folds
///   a burst into one event) or a new local day bumps at once when no batch
///   runs, else one bump follows the batch. A change of `tracks` (a scan, an
///   online write) bumps at once when idle; later ones wait until no batch
///   runs and a cooldown has passed. The cooldown starts when the batch
///   *ends* and lasts as long as the whole batch took (1 to 5 s), so reads
///   slower than the minimum still get their turn instead of being re-read
///   from the start for as long as a scan writes.
/// * **A read that never ends stops counting after 30 s**, fails with a
///   `TimeoutException` (logged by type) and its caller reads again at the
///   next bump, so a stuck read cannot freeze a shelf or an open see-all page.
///
/// The day is checked by the page ([checkDay], on mount and on resume); no
/// timer waits for midnight. Everything is cancelled when the provider is
/// disposed.
final homeRefreshProvider = NotifierProvider.autoDispose<HomeRefresh, int>(
  HomeRefresh.new,
);

class HomeRefresh extends Notifier<int> {
  /// A read still running after this long no longer holds the others back.
  static const readLimit = Duration(seconds: 30);

  int _running = 0;
  DateTime? _batchStart;
  Timer? _settle;
  Timer? _cooldown;
  DateTime? _cooldownEnd;
  bool _playPending = false;
  bool _tracksDirty = false;
  final _limits = <Timer>{};
  late DateTime _day;

  bool get _busy => _running > 0 || _settle != null;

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
      _settle?.cancel();
      _cooldown?.cancel();
      for (final t in _limits) {
        t.cancel();
      }
      _limits.clear();
    });
    return 0;
  }

  /// Runs [read] as one tracked Home read (see the class comment). [read] is
  /// called after the read is counted. A read that is still running after
  /// [readLimit] stops counting and fails with a [TimeoutException], so its
  /// caller (a shelf, a see-all list) is free to read again; its late answer is
  /// ignored.
  Future<T> track<T>(Future<T> Function() read) async {
    if (_running == 0) {
      // A read that starts right after a batch end continues that batch.
      _settle?.cancel();
      _settle = null;
      _batchStart ??= ref.read(homeClockProvider)();
    }
    _running++;
    var counted = true;
    final tooLong = Completer<T>();
    late final Timer limit;
    limit = Timer(readLimit, () {
      _limits.remove(limit);
      if (!counted) return;
      counted = false;
      _log.warning(
        'A Home read ran past ${readLimit.inSeconds} s: TimeoutException',
      );
      tooLong.completeError(
        TimeoutException('A Home read ran too long', readLimit),
      );
      _release();
    });
    _limits.add(limit);
    try {
      return await Future.any([read(), tooLong.future]);
    } finally {
      limit.cancel();
      _limits.remove(limit);
      if (counted) {
        counted = false;
        _release();
      }
    }
  }

  /// Bumps when the local day changed since the last check.
  void checkDay() {
    final today = localDay(ref.read(homeClockProvider)());
    if (today == _day) return;
    _day = today;
    _bumpOrWait();
  }

  void _release() {
    _running--;
    if (_running > 0 || !ref.mounted) return;
    // After the caller used its answer (its continuation runs first).
    _settle = Timer(Duration.zero, () {
      _settle = null;
      if (ref.mounted) _batchEnded();
    });
  }

  void _batchEnded() {
    final started = _batchStart;
    _batchStart = null;
    final took = started == null
        ? Duration.zero
        : ref.read(homeClockProvider)().difference(started);
    if (_playPending) {
      _playPending = false;
      _bump();
      // This bump re-reads everything a waiting `tracks` change touched.
      _tracksDirty = false;
    }
    final timing = ref.read(homeRefreshTimingProvider);
    final wait = Duration(
      milliseconds: math.min(
        timing.max.inMilliseconds,
        math.max(timing.min.inMilliseconds, took.inMilliseconds),
      ),
    );
    // No timer yet: one is armed only when a change of `tracks` has to wait
    // (see [_tryTracksBump]), so an idle page holds no timer.
    _cooldown?.cancel();
    _cooldown = null;
    _cooldownEnd = ref.read(homeClockProvider)().add(wait);
    // A change that waited for the batch now waits for the cooldown.
    _tryTracksBump();
  }

  void _bumpOrWait() {
    if (_busy) {
      _playPending = true;
    } else {
      _bump();
    }
  }

  void _tryTracksBump() {
    if (!_tracksDirty || _busy || _cooldown != null) return;
    final end = _cooldownEnd;
    if (end != null) {
      var left = end.difference(ref.read(homeClockProvider)());
      // A clock moved back must not stretch the wait past the cooldown's cap.
      final cap = ref.read(homeRefreshTimingProvider).max;
      if (left > cap) left = cap;
      if (left > Duration.zero) {
        _cooldown = Timer(left, () {
          _cooldown = null;
          _cooldownEnd = null;
          if (ref.mounted) _tryTracksBump();
        });
        return;
      }
      _cooldownEnd = null;
    }
    _tracksDirty = false;
    _bump();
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
    return await ref.read(homeRefreshProvider.notifier).track(read);
  } on Object catch (e) {
    _log.warning('Reading the $name shelf failed: ${e.runtimeType}');
    rethrow;
  }
}
