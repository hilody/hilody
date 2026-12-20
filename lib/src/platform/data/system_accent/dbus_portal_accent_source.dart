import 'dart:async';
import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:logging/logging.dart';

import '../../domain/system_accent.dart';

final _log = Logger('platform.system_accent');

const portalBusName = 'org.freedesktop.portal.Desktop';
const portalObjectPath = '/org/freedesktop/portal/desktop';
const portalSettingsInterface = 'org.freedesktop.portal.Settings';
const portalAppearanceNamespace = 'org.freedesktop.appearance';
const portalAccentColorKey = 'accent-color';

const _definitivePortalErrors = {
  'org.freedesktop.portal.Error.NotFound',
  'org.freedesktop.DBus.Error.UnknownMethod',
  'org.freedesktop.DBus.Error.UnknownInterface',
  'org.freedesktop.DBus.Error.UnknownObject',
  'org.freedesktop.DBus.Error.ServiceUnknown',
};

/// Whether a D-Bus error name from `org.freedesktop.portal.Settings.ReadOne`
/// definitively means the accent color setting is unsupported or absent.
bool isDefinitivePortalAccentError(String errorName) =>
    _definitivePortalErrors.contains(errorName);

/// Result of reading the XDG Desktop Portal `accent-color` setting.
sealed class PortalAccentReadResult {
  const PortalAccentReadResult();
}

/// Parsed value of a Portal `accent-color` payload (from `ReadOne` or
/// `SettingChanged`).
sealed class PortalAccentValue extends PortalAccentReadResult {
  const PortalAccentValue();
}

/// Valid RGB tuple in `[0.0, 1.0]`, normalized to opaque `0xFFRRGGBB`.
final class PortalAccentColor extends PortalAccentValue {
  PortalAccentColor(int argb) : argb = normalizeOpaqueArgb(argb);

  final int argb;

  @override
  bool operator ==(Object other) =>
      other is PortalAccentColor && other.argb == argb;

  @override
  int get hashCode => Object.hash(PortalAccentColor, argb);

  @override
  String toString() =>
      'PortalAccentColor(0x${argb.toRadixString(16).padLeft(8, '0').toUpperCase()})';
}

/// The desktop explicitly reported an out-of-range RGB tuple (no accent set).
final class PortalAccentUnset extends PortalAccentValue {
  const PortalAccentUnset();

  @override
  bool operator ==(Object other) => other is PortalAccentUnset;

  @override
  int get hashCode => (PortalAccentUnset).hashCode;

  @override
  String toString() => 'PortalAccentUnset()';
}

/// The portal definitively reported that the setting, service, or interface
/// does not exist (`NotFound`, `UnknownMethod`, `UnknownInterface`,
/// `UnknownObject`, `ServiceUnknown`).
final class PortalAccentNotFound extends PortalAccentReadResult {
  const PortalAccentNotFound();

  @override
  bool operator ==(Object other) => other is PortalAccentNotFound;

  @override
  int get hashCode => (PortalAccentNotFound).hashCode;

  @override
  String toString() => 'PortalAccentNotFound()';
}

/// Transient bus or portal failure (timeout, missing session bus at login,
/// socket error). Callers stay pending and retry on a later refresh.
final class PortalAccentTransientError extends PortalAccentReadResult {
  const PortalAccentTransientError(this.detail);

  final String detail;

  @override
  bool operator ==(Object other) =>
      other is PortalAccentTransientError && other.detail == detail;

  @override
  int get hashCode => Object.hash(PortalAccentTransientError, detail);

  @override
  String toString() => 'PortalAccentTransientError($detail)';
}

/// Converts a Portal `(r, g, b)` double tuple to [PortalAccentColor] when all
/// three components are finite and within `[0.0, 1.0]`, to [PortalAccentUnset]
/// when any component is outside `[0.0, 1.0]` or non-finite, or `null` when
/// the list does not have length 3.
PortalAccentValue? parsePortalAccentRgb(List<double> rgb) {
  if (rgb.length != 3) return null;
  for (final component in rgb) {
    if (!component.isFinite || component < 0.0 || component > 1.0) {
      return const PortalAccentUnset();
    }
  }
  final r = (rgb[0] * 255).round().clamp(0, 255);
  final g = (rgb[1] * 255).round().clamp(0, 255);
  final b = (rgb[2] * 255).round().clamp(0, 255);
  return PortalAccentColor((r << 16) | (g << 8) | b);
}

