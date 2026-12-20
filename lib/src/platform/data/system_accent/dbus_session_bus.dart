import 'dart:async';
import 'dart:io';

import 'package:dbus/dbus.dart';

/// Wraps [DBusAuthClient] so closing or resetting a portal accent source
/// before `RawSocket.connect` completes aborts the handshake and closes the
/// newly opened socket immediately, without waiting for any method reply.
///
/// Relies on dbus 0.8.0's internal `DBusClient._connect` call order:
/// `_openSocket()` -> `requests` -> `await done` -> `if (!isAuthenticated) _socket?.close()`.
class CancelableDBusAuthClient extends DBusAuthClient {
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
/// through [DBusClient] with [CancelableDBusAuthClient] rather than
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

bool _isDbusPackageParseTrace(StackTrace stackTrace) {
  for (final line in stackTrace.toString().split('\n')) {
    if (line.contains('package:hilody/')) return false;
    if (line.contains('package:dbus/src/dbus_read_buffer.dart') ||
        line.contains('package:dbus/src/dbus_address.dart') ||
        line.contains('package:dbus/src/dbus_bus_name.dart') ||
        line.contains('package:dbus/src/dbus_interface_name.dart') ||
        line.contains('package:dbus/src/dbus_member_name.dart') ||
        line.contains('package:dbus/src/dbus_error_name.dart') ||
        line.contains('package:dbus/src/dbus_uuid.dart')) {
      return true;
    }
  }
  return false;
}

/// Whether [error] is a known D-Bus/socket/address failure that should be
/// isolated as a transient bus error rather than rethrown as a programming bug.
///
/// Our own code never throws plain [String]s, so any [String] error coming from
/// `busZone` / `DBusClient` originates from `dbus 0.8.0` (wire parsing, address
/// handling, auth, or `RemoveMatch`). [FormatException] counts as a bus error
/// only when its stack originates from `dbus` address or wire-packet parsing.
bool isKnownBusError(Object error, [StackTrace? stackTrace]) {
  if (error is DBusMethodResponseException ||
      error is DBusClosedException ||
      error is DBusReplySignatureException ||
      error is DBusSignalSignatureException ||
      error is DBusPropertySignatureException ||
      error is SocketException ||
      error is OSError ||
      error is TimeoutException ||
      error is String) {
    return true;
  }
  if (error is FormatException) {
    return stackTrace != null && _isDbusPackageParseTrace(stackTrace);
  }
  return false;
}
