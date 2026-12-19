import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:logging/logging.dart';
import 'package:xml/xml.dart';

import '../../../foundation/async/cancel_token.dart';
import '../../../foundation/result.dart';
import '../../domain/cloud/connection_result.dart';
import '../../domain/cloud/source_error.dart';
import '../../domain/net/source_address.dart';
import '../../domain/net/source_http_types.dart';
import '../../domain/net/source_net_error.dart';
import '../../domain/net/source_priority.dart';
import '../net/source_http_client.dart';
import 'subsonic_auth.dart';

typedef SubsonicJson = Map<String, dynamic>;
final _log = Logger('Subsonic');

T _unwrap<T>(Result<T, SourceNetError> result) =>
    result.fold((v) => v, (e) => throw SourceError.fromNetwork(e));

final class _ExtensionsProbe {
  final cancel = CancelToken();
  final done = Completer<void>()..future.ignore();
  int waiters = 0;
}

/// Account-scoped transport. The caller retains ownership of the HTTP client.
final class SubsonicClient {
  SubsonicClient.login(
    this._http,
    this._address,
    this._username,
    String password, {
    this.errorBodyTimeout = const Duration(seconds: 10),
    this.probeRetryCooldown = const Duration(minutes: 1),
    this.probeDeadline = const Duration(seconds: 10),
    DateTime Function()? now,
    Timer Function(Duration, void Function())? timer,
  }) : _credential = SubsonicAuth.token(password),
       _fallback = SubsonicAuth.ldap(password),
       _customClock = now != null,
       _now = now ?? DateTime.now,
       _timer = timer ?? Timer.new,
       _needsNegotiation = false;

  SubsonicClient.restore(
    this._http,
    this._address,
    this._username,
    SubsonicJson config, {
    this.errorBodyTimeout = const Duration(seconds: 10),
    this.probeRetryCooldown = const Duration(minutes: 1),
    this.probeDeadline = const Duration(seconds: 10),
    DateTime Function()? now,
    Timer Function(Duration, void Function())? timer,
  }) : _credential = SubsonicAuth.tryParse(config['auth']),
       _customClock = now != null,
       _now = now ?? DateTime.now,
       _timer = timer ?? Timer.new,
       openSubsonic = config['open_subsonic'] == true,
       formPost = config['form_post'] == true,
       songLyrics = config['song_lyrics'] == true,
       _needsNegotiation =
           !config.containsKey('open_subsonic') &&
           !config.containsKey('form_post') &&
           !config.containsKey('song_lyrics');

  final SourceHttpClient _http;
  final SourceAddress _address;
  final String _username;
  final Duration errorBodyTimeout;
  final Duration probeRetryCooldown;
  final Duration probeDeadline;
  final bool _customClock;
  final DateTime Function() _now;
  final Timer Function(Duration, void Function()) _timer;
  SubsonicAuth? _credential;
  SubsonicAuth get _auth =>
      _credential ?? (throw const SourceError(SourceErrorKind.authFailed));
  SubsonicAuth? _fallback;
  bool openSubsonic = false, formPost = false, songLyrics = false;
  bool _needsNegotiation;
  DateTime? _probeRetryAt;
  _ExtensionsProbe? _probe;

  /// True while OpenSubsonic extensions have not been negotiated yet (for
  /// example during a fallback cooldown after a transient probe failure).
  bool get extensionsPending => _needsNegotiation;

  Map<String, Object> get config => {
    'auth': _auth.toJson(),
    'open_subsonic': openSubsonic,
    'form_post': formPost,
    'song_lyrics': songLyrics,
  };