/// Validates and parses a Portal `DBusValue` (`DBusVariant(DBusStruct(ddd))`
/// or `DBusStruct(ddd)`), returning `null` if any runtime type is unexpected.
PortalAccentValue? parsePortalAccentValue(DBusValue value) {
  final inner = value is DBusVariant ? value.value : value;
  if (inner is! DBusStruct || inner.children.length != 3) return null;
  final rgb = <double>[];
  for (final child in inner.children) {
    if (child is! DBusDouble) return null;
    rgb.add(child.value);
  }
  return parsePortalAccentRgb(rgb);
}

/// Validates a `SettingChanged(s namespace, s key, v value)` signal payload
/// without unsafe casts, returning `null` for unrelated or malformed signals.
PortalAccentValue? parsePortalSettingChangedSignal(DBusSignal signal) {
  if (signal.values.length != 3) return null;
  final namespace = signal.values[0];
  final key = signal.values[1];
  final variant = signal.values[2];
  if (namespace is! DBusString ||
      key is! DBusString ||
      variant is! DBusVariant) {
    return null;
  }
  if (namespace.value != portalAppearanceNamespace ||
      key.value != portalAccentColorKey) {
    return null;
  }
  return parsePortalAccentValue(variant);
}

/// Injectable seam for the XDG Desktop Portal Settings accent source.
abstract interface class PortalAccentSource {
  /// Probes `ReadOne('org.freedesktop.appearance', 'accent-color')`.
  Future<PortalAccentReadResult> read();

  /// Live `SettingChanged` values for `accent-color`. Callers must only
  /// subscribe after [read] has reached the bus.
  Stream<PortalAccentValue> get changes;

  /// Closes the underlying D-Bus client without throwing or hanging.
  Future<void> close();
}

/// Wraps [DBusAuthClient] so closing or resetting a [DBusPortalAccentSource]
/// before `RawSocket.connect` completes aborts the handshake and closes the
/// newly opened socket immediately, without waiting for any method reply.
///
/// Relies on dbus 0.8.0's internal `DBusClient._connect` call order:
/// `_openSocket()` -> `requests` -> `await done` -> `if (!isAuthenticated) _socket?.close()`.
class _CancelableDBusAuthClient extends DBusAuthClient {
  final _abortCompleter = Completer<void>();
  bool _aborted = false;

  void abort() {
    if (_aborted) return;
    _aborted = true;
    if (!_abortCompleter.isCompleted) {
      _abortCompleter.complete();
    }
  }

  @override
  bool get isAuthenticated => !_aborted && super.isAuthenticated;

  @override
  Future<void> get done =>
      Future.any<void>([super.done, _abortCompleter.future]);

  @override
  Stream<String> get requests {
    if (_aborted) return const Stream<String>.empty();
    return super.requests;
  }
}

int? _readLinuxUid() {
  if (!Platform.isLinux) return null;
  try {
    final status = File('/proc/self/status').readAsStringSync();
    for (final line in status.split('\n')) {
      if (line.startsWith('Uid:')) {
        final parts = line.substring(4).trim().split(RegExp(r'\s+'));
        if (parts.isNotEmpty) {
          return int.tryParse(parts.first);
        }
      }
    }
  } on FileSystemException {
    return null;
  }
  return null;
}

/// Returns `false` for malformed transport parameters that would cause
/// `RawSocket.connect` to throw [ArgumentError] instead of a socket error
/// (such as a TCP port outside `0..65535`).
bool isValidSessionBusAddress(DBusAddress address) {
  if (address.transport == 'tcp') {
    final rawPort = address.properties['port'];
    if (rawPort != null) {
      final port = int.tryParse(rawPort);
      if (port == null || port < 0 || port > 65535) {
        return false;
      }
    }
  }
  return true;
}

