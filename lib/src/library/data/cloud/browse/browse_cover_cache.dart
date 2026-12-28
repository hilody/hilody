import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:logging/logging.dart';

import '../../../domain/cloud/browse/browse_result.dart';
import 'account_browse_runner.dart';

final _log = Logger('library.cloud.browse_cover_cache');

/// Rounds 2x the display card pixel size up to 300 or 600 for thumbnail fetches.
int browseCoverSize(num cardPx) => cardPx * 2 <= 300 ? 300 : 600;

/// Session-scoped in-memory LRU cache of browse thumbnail images.
///
/// Interactive cover fetches are not blocked by metered-data settings; only an
/// offline connection skips the request.
final class BrowseCoverCache {
  BrowseCoverCache({
    this.capacity = defaultCapacity,
    this._now = DateTime.now,
  }) {
    if (capacity < 1) {
      throw ArgumentError.value(capacity, 'capacity', 'must be >= 1');
    }
  }

  static const int defaultCapacity = 200;

  /// Covers asked by file locator that are out at the same time.
  static const int maxFileFetches = 4;

  /// The pause after a limit that states no time.
  static const Duration defaultPause = Duration(minutes: 1);

  final int capacity;
  final DateTime Function() _now;
  var _fileFetches = 0;
  final _waiting = Queue<Completer<void>>();
  final _pausedUntil = <String, DateTime>{};
  final _images = <(String, String, int), Uint8List>{};
  final _noCover = <(String, String)>{};
  final _localMiss = <(String, Object)>{};

  /// Number of cached thumbnail images currently held in memory.
  int get length => _images.length;

  /// True when `(uid, coverRef)` is remembered as having no cover in this
  /// session.
  bool hasNoCover(String uid, String coverRef) =>
      _noCover.contains((uid, coverRef));

  /// True when `(uid, missKey)` is remembered as having no local library
  /// artwork in this session.
  bool hasLocalMiss(String uid, Object missKey) =>
      _localMiss.contains((uid, missKey));

  /// Returns cached image bytes for `(uid, coverRef, size)` without issuing a
  /// request, promoting a hit to most-recently-used.
  Uint8List? get(String uid, String coverRef, int size) {
    final key = (uid, coverRef, size);
    final cached = _images.remove(key);
    if (cached != null) {
      _images[key] = cached;
    }
    return cached;
  }

  /// Stores [bytes] for `(uid, coverRef, size)`, evicting the least-recently-
  /// used image when over [capacity].
  void put(String uid, String coverRef, int size, Uint8List bytes) {
    final key = (uid, coverRef, size);
    _images.remove(key);
    _images[key] = bytes;
    while (_images.length > capacity) {
      _images.remove(_images.keys.first);
    }
  }

  /// Remembers `(uid, coverRef)` as having no cover for the rest of the
  /// session.
  void markNoCover(String uid, String coverRef) {
    _noCover.add((uid, coverRef));
  }

  /// Remembers `(uid, missKey)` as having missed local library artwork lookup
  /// for the rest of the session.
  void markLocalMiss(String uid, Object missKey) {
    _localMiss.add((uid, missKey));
  }