  Future<ConnectionResult> connect(CancelToken cancel) async {
    SubsonicJson ping;
    try {
      ping = await api('ping', cancel: cancel);
    } on SourceError catch (e) {
      final fallback = _fallback;
      if (e.statusCode != 41 || fallback == null) {
        rethrow;
      }
      _credential = fallback;
      ping = await api('ping', cancel: cancel);
    }
    _fallback = null;
    SubsonicJson extensions = {};
    try {
      extensions = await api('getOpenSubsonicExtensions', cancel: cancel);
    } on SourceError catch (e) {
      // Older servers may return a generic API error or an HTML 404.
      if (!{
        SourceErrorKind.protocol,
        SourceErrorKind.notFound,
        SourceErrorKind.notThisProtocol,
      }.contains(e.kind)) {
        rethrow;
      }
    }
    final names = <String>{};
    if (extensions['openSubsonicExtensions'] case List entries) {
      for (final entry in entries) {
        if (entry case {'name': String name}) names.add(name);
      }
    }
    openSubsonic =
        ping['openSubsonic'] == true ||
        extensions['openSubsonic'] == true ||
        names.isNotEmpty;
    formPost = names.contains('formPost');
    songLyrics = names.contains('songLyrics');
    _needsNegotiation = false;
    _probeRetryAt = null;
    return ConnectionResult(
      auth: _auth.toJson(),
      serverName: ping['type'] is String ? ping['type'] as String : null,
      serverVersion: switch (ping) {
        {'serverVersion': String v} => v,
        {'version': String v} => v,
        _ => null,
      },
    );
  }

  SourceError? _rateLimitError({Duration? maxWait}) {
    final rl = _http.rateLimitOf(_address.uri);
    if (rl == null) return null;
    if (maxWait != null && rl.remaining <= maxWait) return null;
    return SourceError(
      SourceErrorKind.rateLimited,
      statusCode: rl.statusCode,
      retryAfter: rl.remaining,
    );
  }

  /// Lazily probes OpenSubsonic extensions once for restored clients whose
  /// negotiated flags were not persisted across restart.
  ///
  /// The shared probe always runs at [SourcePriority.interactive] with its own
  /// fixed [probeDeadline] so a scan-priority or short-deadline first caller
  /// never stalls or caps other waiters. Uses a private [CancelToken] so one
  /// caller leaving does not abort another waiter; the probe is cancelled only
  /// when every waiter has left. Transient probe failures (including the last
  /// waiter timing out) fall back to safe defaults (GET, legacy lyrics) and
  /// retry after [probeRetryCooldown].
  Future<void> ensureExtensions(CancelToken cancel, {Duration? deadline}) {
    if (!_needsNegotiation) return Future.value();
    final retryAt = _probeRetryAt;
    if (retryAt != null && _now().isBefore(retryAt)) return Future.value();
    if (cancel.isCancelled) {
      return Future.error(const SourceError(SourceErrorKind.cancelled));
    }
    if (deadline != null) {
      if (deadline <= Duration.zero) {
        return Future.error(
          _rateLimitError() ?? const SourceError(SourceErrorKind.timeout),
        );
      }
      final paused = _rateLimitError(maxWait: deadline);
      if (paused != null) return Future.error(paused);
    }
    var probe = _probe;
    if (probe == null || probe.cancel.isCancelled) {
      probe = _ExtensionsProbe();
      _probe = probe;
      final active = probe;
      unawaited(
        _probeExtensions(active.cancel).then(
          (_) {
            if (identical(_probe, active)) _probe = null;
            if (!active.done.isCompleted) active.done.complete();
          },
          onError: (Object e, StackTrace st) {
            if (identical(_probe, active)) _probe = null;
            if (!active.done.isCompleted) active.done.completeError(e, st);
          },
        ),
      );
    }
    final active = probe;
    active.waiters++;
    final waiter = Completer<void>();
    Timer? deadlineTimer;
    void Function()? unlistenPause;
    var left = false;
    void leave({required bool cancelled, required bool timedOut}) {
      if (left) return;
      left = true;
      deadlineTimer?.cancel();
      deadlineTimer = null;
      unlistenPause?.call();
      unlistenPause = null;
      active.waiters--;
      if (cancelled && active.waiters <= 0) {
        if (timedOut && _needsNegotiation) {
          _probeRetryAt = _now().add(probeRetryCooldown);
          _log.fine(
            'extensions probe failed (${SourceErrorKind.timeout.name}), '
            'using defaults',
          );
        }
        active.cancel.cancel();
        if (identical(_probe, active)) _probe = null;
      }
    }

    final unlink = cancel.listen(() {
      leave(cancelled: true, timedOut: false);
      if (!waiter.isCompleted) {
        waiter.completeError(const SourceError(SourceErrorKind.cancelled));
      }
    });
    if (deadline != null) {
      final sw = !_customClock ? (Stopwatch()..start()) : null;
      final startedAt = _customClock ? _now() : null;
      Duration remainingBudget() {
        final elapsed = sw != null ? sw.elapsed : _now().difference(startedAt!);
        if (elapsed <= Duration.zero) return deadline;
        final rem = deadline - elapsed;
        return rem > Duration.zero ? rem : Duration.zero;
      }

      unlistenPause = _http.listenRateLimit(_address.uri, () {
        if (left || waiter.isCompleted) return;
        final paused = _rateLimitError(maxWait: remainingBudget());
        if (paused == null) return;
        unlink();
        leave(cancelled: true, timedOut: false);
        if (!waiter.isCompleted) waiter.completeError(paused);
      });
      deadlineTimer = _timer(deadline, () {
        unlink();
        final paused = _rateLimitError();
        leave(cancelled: true, timedOut: paused == null);
        if (!waiter.isCompleted) {
          waiter.completeError(
            paused ?? const SourceError(SourceErrorKind.timeout),
          );
        }
      });
    }
    active.done.future.then(
      (_) {
        unlink();
        leave(cancelled: false, timedOut: false);
        if (!waiter.isCompleted) waiter.complete();
      },
      onError: (Object e, StackTrace st) {
        unlink();
        leave(cancelled: false, timedOut: false);
        if (!waiter.isCompleted) waiter.completeError(e, st);
      },
    );
    return waiter.future;
  }