/// Resolves the D-Bus session bus address so every socket-opening path goes
/// through [DBusClient] with `_CancelableDBusAuthClient` rather than
/// `DBusClient.session()`.
///
/// Lookup order: `DBUS_SESSION_BUS_ADDRESS`, `XDG_RUNTIME_DIR/bus`,
/// `XDG_USER_DIR/bus`, then `/run/user/<uid>/bus` on Linux.
///
/// Returns `null` when an explicit `DBUS_SESSION_BUS_ADDRESS` cannot be parsed
/// or fails [isValidSessionBusAddress] (without falling back to another bus),
/// or when no session bus location can be determined.
DBusAddress? resolveSessionBusAddress({
  Map<String, String>? environment,
  int? Function()? readUid,
}) {
  final env = environment ?? Platform.environment;
  final explicit = env['DBUS_SESSION_BUS_ADDRESS'];
  if (explicit != null && explicit.isNotEmpty) {
    try {
      final address = DBusAddress(explicit);
      return isValidSessionBusAddress(address) ? address : null;
    } on FormatException {
      return null;
    }
  }
  final runtimeDir = env['XDG_RUNTIME_DIR'];
  if (runtimeDir != null && runtimeDir.isNotEmpty) {
    return DBusAddress.unix(path: '$runtimeDir/bus');
  }
  final userDir = env['XDG_USER_DIR'];
  if (userDir != null && userDir.isNotEmpty) {
    return DBusAddress.unix(path: '$userDir/bus');
  }
  final uid = (readUid ?? _readLinuxUid)();
  if (uid != null) {
    return DBusAddress.unix(path: '/run/user/$uid/bus');
  }
  return null;
}

/// Whether [error] is a known D-Bus/socket/address failure that should be
/// isolated as a transient bus error rather than rethrown as a programming bug.
bool _isKnownBusError(Object error) {
  if (error is DBusMethodResponseException ||
      error is DBusClosedException ||
      error is DBusReplySignatureException ||
      error is DBusSignalSignatureException ||
      error is DBusPropertySignatureException ||
      error is SocketException ||
      error is OSError ||
      error is TimeoutException ||
      error is FormatException) {
    return true;
  }
  // dbus 0.8.0 throws plain Strings for RemoveMatch mismatches, address
  // transport errors, and unsupported auth mechanisms.
  if (error is String) {
    return error.startsWith('Attempted to remove match') ||
        error.contains('D-Bus address') ||
        error.startsWith('Failed to resolve host') ||
        error.startsWith('Unable to determine') ||
        error.startsWith("'Unable to determine") ||
        error.startsWith('Invalid port number') ||
        error.startsWith('Authentication not supported') ||
        error == 'Unknown response type';
  }
  return false;
}

class _PendingRead {
  _PendingRead({required this.completer, required this.timer});

  final Completer<DBusMethodSuccessResponse?> completer;
  final Timer timer;

  void cancel() {
    timer.cancel();
    if (!completer.isCompleted) {
      completer.complete(null);
    }
  }
}

class _PortalClientSession {
  _PortalClientSession({
    required this.client,
    required this.busZone,
    this.authClient,
  });

  final DBusClient client;
  final Zone busZone;
  final _CancelableDBusAuthClient? authClient;
  StreamSubscription<DBusSignal>? signalSub;
  _PendingRead? activeRead;
  Future<void>? closeFuture;
  bool invalidated = false;

  void cancelActiveRead() {
    final pending = activeRead;
    activeRead = null;
    pending?.cancel();
  }
}

/// Real XDG Desktop Portal accent source over the D-Bus session bus.
///
/// Sole owner of the active [DBusClient], its `SettingChanged` subscription,
/// and the `ReadOne` deadline. Resetting a broken or timed-out client cancels
/// the old subscription, drops any late signals from that client, and
/// re-subscribes automatically after the next successful read on a fresh client.
class DBusPortalAccentSource implements PortalAccentSource {
  DBusPortalAccentSource({
    this._createClient,
    this._address,
    this._environment,
    this._readUid,
    Stream<DBusSignal> Function(DBusClient client)? createSignalStream,
    this.readTimeout = defaultReadTimeout,
    this.closeTimeout = defaultCloseTimeout,
  }) : _createSignalStream = createSignalStream ?? _defaultCreateSignalStream;

  static const Duration defaultReadTimeout = Duration(seconds: 3);
  static const Duration defaultCloseTimeout = Duration(milliseconds: 500);

  static Stream<DBusSignal> _defaultCreateSignalStream(DBusClient client) =>
      DBusSignalStream(
        client,
        sender: portalBusName,
        path: DBusObjectPath(portalObjectPath),
        interface: portalSettingsInterface,
        name: 'SettingChanged',
      );

