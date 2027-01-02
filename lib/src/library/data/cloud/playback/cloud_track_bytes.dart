import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Variable;
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:logging/logging.dart';

import '../../../../database/database.dart';
import '../../../../playback/data/stream_proxy/media_sniff.dart';
import '../../../../playback/data/stream_proxy/proxy_limits.dart';
import '../../../../playback/domain/track_bytes.dart';
import 'cloud_account_sessions.dart';
import 'cloud_upstream_opener.dart' show parseContentRange;

final _log = Logger('cloud.track_bytes');

const _unsupported = TrackBytesRefused(TrackBytesFailure.unsupported);
const _unreachable = TrackBytesRefused(TrackBytesFailure.unreachable);
const _notAudio = TrackBytesRefused(TrackBytesFailure.notAudio);

/// [TrackBytes] for cloud accounts, on the scan queue of each host: it never
/// takes a playback slot and it waits out a host's backoff. A refused login is
/// answered here and never changes the state of the account.
class CloudTrackBytes implements TrackBytes {
  CloudTrackBytes({
    required this.db,
    required this.sessions,
    required this.usable,
    this.isOffline,
    this.limits = const ProxyLimits(),
  });

  final AppDatabase db;
  final CloudAccountSessions sessions;

  /// Whether this build can use a source of this kind.
  final bool Function(String kind) usable;
  final bool Function()? isOffline;
  final ProxyLimits limits;

  @override
  Future<Set<int>> supported(List<int> trackIds) async {
    if (trackIds.isEmpty) return const {};
    final rows = await db
        .customSelect(
          'SELECT t.id, s.kind FROM tracks t '
          'JOIN sources s ON s.id = t.source_id '
          'WHERE t.id IN (SELECT value FROM json_each(?)) '
          'AND s.deleted_at IS NULL',
          variables: [Variable.withString(jsonEncode(trackIds))],
        )
        .get();
    return {
      for (final row in rows)
        if (usable(row.read<String>('kind'))) row.read<int>('id'),
    };
  }

  @override
  Future<TrackBytesResult> open(
    int trackId, {
    required int start,
    required CancelToken cancel,
  }) async {
    final track = await db
        .customSelect(
          'SELECT t.locator, t.size_bytes, t.status, t.scan_error, '
          's.uid, s.kind FROM tracks t JOIN sources s ON s.id = t.source_id '
          'WHERE t.id = ? AND s.deleted_at IS NULL',
          variables: [Variable.withInt(trackId)],
        )
        .getSingleOrNull();
    if (track == null || !usable(track.read<String>('kind'))) {
      return _unsupported;
    }
    final status = track.read<String>('status');
    final removed = track.readNullable<String>('scan_error') == 'cloud_gone';
    // Left out of the library by the user; the file is still on the server.
    if (!removed && status == TrackStatus.hidden) return _unsupported;
    if (removed ||
        (status != TrackStatus.present && status != TrackStatus.remote)) {
      return const TrackBytesRefused(TrackBytesFailure.gone);
    }

    // Before the account list is read, every account looks absent.
    if (!await _sessionsReady(cancel) || cancel.isCancelled) {
      return _unreachable;
    }
    final uid = track.read<String>('uid');
    final StorageProvider provider;
    switch (sessions.providerFor(uid)) {
      case Ok(:final value):
        provider = value;
      case Err(:final error):
        return switch (error) {
          CloudProviderFailure.needsLogin => const TrackBytesRefused(
            TrackBytesFailure.needsLogin,
          ),
          CloudProviderFailure.removed ||
          CloudProviderFailure.notRegistered => _unsupported,
          CloudProviderFailure.notReady ||
          CloudProviderFailure.misconfigured ||
          CloudProviderFailure.failed => _unreachable,
        };
    }

    // Borrowed from before the request until the body is closed.
    void Function()? end;
    final SourceStreamResponse response;
    try {
      end = sessions.borrow(provider);
      if (provider case final KeepPolicyProvider policy) {
        final kept = await _refusedToKeep(
          policy,
          track.read<String>('locator'),
          cancel,
          end,
        );
        if (kept != null) return kept;
      }
      final result = await provider.openRange(
        track.read<String>('locator'),
        start: start,
        priority: SourcePriority.scan,
        cancel: cancel,
      );
      switch (result) {
        case Err(:final error):
          end();
          return _refusal(error, start: start, isOffline: isOffline);
        case Ok(:final value):
          response = value;
      }
    } on SourceError catch (e) {
      end?.call();
      return _refusal(e, start: start, isOffline: isOffline);
    } on Object catch (e) {
      end?.call();
      _log.warning('open threw (${e.runtimeType})');
      return _unreachable;
    }
    return acceptTrackBody(
      response,
      start: start,
      knownSize: track.readNullable<int>('size_bytes'),
      cancel: cancel,
      end: end,
      limits: limits,
      isOffline: isOffline,
    );
  }