  Future<void> _probeExtensions(CancelToken cancel) async {
    SubsonicJson extensions = {};
    try {
      extensions = await api(
        'getOpenSubsonicExtensions',
        cancel: cancel,
        priority: SourcePriority.interactive,
        deadline: probeDeadline,
      );
    } on SourceError catch (e) {
      final unsupported =
          e.kind == SourceErrorKind.notFound ||
          e.kind == SourceErrorKind.notThisProtocol ||
          (e.kind == SourceErrorKind.protocol &&
              (e.statusCode == null || e.statusCode! < 500));
      if (unsupported) {
        _needsNegotiation = false;
        _probeRetryAt = null;
        return;
      }
      if (!cancel.isCancelled || e.kind == SourceErrorKind.rateLimited) {
        _probeRetryAt = _now().add(probeRetryCooldown);
        _log.fine('extensions probe failed (${e.kind.name}), using defaults');
      }
      return;
    }
    final names = <String>{};
    if (extensions['openSubsonicExtensions'] case List entries) {
      for (final entry in entries) {
        if (entry case {'name': String name}) names.add(name);
      }
    }
    openSubsonic = extensions['openSubsonic'] == true || names.isNotEmpty;
    formPost = names.contains('formPost');
    songLyrics = names.contains('songLyrics');
    _needsNegotiation = false;
    _probeRetryAt = null;
  }

  SourceRequest _request(
    String endpoint,
    Map<String, String> args,
    SourcePriority priority, {
    bool binary = false,
    Map<String, String> headers = const {},
  }) {
    final post = formPost && !binary;
    final params = {
      ...args,
      'u': _username,
      ..._auth.parameters,
      'v': '1.16.1',
      'c': 'Hilody',
      'f': 'json',
    };
    return SourceRequest(
      url: _address.uri.replace(
        path: '${_address.path}/rest/$endpoint.view',
        queryParameters: post ? null : params,
      ),
      priority: priority,
      method: post ? 'POST' : 'GET',
      headers: {
        if (post) 'Content-Type': 'application/x-www-form-urlencoded',
        if (!binary) 'Accept-Encoding': 'gzip',
        ...headers,
      },
      body: post ? utf8.encode(Uri(queryParameters: params).query) : null,
    );
  }