  final DBusClient Function()? _createClient;
  final DBusAddress? _address;
  final Map<String, String>? _environment;
  final int? Function()? _readUid;
  final Stream<DBusSignal> Function(DBusClient client) _createSignalStream;
  final Duration readTimeout;
  final Duration closeTimeout;

  late final StreamController<PortalAccentValue> _changesController =
      StreamController<PortalAccentValue>.broadcast(
        onListen: _onChangesListen,
        onCancel: _onChangesCancel,
      );

  _PortalClientSession? _session;
  bool _closed = false;

  _PortalClientSession _ensureSession() {
    final existing = _session;
    if (existing != null && !existing.invalidated) return existing;
    final ownerZone = Zone.current;
    late final _PortalClientSession session;
    final busZone = ownerZone.fork(
      specification: ZoneSpecification(
        handleUncaughtError: (self, parent, zone, error, stackTrace) {
          if (_isKnownBusError(error)) {
            ownerZone.run(() {
              _handleAsyncBusError(session, error, stackTrace);
            });
            return;
          }
          ownerZone.run(() {
            _log.severe(
              'unexpected portal D-Bus zone error: ${error.runtimeType}',
              error,
              stackTrace,
            );
            if (!_closed && !session.invalidated) {
              _resetSessionInBackground(session);
            }
          });
          parent.handleUncaughtError(zone, error, stackTrace);
        },
      ),
    );
    _CancelableDBusAuthClient? authClient;
    final DBusClient client;
    if (_createClient != null) {
      client = busZone.run(_createClient);
    } else {
      final resolvedAddress =
          _address ??
          resolveSessionBusAddress(
            environment: _environment,
            readUid: _readUid,
          );
      if (resolvedAddress == null ||
          !isValidSessionBusAddress(resolvedAddress)) {
        throw const SocketException(
          'Unable to resolve valid D-Bus session bus address',
        );
      }
      authClient = _CancelableDBusAuthClient();
      client = busZone.run(
        () => DBusClient(resolvedAddress, authClient: authClient),
      );
    }
    session = _PortalClientSession(
      client: client,
      busZone: busZone,
      authClient: authClient,
    );
    _session = session;
    return session;
  }

  @override
  Future<PortalAccentReadResult> read() async {
    if (_closed) {
      return const PortalAccentTransientError('closed');
    }
    _PortalClientSession? session;
    try {
      session = _ensureSession();
      final response = await _callReadOne(session);
      if (_closed ||
          response == null ||
          session.invalidated ||
          !identical(_session, session)) {
        return const PortalAccentTransientError('closed');
      }
      if (response.returnValues.isEmpty) {
        _log.warning('portal ReadOne returned empty accent-color reply');
        return const PortalAccentTransientError('malformed:empty');
      }
      final parsed = parsePortalAccentValue(response.returnValues.first);
      if (parsed == null) {
        _log.warning('portal ReadOne returned malformed accent-color value');
        return const PortalAccentTransientError('malformed');
      }
      if (_changesController.hasListener &&
          identical(_session, session) &&
          !session.invalidated &&
          session.signalSub == null) {
        _attachSignalStream(session);
      }
      return parsed;
    } on DBusMethodResponseException catch (e) {
      if (_closed ||
          (session != null &&
              (session.invalidated || !identical(_session, session)))) {
        return const PortalAccentTransientError('closed');
      }
      if (isDefinitivePortalAccentError(e.errorName)) {
        return const PortalAccentNotFound();
      }
      _log.fine('portal ReadOne transient D-Bus error: ${e.errorName}');
      return PortalAccentTransientError(e.errorName);
    } on DBusClosedException catch (e, st) {
      return _handleTransientBusFailure(session, e, st);
    } on DBusReplySignatureException catch (e, st) {
      return _handleTransientBusFailure(session, e, st);
    } on DBusSignalSignatureException catch (e, st) {
      return _handleTransientBusFailure(session, e, st);
    } on DBusPropertySignatureException catch (e, st) {
      return _handleTransientBusFailure(session, e, st);
    } on SocketException catch (e, st) {
      return _handleTransientBusFailure(session, e, st);
    } on OSError catch (e, st) {
      return _handleTransientBusFailure(session, e, st);
    } on TimeoutException catch (e, st) {
      return _handleTransientBusFailure(session, e, st);
    } on FormatException catch (e, st) {
      return _handleTransientBusFailure(session, e, st);
    } on String catch (e, st) {
      if (_isKnownBusError(e)) {
        return _handleTransientBusFailure(session, e, st);
      }
      _log.severe('unexpected portal ReadOne error: ${e.runtimeType}', e, st);
      if (session != null) {
        _resetSessionInBackground(session);
      }
      rethrow;
    }
  }

