import 'dart:async';
import 'dart:io';

/// Resolves a host name to its addresses. Tests replace it.
typedef HostResolver = Future<List<InternetAddress>> Function(String host);

/// Thrown by a [SocketDialer] for an address it will not dial: the next one is
/// tried and nothing is recorded.
class SkippedAddress implements Exception {
  const SkippedAddress();
}

/// Opens a connection to one already checked [address]. Tests replace it.
typedef SocketDialer = Future<ConnectionTask<Socket>> Function(
  InternetAddress address,
  int port,
);

/// Looks at everything [url] resolved to and throws to refuse the connection.
typedef PinnedCheck = void Function(Uri url, List<InternetAddress> addresses);

/// The lookup, a dial or the TLS handshake ran past the connect limit. Not a
/// `TimeoutException`: `HttpClient` takes that for its own `connectionTimeout`
/// (which is not set here) and turns it into an assertion failure.
class ConnectTimeout implements Exception {
  const ConnectTimeout();

  @override
  String toString() => 'ConnectTimeout';
}

/// The network cannot be reached at all: the name lookup failed, or every
/// address answered "no route" / "network down" (see [isNoRouteError]). A
/// [SocketException] like the one it wraps, so every caller that does not
/// know it sees what it saw before.
class NetworkUnreachable extends SocketException {
  NetworkUnreachable(SocketException from)
    : super(
        from.message,
        osError: from.osError,
        address: from.address,
        port: from.port,
      );
}

/// errno of a connect that has no route: network down, network unreachable,
/// host unreachable (Linux and Android: 100, 101, 113; iOS and macOS: 50, 51,
/// 65).
bool isNoRouteError(SocketException e) {
  final code = e.osError?.errorCode;
  if (code == null) return false;
  return (Platform.isIOS || Platform.isMacOS)
      ? const {50, 51, 65}.contains(code)
      : const {100, 101, 113}.contains(code);
}

Future<List<InternetAddress>> systemHostResolver(String host) =>
    InternetAddress.lookup(host);

Future<ConnectionTask<Socket>> systemSocketDialer(
  InternetAddress address,
  int port,
) => Socket.startConnect(address, port);

/// Minimum slice for one TCP dial: covers one lost SYN (retransmitted after
/// 1 s) while leaving budget for later addresses.
const _minDialSlice = Duration(seconds: 3);

/// Cap for one TLS handshake when another address remains: covers a lost
/// handshake packet (1 s TCP retransmit) without exhausting the whole budget.
const _maxTlsSlice = Duration(seconds: 4);

Duration _minDuration(Duration a, Duration b) => a < b ? a : b;
Duration _maxDuration(Duration a, Duration b) => a > b ? a : b;

/// Interleaves IPv4 and non-IPv4 addresses, IPv4 first (`v4, v6, v4, v6, ...`),
/// preserving relative order within each family.
List<InternetAddress> _interleaveAddresses(List<InternetAddress> addresses) {
  final v4 = <InternetAddress>[];
  final other = <InternetAddress>[];
  for (final a in addresses) {
    (a.type == InternetAddressType.IPv4 ? v4 : other).add(a);
  }
  final count = v4.length > other.length ? v4.length : other.length;
  return [
    for (var i = 0; i < count; i++) ...[
      if (i < v4.length) v4[i],
      if (i < other.length) other[i],
    ],
  ];
}