  /// Null when the source lets [locator] be kept. Neither a silent source nor
  /// one that ignores [cancel] holds the caller. A refusal gives the borrowed
  /// connection back with [end], once the question itself has ended.
  Future<TrackBytesRefused?> _refusedToKeep(
    KeepPolicyProvider policy,
    String locator,
    CancelToken cancel,
    void Function() end,
  ) async {
    final stop = CancelToken();
    final cancelled = Completer<Result<bool, SourceError>>();
    final unlisten = cancel.listen(() {
      stop.cancel();
      if (!cancelled.isCompleted) {
        cancelled.complete(const Err(SourceError(SourceErrorKind.cancelled)));
      }
    });
    // A call that was given up may still be using the connection.
    var over = false;
    final asked = Future.sync(() => policy.mayKeep(locator, cancel: stop))
        .whenComplete(() => over = true);
    var mayRead = false;
    try {
      final answer = await Future.any([asked, cancelled.future])
          .timeout(limits.openDeadline);
      switch (answer) {
        case Ok(:final value):
          mayRead = value;
          return value
              ? null
              : const TrackBytesRefused(
                  TrackBytesFailure.denied,
                  keepForbidden: true,
                );
        case Err(:final error):
          return _askFailed(error);
      }
    } on SourceError catch (e) {
      return _askFailed(e);
    } on TimeoutException {
      stop.cancel();
      return _unreachable;
    } on Object catch (e) {
      // Caught here, so the connection is given back once.
      _log.warning('keep policy threw (${e.runtimeType})');
      return _unreachable;
    } finally {
      unlisten();
      if (!mayRead) {
        if (over) {
          end();
        } else {
          asked.whenComplete(end).ignore();
        }
      }
    }
  }

  /// A question that failed says nothing about the song, so only what the user
  /// or a later try can clear is passed on.
  TrackBytesRefused _askFailed(SourceError error) {
    final refused = _refusal(error, start: 0, isOffline: isOffline);
    return switch (refused.kind) {
      TrackBytesFailure.needsLogin ||
      TrackBytesFailure.busy ||
      TrackBytesFailure.offline => refused,
      _ => _unreachable,
    };
  }

  Future<bool> _sessionsReady(CancelToken cancel) async {
    if (sessions.isReady) return true;
    final done = Completer<bool>();
    void finish(bool ready) {
      if (!done.isCompleted) done.complete(ready);
    }

    final timer = Timer(limits.readyWait, () => finish(false));
    final unlisten = cancel.listen(() => finish(false));
    unawaited(sessions.ready.then((_) => finish(true)));
    try {
      return await done.future;
    } finally {
      timer.cancel();
      unlisten();
    }
  }
}

/// Turns the answer of a ranged request from byte [start] into a [TrackBody]
/// or a refusal: the checks every source of track bytes shares. [end] gives
/// the connection back and is called once the body is closed, unheard for
/// [ProxyLimits.openDeadline], or refused. [knownSize] fills the size when the
/// answer has none.
Future<TrackBytesResult> acceptTrackBody(
  SourceStreamResponse response, {
  required int start,
  required int? knownSize,
  required CancelToken cancel,
  required void Function() end,
  ProxyLimits limits = const ProxyLimits(),
  bool Function()? isOffline,
}) async {
  final body = _Body(response, end);
  TrackBytesResult refuse(TrackBytesResult why) {
    body.close();
    return why;
  }

  if (cancel.isCancelled) return refuse(_unreachable);
  final headers = response.headers;
  final encoding = headers['content-encoding']?.trim().toLowerCase() ?? '';
  if (encoding.isNotEmpty && encoding != 'identity') return refuse(_notAudio);

  final int offset;
  int? total;
  switch (response.status) {
    case 206:
      final range = parseContentRange(headers['content-range']);
      if (range == null || range.start != start) return refuse(_unreachable);
      offset = start;
      total = range.total;
    case 200:
      offset = 0;
      total = int.tryParse(headers['content-length']?.trim() ?? '');
    default:
      return refuse(
        _refusal(
          SourceError.fromStatus(response.status),
          start: start,
          isOffline: isOffline,
        ),
      );
  }
  // The size of this answer, which may end the sniff; the library's size
  // may be stale, so it only fills the result.
  final answered = total;
  total ??= knownSize;

  String? format;
  if (offset == 0) {
    final unlisten = cancel.listen(body.close);
    try {
      format = await body
          .sniff(answered, limits)
          .timeout(limits.openDeadline);
    } on Object catch (e) {
      _log.fine('head read failed (${e.runtimeType})');
      return refuse(_unreachable);
    } finally {
      unlisten();
    }
    if (cancel.isCancelled) return refuse(_unreachable);
    if (format == null) return refuse(_notAudio);
  }

  body.endIfUnheard(limits.openDeadline);
  final etag = headers['etag']?.trim();
  return TrackBody(
    bytes: body.stream,
    offset: offset,
    close: body.close,
    totalBytes: total,
    validator: etag == null || etag.isEmpty ? null : etag,
    format: format,
  );
}