  PortalAccentTransientError _handleTransientBusFailure(
    _PortalClientSession? session,
    Object error,
    StackTrace stackTrace,
  ) {
    _log.fine(
      'portal ReadOne bus failure: ${error.runtimeType}',
      error,
      stackTrace,
    );
    // A failed or timed-out connect leaves dbus 0.8.0's _connectCompleter
    // stuck forever; discard this client and its subscription so the next
    // refresh creates a fresh session and re-subscribes cleanly.
    if (session != null) {
      _resetSessionInBackground(session);
    }
    return PortalAccentTransientError('${error.runtimeType}');
  }

  Future<DBusMethodSuccessResponse?> _callReadOne(
    _PortalClientSession session,
  ) {
    session.cancelActiveRead();
    final completer = Completer<DBusMethodSuccessResponse?>();
    late final _PendingRead pending;
    final timer = Timer(readTimeout, () {
      if (identical(session.activeRead, pending)) {
        session.activeRead = null;
      }
      _resetSessionInBackground(session);
      if (!completer.isCompleted) {
        completer.completeError(
          TimeoutException('portal ReadOne timed out', readTimeout),
        );
      }
    });
    pending = _PendingRead(completer: completer, timer: timer);
    session.activeRead = pending;

    final ownerZone = Zone.current;
    final Future<DBusMethodSuccessResponse> callFuture;
    try {
      callFuture = session.busZone.run(
        () => session.client.callMethod(
          destination: portalBusName,
          path: DBusObjectPath(portalObjectPath),
          interface: portalSettingsInterface,
          name: 'ReadOne',
          values: const [
            DBusString(portalAppearanceNamespace),
            DBusString(portalAccentColorKey),
          ],
          replySignature: DBusSignature('v'),
        ),
      );
    } catch (e, st) {
      timer.cancel();
      if (identical(session.activeRead, pending)) {
        session.activeRead = null;
      }
      if (!_isKnownBusError(e)) {
        _log.severe(
          'unexpected portal ReadOne sync error: ${e.runtimeType}',
          e,
          st,
        );
        _resetSessionInBackground(session);
      }
      rethrow;
    }

    session.busZone.run(() {
      callFuture.then(
        (value) {
          ownerZone.run(() {
            timer.cancel();
            if (identical(session.activeRead, pending)) {
              session.activeRead = null;
            }
            if (_closed ||
                session.invalidated ||
                !identical(_session, session)) {
              unawaited(_closeClientSafely(session));
              if (!completer.isCompleted) completer.complete(null);
              return;
            }
            if (!completer.isCompleted) completer.complete(value);
          });
        },
        onError: (Object error, StackTrace stackTrace) {
          ownerZone.run(() {
            timer.cancel();
            if (identical(session.activeRead, pending)) {
              session.activeRead = null;
            }
            if (_closed ||
                session.invalidated ||
                !identical(_session, session)) {
              unawaited(_closeClientSafely(session));
              if (!completer.isCompleted) completer.complete(null);
              return;
            }
            if (!_isKnownBusError(error)) {
              _log.severe(
                'unexpected portal ReadOne error: ${error.runtimeType}',
                error,
                stackTrace,
              );
              _resetSessionInBackground(session);
            }
            if (!completer.isCompleted) {
              completer.completeError(error, stackTrace);
            }
          });
        },
      );
    });
    return completer.future;
  }

  @override
  Stream<PortalAccentValue> get changes => Stream.multi((controller) {
    final sub = _changesController.stream.listen(
      controller.add,
      onError: controller.addError,
      onDone: controller.close,
    );
    controller.onCancel = () async {
      unawaited(sub.cancel());
    };
  }, isBroadcast: true);

  void _onChangesListen() {
    final session = _session;
    if (_closed || session == null || session.invalidated) return;
    _attachSignalStream(session);
  }

  void _onChangesCancel() {
    final session = _session;
    if (session == null) return;
    final sub = session.signalSub;
    session.signalSub = null;
    if (sub != null) {
      _cancelSignalSubSafely(session, sub);
    }
  }