  /// Returns the inner response or throws a sanitized SourceError.
  Future<SubsonicJson> api(
    String endpoint, {
    Map<String, String> args = const {},
    required CancelToken cancel,
    SourcePriority priority = SourcePriority.interactive,
    Duration? deadline,
  }) async {
    if (!RegExp(r'^[a-zA-Z][a-zA-Z0-9]*$').hasMatch(endpoint)) {
      throw const SourceError(SourceErrorKind.protocol);
    }
    if (cancel.isCancelled) {
      throw const SourceError(SourceErrorKind.cancelled);
    }
    var remaining = deadline;
    if (remaining != null && remaining <= Duration.zero) {
      throw const SourceError(SourceErrorKind.timeout);
    }
    if (_needsNegotiation &&
        endpoint != 'ping' &&
        endpoint != 'getOpenSubsonicExtensions') {
      final sw = remaining != null && !_customClock
          ? (Stopwatch()..start())
          : null;
      final startedAt = remaining != null && _customClock ? _now() : null;
      await ensureExtensions(cancel, deadline: remaining);
      if (remaining != null) {
        final elapsed = sw != null ? sw.elapsed : _now().difference(startedAt!);
        if (elapsed > Duration.zero) {
          remaining = remaining - elapsed;
        }
        if (remaining <= Duration.zero) {
          throw _rateLimitError() ?? const SourceError(SourceErrorKind.timeout);
        }
      }
    }
    try {
      final r = _unwrap(
        await _http.send(
          _request(endpoint, args, priority),
          cancel: cancel,
          deadline: remaining,
          deadlineIncludesQueue: remaining != null,
        ),
      );
      if (r.status != 200) {
        if (endpoint == 'ping' && r.status == 404) {
          throw const SourceError(
            SourceErrorKind.notThisProtocol,
            statusCode: 404,
          );
        }
        throw SourceError.fromStatus(r.status);
      }
      return decodeResponse(r.body);
    } on SourceError catch (e) {
      _log.fine('$endpoint ${e.kind.name} ${e.statusCode ?? 0}');
      rethrow;
    }
  }
}

SourceError _apiError(int code) => SourceError(switch (code) {
  40 || 50 => SourceErrorKind.authFailed,
  41 => SourceErrorKind.authUnsupported,
  70 => SourceErrorKind.notFound,
  _ => SourceErrorKind.protocol,
}, statusCode: code);

SubsonicJson decodeResponse(Uint8List bytes) {
  try {
    final body = jsonDecode(utf8.decode(bytes));
    if (body case {'subsonic-response': SubsonicJson response}) {
      if (response['status'] == 'ok') return response;
      if (response['error'] case {'code': int code}) {
        throw _apiError(code);
      }
    }
  } on FormatException {
    // A parser exception can contain server-controlled text.
  }
  throw const SourceError(SourceErrorKind.notThisProtocol);
}

extension SubsonicMedia on SubsonicClient {
  Future<SubsonicJson> getSong(
    String id,
    CancelToken cancel, {
    Duration deadline = const Duration(seconds: 10),
  }) async {
    final response = await api(
      'getSong',
      args: {'id': id},
      priority: SourcePriority.scan,
      deadline: deadline,
      cancel: cancel,
    );
    if (response['song'] case SubsonicJson song
        when song['id']?.toString() == id) {
      return song;
    }
    throw const SourceError(SourceErrorKind.protocol);
  }