TrackBytesRefused _refusal(
  SourceError error, {
  required int start,
  bool Function()? isOffline,
}) {
  final status = error.statusCode ?? 0;
  if (status == 416) {
    // Nothing is readable even from byte 0: the file is empty.
    return start == 0
        ? _notAudio
        : const TrackBytesRefused(TrackBytesFailure.pastEnd);
  }
  return switch (error.kind) {
    // 403 and Subsonic's code 50 are about this file; anything else refused
    // is about the login.
    SourceErrorKind.authFailed when status == 403 || status == 50 =>
      const TrackBytesRefused(TrackBytesFailure.denied),
    SourceErrorKind.authFailed || SourceErrorKind.authUnsupported =>
      const TrackBytesRefused(TrackBytesFailure.needsLogin),
    SourceErrorKind.notFound => const TrackBytesRefused(
      TrackBytesFailure.gone,
    ),
    SourceErrorKind.rateLimited => TrackBytesRefused(
      TrackBytesFailure.busy,
      retryAfter: error.retryAfter,
    ),
    SourceErrorKind.offline => const TrackBytesRefused(
      TrackBytesFailure.offline,
    ),
    _ when isOffline?.call() ?? false => const TrackBytesRefused(
      TrackBytesFailure.offline,
    ),
    // A number with this kind is of the connection or the account.
    SourceErrorKind.unreachable => _unreachable,
    // Any other 4xx is about this one request, so it must not read as a
    // server that does not answer.
    _ when status == 410 => const TrackBytesRefused(TrackBytesFailure.gone),
    _ when status >= 400 && status < 500 && status != 408 =>
      const TrackBytesRefused(TrackBytesFailure.denied),
    _ => _unreachable,
  };
}

/// The response body as a single subscription stream that can be read ahead
/// for sniffing. Closing gives the connection up at once, also while the
/// server is silent: cancelling a subscription alone does not reach a body
/// that an `async*` function is waiting on.
class _Body {
  _Body(this._response, this._end);

  final SourceStreamResponse _response;

  /// Returns the borrowed provider.
  final void Function() _end;
  Timer? _unheard;
  late final _controller = StreamController<List<int>>(
    onListen: () {
      _unheard?.cancel();
      _forward();
    },
    onPause: () => _sub?.pause(),
    onResume: () => _sub?.resume(),
    onCancel: close,
  );
  StreamSubscription<List<int>>? _sub;
  final _head = BytesBuilder();
  Completer<String?>? _sniffing;
  void Function(bool done)? _decide;
  var _ended = false;
  var _closed = false;

  Stream<List<int>> get stream => _controller.stream;

  /// The accepted audio format of the first bytes, or null. The bytes read
  /// stay at the front of [stream].
  Future<String?> sniff(int? total, ProxyLimits limits) {
    final sniffing = _sniffing = Completer<String?>();
    var wanted = 1;
    final scan = PlaylistScan();
    _decide = (done) {
      if (!done && _head.length < wanted) return;
      final head = _head.toBytes();
      final result = sniffMedia(
        head,
        total: done ? head.length : total ?? 1 << 52,
        limits: limits,
        allowed: cloudSniffFormats,
        scan: scan,
      );
      final String? format;
      if (result is SniffNeedMore &&
          !done &&
          head.length <= limits.maxTagBytes + 2 * limits.markerScan) {
        wanted = result.atLeast;
        return;
      } else {
        format = result is SniffFormat ? result.format : null;
      }
      _decide = null;
      _sub?.pause();
      sniffing.complete(format);
    };
    _listen();
    return sniffing.future;
  }

  void _listen() {
    _sub = _response.body.listen(
      (chunk) {
        final decide = _decide;
        if (decide == null) {
          _controller.add(chunk);
        } else {
          _head.add(chunk);
          decide(false);
        }
      },
      onError: (Object e, StackTrace s) {
        final sniffing = _sniffing;
        if (sniffing != null && !sniffing.isCompleted) {
          sniffing.completeError(e, s);
        } else {
          _controller.addError(e, s);
        }
        close();
      },
      onDone: () {
        _ended = true;
        final decide = _decide;
        if (decide != null) {
          decide(true);
        } else {
          close();
        }
      },
    );
  }

  void _forward() {
    if (_closed) return;
    if (_head.isNotEmpty) _controller.add(_head.takeBytes());
    if (_ended) {
      close();
    } else if (_sub == null) {
      _listen();
    } else {
      _sub!.resume();
    }
  }

  /// A body nobody listens to nor closes must not keep the provider for ever.
  void endIfUnheard(Duration wait) {
    if (!_closed) _unheard = Timer(wait, _end);
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _unheard?.cancel();
    // An `async*` body throws into the cancel future what the close raised.
    _sub?.cancel().ignore();
    _response.close();
    _end();
    final sniffing = _sniffing;
    if (sniffing != null && !sniffing.isCompleted) sniffing.complete(null);
    unawaited(_controller.close());
  }
}