/// A connection factory for `HttpClient` that closes the DNS rebinding gap:
/// the name is resolved exactly once, [check] sees every address of that one
/// answer, and the connection goes to those addresses and to nothing a later
/// lookup could return.
///
/// * An IP literal in the URL is checked without a lookup.
/// * For `https` the TLS handshake runs on the connected socket with the
///   original host name, so SNI and the certificate check use the name and not
///   the address. No bad-certificate callback is ever set: an untrusted
///   certificate fails the connection; [context] only adds trust anchors.
/// * Addresses are tried IPv4 first, interleaved by family (`v4, v6, ...`),
///   one after the other. The whole connect (dials and handshake) is bounded
///   by [connectTimeout] together with the lookup. Each TCP dial (dialer call
///   and socket connect together) gets at least `min(remaining, 3 s, 30 % of
///   the connect budget)` (so a lost SYN, retransmitted after 1 s, can still
///   connect even when many addresses were returned, while small budgets still
///   share across addresses), or the equal share of what is left when that is
///   larger. Each TLS handshake is capped at `min(remaining, 4 s)` while
///   another address remains, so a stalled handshake moves on to the next
///   address instead of exhausting the budget. A cancelled connection stops
///   dialing and destroys open sockets it still owns.
/// * The client never uses a proxy (`findProxy` is DIRECT), because the
///   destination must be checked here, not by a proxy. If a proxy is asked
///   for anyway the connection is refused rather than sent unchecked.
Future<ConnectionTask<Socket>> Function(Uri, String?, int?)
pinnedConnectionFactory({
  required PinnedCheck check,
  HostResolver resolver = systemHostResolver,
  SocketDialer dialer = systemSocketDialer,
  SecurityContext? context,
  Duration connectTimeout = const Duration(seconds: 10),
}) {
  return (url, proxyHost, proxyPort) async {
    if (proxyHost != null || proxyPort != null) {
      throw const SocketException('Proxies are not used');
    }
    // One budget for lookup, dials and handshake.
    final clock = Stopwatch()..start();
    final addresses = await _resolveOnce(url.host, resolver, connectTimeout);
    check(url, addresses);
    final attempt = _PinnedAttempt(
      host: url.host,
      port: url.port,
      secure: url.scheme == 'https',
      addresses: addresses,
      dialer: dialer,
      context: context,
      budget: connectTimeout - clock.elapsed,
    );
    return ConnectionTask.fromSocket(attempt.connect(), attempt.cancel);
  };
}

Future<List<InternetAddress>> _resolveOnce(
  String host,
  HostResolver resolver,
  Duration timeout,
) async {
  final literal = InternetAddress.tryParse(host);
  if (literal != null) return [literal];
  final List<InternetAddress> found;
  try {
    found = await resolver(host).timeout(timeout);
  } on TimeoutException {
    throw const ConnectTimeout();
  } on SocketException catch (e) {
    // The name could not be resolved: no network, or a dead name. Both are
    // "cannot reach" here; where the lookup happens is the only reliable
    // sign (the errno of a failed lookup differs per platform).
    throw NetworkUnreachable(e);
  }
  if (found.isEmpty) {
    throw NetworkUnreachable(
      const SocketException('Host lookup found nothing'),
    );
  }
  return found;
}

/// One connection attempt over the checked addresses, IPv4 first and
/// interleaved by family; [cancel] stops it.
class _PinnedAttempt {
  _PinnedAttempt({
    required this.host,
    required this.port,
    required this.secure,
    required List<InternetAddress> addresses,
    required this.dialer,
    required this.context,
    required this.budget,
  }) : addresses = _interleaveAddresses(addresses);

  final String host;
  final int port;
  final bool secure;
  final List<InternetAddress> addresses;
  final SocketDialer dialer;
  final SecurityContext? context;
  final Duration budget;

  bool _cancelled = false;
  final _cancelSignal = Completer<void>();
  ConnectionTask<Socket>? _dialing;
  Socket? _open;

  void _discardTask(ConnectionTask<Socket> task) {
    task.cancel();
    unawaited(task.socket.then((s) => s.destroy(), onError: (_) {}));
  }

  /// Awaits [future] bounded by [timeout] and [_cancelSignal], returning `null`
  /// on cancel and throwing [ConnectTimeout] on expiry.
  Future<T?> _awaitWithLimit<T>(
    Future<T> future,
    Duration timeout, {
    required void Function() onAbort,
  }) {
    if (_cancelled) {
      onAbort();
      return Future<T?>.value(null);
    }
    final done = Completer<T?>();
    void abort([Object? error]) {
      if (done.isCompleted) return;
      onAbort();
      error == null ? done.complete(null) : done.completeError(error);
    }

    final timer = Timer(timeout, () => abort(const ConnectTimeout()));
    unawaited(
      _cancelSignal.future.then((_) {
        timer.cancel();
        abort();
      }),
    );
    future.then(
      (v) {
        timer.cancel();
        if (!done.isCompleted) done.complete(v);
      },
      onError: (Object e, StackTrace st) {
        timer.cancel();
        if (!done.isCompleted) done.completeError(e, st);
      },
    );
    return done.future;
  }