  /// Resolves a browse thumbnail for [uid] through [runner].
  ///
  /// Checks the in-memory image cache first (and short-circuits pre-marked
  /// no-cover references when no explicit [localMissKey] is provided), then
  /// consults optional account-scoped local library artwork. Session local
  /// misses are remembered per `(uid, localMissKey ?? coverRef)` only when
  /// [coverRef] is non-blank so local-only reads stay retryable if artwork
  /// arrives later, while unseen explicit [localMissKey] inputs can still
  /// resolve locally after a remote no-cover marker. Finally falls back to a
  /// remote fetch through [runner] when [coverRef] is non-blank and not marked
  /// no-cover (10-second deadline, `needsLogin`, 401 reporting, offline
  /// short-circuit, cancellation and generation checks).
  Future<Uint8List?> fetchWithRunner({
    required String uid,
    required String? coverRef,
    required num cardPx,
    required AccountBrowseRunner runner,
    required FutureOr<LibraryCloudBrowse?> Function(
      String uid,
      CancelToken cancel,
    )
    browseFor,
    required CancelToken cancel,
    FutureOr<Uint8List?> Function()? loadLocal,
    Object? localMissKey,
    Future<Result<Uint8List?, SourceError>> Function(CancelToken cancel)?
    fetchFile,
  }) async {
    if (cancel.isCancelled) return null;
    final gen = runner.activeGenerationFor(uid);
    if (gen == null) return null;
    if (runner.isNeedsLogin(uid)) return null;

    final hasCoverRef = coverRef != null && coverRef.trim().isNotEmpty;
    final size = browseCoverSize(cardPx);
    final noCover = hasCoverRef && hasNoCover(uid, coverRef);

    if (hasCoverRef) {
      final cached = get(uid, coverRef, size);
      if (cached != null) return cached;
      if (noCover && localMissKey == null) return null;
    }

    final Object? effectiveLocalMissKey = hasCoverRef
        ? (localMissKey ?? coverRef)
        : null;
    if (loadLocal != null &&
        (effectiveLocalMissKey == null ||
            !hasLocalMiss(uid, effectiveLocalMissKey))) {
      try {
        final localBytes = await loadLocal();
        if (cancel.isCancelled || !runner.isActive(uid, gen)) return null;
        if (localBytes != null && localBytes.isNotEmpty) {
          if (hasCoverRef) {
            put(uid, coverRef, size, localBytes);
          }
          return localBytes;
        }
        if (effectiveLocalMissKey != null) {
          markLocalMiss(uid, effectiveLocalMissKey);
        }
      } on Exception catch (e) {
        _log.fine('local browse cover fallback failed (${e.runtimeType})');
        if (cancel.isCancelled || !runner.isActive(uid, gen)) return null;
      }
    }

    if (!hasCoverRef || noCover || hasNoCover(uid, coverRef)) return null;

    // Waits before the runner, so its deadline does not count the queue.
    if (fetchFile != null) {
      await _fileTurn();
      final paused = _pausedUntil[uid];
      if (cancel.isCancelled ||
          !runner.isActive(uid, gen) ||
          (paused != null && _now().isBefore(paused))) {
        _fileDone();
        return null;
      }
    }

    var sent = false;
    final BrowseResult<Uint8List?> result;
    try {
      result = await runner.run<Uint8List?>(
        uid,
        (token) async {
          if (fetchFile != null) {
            final blocked = runner.checkBeforeDispatch(uid, gen, token);
            if (blocked != null) return Err(blocked);
            sent = true;
            return _sendFile(
              uid,
              coverRef,
              size,
              () => runner.isActive(uid, gen),
              fetchFile,
            );
          }
          final browse = await browseFor(uid, token);
          final blocked = runner.checkBeforeDispatch(uid, gen, token);
          if (blocked != null) return Err(blocked);
          if (browse == null) {
            return const Err(SourceError(SourceErrorKind.notThisProtocol));
          }
          return browse.cover(coverRef, size: size, cancel: token);
        },
        cancel: cancel,
        expectedGeneration: gen,
      );
    } on Exception catch (e) {
      _log.fine('remote browse cover fetch failed (${e.runtimeType})');
      return null;
    } finally {
      // A request that went out gives its place back itself.
      if (fetchFile != null && !sent) _fileDone();
    }

    if (cancel.isCancelled || !runner.isActive(uid, gen)) return null;

    switch (result) {
      case BrowseItems(:final value):
        return _commitResult(uid, coverRef, size, value);
      case BrowseOffline<Uint8List?>() || BrowseFailure<Uint8List?>():
        return null;
    }
  }

  /// Runs [fetchFile] to its end on its own token, whether or not the row
  /// still waits: the request is out until then, and only then is a limit known.
  Future<Result<Uint8List?, SourceError>> _sendFile(
    String uid,
    String coverRef,
    int size,
    bool Function() active,
    Future<Result<Uint8List?, SourceError>> Function(CancelToken cancel)
    fetchFile,
  ) async {
    try {
      Result<Uint8List?, SourceError> answer;
      try {
        answer = await fetchFile(CancelToken());
      } on SourceError catch (error) {
        answer = Err(error);
      }
      switch (answer) {
        case Ok(:final value):
          if (active()) _commitResult(uid, coverRef, size, value);
        case Err(:final error):
          // A limit holds for the other rows too; a gone file stays gone.
          if (error.kind == SourceErrorKind.rateLimited) {
            _pausedUntil[uid] = _now().add(error.retryAfter ?? defaultPause);
          } else if (error.kind == SourceErrorKind.notFound && active()) {
            markNoCover(uid, coverRef);
          }
      }
      return answer;
    } finally {
      _fileDone();
    }
  }

  Future<void> _fileTurn() async {
    while (_fileFetches >= maxFileFetches) {
      final free = Completer<void>();
      _waiting.add(free);
      await free.future;
    }
    _fileFetches++;
  }

  void _fileDone() {
    _fileFetches--;
    if (_waiting.isNotEmpty) _waiting.removeFirst().complete();
  }

  Uint8List? _commitResult(
    String uid,
    String coverRef,
    int size,
    Uint8List? value,
  ) {
    if (value == null || value.isEmpty || _looksNonImage(value)) {
      markNoCover(uid, coverRef);
      return null;
    }
    put(uid, coverRef, size, value);
    return value;
  }

  /// Drops cached images, no-cover markers and local-miss markers for [uid].
  void invalidateAccount(String uid) {
    _pausedUntil.remove(uid);
    _images.removeWhere((key, _) => key.$1 == uid);
    _noCover.removeWhere((key) => key.$1 == uid);
    _localMiss.removeWhere((key) => key.$1 == uid);
  }

  /// Drops cached images, no-cover markers and local-miss markers for accounts
  /// not in [liveUids].
  void retainAccounts(Set<String> liveUids) {
    _pausedUntil.removeWhere((uid, _) => !liveUids.contains(uid));
    _images.removeWhere((key, _) => !liveUids.contains(key.$1));
    _noCover.removeWhere((key) => !liveUids.contains(key.$1));
    _localMiss.removeWhere((key) => !liveUids.contains(key.$1));
  }

  /// Clears all cached images, no-cover markers and local-miss markers.
  void clear() {
    _pausedUntil.clear();
    _images.clear();
    _noCover.clear();
    _localMiss.clear();
  }
}

bool _looksNonImage(Uint8List bytes) {
  for (final byte in bytes) {
    if (byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0D) {
      continue;
    }
    // `<` (XML/HTML) or `{` (JSON)
    return byte == 0x3C || byte == 0x7B;
  }
  return true;
}
