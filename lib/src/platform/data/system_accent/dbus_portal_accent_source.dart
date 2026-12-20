import 'dart:async';
import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:logging/logging.dart';

import 'dbus_session_bus.dart';
import 'portal_accent_value.dart';

export 'dbus_session_bus.dart'
    show isValidSessionBusAddress, resolveSessionBusAddress;
export 'portal_accent_value.dart';

final _log = Logger('platform.system_accent');

/// Injectable seam for the XDG Desktop Portal Settings accent source.
abstract interface class PortalAccentSource {
  /// Probes `ReadOne('org.freedesktop.appearance', 'accent-color')`.
  ///
  /// Known D-Bus, socket, address, and timeout failures return
  /// [PortalAccentTransientError]; unexpected programming errors are rethrown.
  Future<PortalAccentReadResult> read();

  /// Live `SettingChanged` values for `accent-color`. Callers must only
  /// subscribe after [read] has reached the bus.
  Stream<PortalAccentValue> get changes;

  /// Closes the underlying D-Bus client without throwing or hanging.
  Future<void> close();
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
  final CancelableDBusAuthClient? authClient;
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
          if (isKnownBusError(error, stackTrace)) {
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
    CancelableDBusAuthClient? authClient;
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
      authClient = CancelableDBusAuthClient();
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
    } on Object catch (e, st) {
      if (e is DBusMethodResponseException) {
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
      }
      if (isKnownBusError(e, st)) {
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

    bool settle() {
      timer.cancel();
      final isCurrent = identical(session.activeRead, pending);
      if (isCurrent) {
        session.activeRead = null;
      }
      return isCurrent;
    }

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
    } catch (_) {
      settle();
      rethrow;
    }

    session.busZone.run(() {
      callFuture.then(
        (value) {
          ownerZone.run(() {
            if (!settle()) return;
            if (!completer.isCompleted) completer.complete(value);
          });
        },
        onError: (Object error, StackTrace stackTrace) {
          ownerZone.run(() {
            if (!settle()) {
              if (!isKnownBusError(error, stackTrace)) {
                _log.severe(
                  'late unexpected portal ReadOne error: ${error.runtimeType}',
                  error,
                  stackTrace,
                );
              } else {
                _log.fine(
                  'late portal ReadOne bus error: ${error.runtimeType}',
                  error,
                  stackTrace,
                );
              }
              return;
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
            if (isKnownBusError(error, stackTrace)) {
              _handleAsyncBusError(session, error, stackTrace);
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
            if (isKnownBusError(e, st)) {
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
            if (isKnownBusError(e, st)) {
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