  Future<Uint8List?> cover(
    String id,
    CancelToken cancel, {
    int? size,
    SourcePriority priority = SourcePriority.scan,
  }) async {
    if (id.isEmpty) {
      return null;
    }
    final r = _unwrap(
      await _http.send(
        _request(
          'getCoverArt',
          {'id': id, if (size != null) 'size': '$size'},
          priority,
          binary: true,
        ),
        cancel: cancel,
        maxBytes: 32 * 1024 * 1024,
      ),
    );
    // Artwork is optional. A Subsonic error envelope means no usable cover,
    // but HTTP failures such as 429 and 5xx must surface so callers can retry.
    if (r.status == 404) {
      return null;
    }
    if (r.status != 200) throw SourceError.fromStatus(r.status);
    final bytes = r.body;
    final first = bytes.skipWhile((v) => v <= 32).firstOrNull;
    if (first == null ||
        first == 123 ||
        first == 60 ||
        !(r.headers['content-type'] ?? '').toLowerCase().startsWith('image/')) {
      return null;
    }
    return bytes;
  }

  Future<SourceStreamResponse> stream(
    String id,
    int start,
    int? end,
    SourcePriority priority,
    CancelToken cancel,
  ) async {
    if (start < 0 || end != null && end < start) {
      throw const SourceError(SourceErrorKind.protocol);
    }
    final r = _unwrap(
      await _http.openRange(
        _request(
          'stream',
          {'id': id, 'format': 'raw', 'estimateContentLength': 'false'},
          priority,
          binary: true,
          headers: {
            'Range': 'bytes=$start-${end ?? ''}',
            'Accept-Encoding': 'identity',
          },
        ),
        cancel: cancel,
      ),
    );
    if (r.status != 200 && r.status != 206) {
      r.close();
      throw SourceError.fromStatus(r.status);
    }
    final type = r.headers['content-type']?.toLowerCase() ?? '';
    final xml = type.contains('xml');
    final structured = xml || type.contains('json');
    if (r.status == 200 && structured) {
      return _throwStreamError(
        r,
        xml: xml,
        cancel: cancel,
        timeout: errorBodyTimeout,
      );
    }
    if (structured || type.startsWith('text/')) {
      r.close();
      throw const SourceError(SourceErrorKind.protocol);
    }
    return r;
  }
}

Future<Never> _throwStreamError(
  SourceStreamResponse response, {
  required bool xml,
  required CancelToken cancel,
  required Duration timeout,
}) async {
  const protocol = SourceError(SourceErrorKind.protocol);
  final bytes = BytesBuilder(copy: false);
  var timedOut = false;
  final unlink = cancel.listen(response.close);
  final timer = Timer(timeout, () {
    timedOut = true;
    response.close();
  });
  try {
    await for (final chunk in response.body) {
      if (bytes.length + chunk.length > 64 * 1024) throw protocol;
      bytes.add(chunk);
    }
    if (cancel.isCancelled) {
      throw const SourceError(SourceErrorKind.cancelled);
    }
    if (timedOut) {
      throw const SourceError(SourceErrorKind.timeout);
    }
    if (xml) {
      final root = XmlDocument.parse(utf8.decode(bytes.takeBytes()))
          .rootElement;
      if (root.name.local == 'subsonic-response' &&
          root.getAttribute('status') == 'failed') {
        final code = root.getElement('error')?.getAttribute('code');
        if (code != null) throw _apiError(int.parse(code));
      }
    } else {
      decodeResponse(bytes.takeBytes());
    }
  } on SourceNetError catch (e) {
    if (timedOut) throw const SourceError(SourceErrorKind.timeout);
    throw SourceError.fromNetwork(e);
  } on SourceError catch (e) {
    if (e.kind != SourceErrorKind.notThisProtocol) rethrow;
  } on XmlException {
    throw protocol;
  } on FormatException {
    throw protocol;
  } finally {
    timer.cancel();
    unlink();
    response.close();
  }
  throw protocol;
}