  void _attachSignalStream(_PortalClientSession session) {
    if (_closed ||
        session.invalidated ||
        !identical(_session, session) ||
        session.signalSub != null) {
      return;
    }
    final ownerZone = Zone.current;
    session.busZone.run(() {
      final signals = _createSignalStream(session.client);
      session.signalSub = signals.listen(
        (signal) {
          if (_closed || session.invalidated || !identical(_session, session)) {
            return;
          }
          final parsed = parsePortalSettingChangedSignal(signal);
          if (parsed == null) return;
          ownerZone.run(() {
            if (!_closed && !_changesController.isClosed) {
              _changesController.add(parsed);
            }
          });
        },
        onError: (Object error, StackTrace stackTrace) {
          ownerZone.run(() {
            if (_isKnownBusError(error)) {
              _log.fine(
                'portal accent signal error: ${error.runtimeType}',
                error,
                stackTrace,
              );
              return;
            }
            _log.severe(
              'unexpected portal accent signal error: ${error.runtimeType}',
              error,
              stackTrace,
            );
            if (!_closed && !session.invalidated) {
              _resetSessionInBackground(session);
            }
            ownerZone.handleUncaughtError(error, stackTrace);
          });
        },
        onDone: () {
          session.signalSub = null;
        },
      );
    });
  }

  void _handleAsyncBusError(
    _PortalClientSession session,
    Object error,
    StackTrace stackTrace,
  ) {
    _log.fine(
      'portal D-Bus async error: ${error.runtimeType}',
      error,
      stackTrace,
    );
    if (_closed || session.invalidated) return;
    _resetSessionInBackground(session);
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    final session = _session;
    _session = null;
    if (session != null) {
      _invalidateSession(session);
      await _closeClientSafely(session);
    }
    if (!_changesController.isClosed) {
      unawaited(_changesController.close());
    }
  }

  void _invalidateSession(_PortalClientSession session) {
    final wasCurrent = identical(_session, session);
    session.invalidated = true;
    if (wasCurrent) {
      _session = null;
    }
    session.cancelActiveRead();
    session.authClient?.abort();
    final sub = session.signalSub;
    session.signalSub = null;
    if (sub != null) {
      _cancelSignalSubSafely(session, sub);
    }
  }

  void _resetSessionInBackground(_PortalClientSession session) {
    _invalidateSession(session);
    unawaited(_closeClientSafely(session));
  }

  void _cancelSignalSubSafely(
    _PortalClientSession session,
    StreamSubscription<DBusSignal> sub,
  ) {
    final ownerZone = Zone.current;
    session.busZone.run(() {
      unawaited(
        sub.cancel().catchError((Object e, StackTrace st) {
          ownerZone.run(() {
            if (_isKnownBusError(e)) {
              _log.fine(
                'portal D-Bus signal cancel failed: ${e.runtimeType}',
                e,
                st,
              );
              return;
            }
            _log.severe(
              'unexpected portal D-Bus signal cancel error: ${e.runtimeType}',
              e,
              st,
            );
            ownerZone.handleUncaughtError(e, st);
          });
        }),
      );
    });
  }

  Future<void> _closeClientSafely(_PortalClientSession session) {
    final existing = session.closeFuture;
    if (existing != null) return existing;
    final completer = Completer<void>();
    final ownerZone = Zone.current;
    session.busZone.run(() {
      session.client.close().then(
        (_) {
          ownerZone.run(() {
            if (!completer.isCompleted) completer.complete();
          });
        },
        onError: (Object e, StackTrace st) {
          ownerZone.run(() {
            if (_isKnownBusError(e)) {
              _log.fine(
                'portal D-Bus client close failed: ${e.runtimeType}',
                e,
                st,
              );
            } else {
              _log.severe(
                'unexpected portal D-Bus client close error: ${e.runtimeType}',
                e,
                st,
              );
              ownerZone.handleUncaughtError(e, st);
            }
            if (!completer.isCompleted) completer.complete();
          });
        },
      );
    });
    final future = completer.future.timeout(
      closeTimeout,
      onTimeout: () {
        _log.fine('portal D-Bus client close timed out after $closeTimeout');
      },
    );
    session.closeFuture = future;
    return future;
  }
}