  Future<Socket> connect() async {
    final clock = Stopwatch()..start();
    Object? last;
    // The first error that is not "no route" (a timeout, a refusal): an IPv4
    // timeout followed by an IPv6 no route stays a timeout.
    Object? firstOther;
    var noRoute = 0;
    void note(Object e) {
      last = e;
      if (e is SocketException && isNoRouteError(e)) {
        noRoute++;
      } else {
        firstOther ??= e;
      }
    }

    // Cap the 3 s dial floor at 30 % of the budget so small budgets share.
    final budgetFloor = budget <= Duration.zero
        ? Duration.zero
        : _minDuration(_minDialSlice, (budget * 3) ~/ 10);

    for (var i = 0; i < addresses.length; i++) {
      if (_cancelled) break;
      final remaining = budget - clock.elapsed;
      if (remaining <= Duration.zero) {
        // The lookup (or earlier dials) used the whole budget.
        if (!_cancelled) note(const ConnectTimeout());
        break;
      }
      // At least min(remaining, 3 s, 30 % of budget) to survive a 1 s SYN
      // retransmit while letting small budgets share, or the equal share when
      // it is larger.
      final evenShare = remaining ~/ (addresses.length - i);
      final dialSlice = _maxDuration(
        evenShare,
        _minDuration(remaining, budgetFloor),
      );
      final dialDeadline = clock.elapsed + dialSlice;
      try {
        final taskFuture = dialer(addresses[i], port);
        final task = await _awaitWithLimit<ConnectionTask<Socket>>(
          taskFuture,
          dialSlice,
          onAbort: () =>
              unawaited(taskFuture.then(_discardTask, onError: (_) {})),
        );
        if (task == null || _cancelled) {
          if (task != null) _discardTask(task);
          break;
        }
        _dialing = task;
        final Socket? dialed;
        try {
          final socketSlice = dialDeadline - clock.elapsed;
          if (socketSlice <= Duration.zero) {
            _discardTask(task);
            throw const ConnectTimeout();
          }
          dialed = await _awaitWithLimit<Socket>(
            task.socket,
            socketSlice,
            onAbort: () => _discardTask(task),
          );
        } finally {
          if (identical(_dialing, task)) _dialing = null;
        }
        if (dialed == null || _cancelled) {
          dialed?.destroy();
          break;
        }
        final plain = dialed;
        _open = plain;
        if (!secure) return plain;
        final tlsRemaining = budget - clock.elapsed;
        if (tlsRemaining <= Duration.zero) {
          plain.destroy();
          _open = null;
          throw const ConnectTimeout();
        }
        final hasMore = i + 1 < addresses.length;
        final tlsSlice = hasMore
            ? _minDuration(tlsRemaining, _maxTlsSlice)
            : tlsRemaining;
        // shortcut: after SecureSocket.secure the plain socket is detached and
        // cannot be closed; a stalled handshake keeps its connection until the
        // peer closes it or TCP gives up, and a cancel waits for the TLS slice.
        // Upgrade: own a RawSocket + RawSecureSocket if leaks show up.
        final upgrading = SecureSocket.secure(
          plain,
          host: host,
          context: context,
        );
        final tls = await upgrading.timeout(
          tlsSlice,
          onTimeout: () {
            _open = null;
            unawaited(upgrading.then((s) => s.destroy(), onError: (_) {}));
            throw const ConnectTimeout();
          },
        );
        _open = tls;
        if (_cancelled) {
          tls.destroy();
          break;
        }
        return tls;
      } on SkippedAddress {
        // Not an attempt: it must not colour the error of the others.
        continue;
      } on SocketException catch (e) {
        note(e);
      } on ConnectTimeout catch (e) {
        note(e);
      } on Object {
        // Destroying the socket of a cancelled attempt fails its handshake;
        // that is the cancellation, not an error to report. Any other error
        // (a TLS handshake failure, a certificate or host name mismatch) is
        // rethrown without trying the next address: another address of the
        // same name would present the same certificate, and falling through
        // would only repeat the failure and hide the cause.
        if (_cancelled) break;
        rethrow;
      }
    }
    // A dial that only timed out stays a ConnectTimeout so the caller can
    // tell "too slow" from "refused".
    final other = firstOther;
    if (noRoute > 0 && other != null) throw other;
    final end = last;
    if (end is SocketException && noRoute > 0) throw NetworkUnreachable(end);
    throw end ?? const SocketException('Connection cancelled');
  }

  void cancel() {
    _cancelled = true;
    if (!_cancelSignal.isCompleted) _cancelSignal.complete();
    _dialing?.cancel();
    _open?.destroy();
  }
}
