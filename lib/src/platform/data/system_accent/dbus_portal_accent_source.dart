import 'dart:async';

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

/// Real XDG Desktop Portal accent source over the D-Bus session bus.
class DBusPortalAccentSource implements PortalAccentSource {
  DBusPortalAccentSource({
    DBusClient Function()? createClient,
    this.readTimeout = defaultReadTimeout,
    this.closeTimeout = defaultCloseTimeout,
  }) : _createClient = createClient ?? DBusClient.session;

  static const Duration defaultReadTimeout = Duration(seconds: 3);
  static const Duration defaultCloseTimeout = Duration(milliseconds: 500);

  final DBusClient Function() _createClient;
  final Duration readTimeout;
  final Duration closeTimeout;

  DBusClient? _client;
  Timer? _activeReadTimer;
  Completer<DBusMethodSuccessResponse?>? _activeReadCompleter;
  bool _closed = false;

  @override
  Future<PortalAccentReadResult> read() async {
    if (_closed) {
      return const PortalAccentTransientError('closed');
    }
    DBusClient? client;
    try {
      client = _client ??= _createClient();
      final response = await _callReadOne(client);
      if (_closed || response == null) {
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
      return parsed;
    } on DBusMethodResponseException catch (e) {
      if (isDefinitivePortalAccentError(e.errorName)) {
        return const PortalAccentNotFound();
      }
      _log.fine('portal ReadOne transient D-Bus error: ${e.errorName}');
      return PortalAccentTransientError(e.errorName);
    } on Object catch (e) {
      _log.fine('portal ReadOne bus failure: ${e.runtimeType}');
      // A failed or timed-out connect leaves dbus 0.8.0's _connectCompleter
      // stuck forever; discard this client so the next refresh creates a fresh
      // session connection.
      if (client != null) {
        await _resetClient(client);
      }
      return PortalAccentTransientError('${e.runtimeType}');
    }
  }

  Future<DBusMethodSuccessResponse?> _callReadOne(DBusClient client) {
    _cancelActiveRead();
    final completer = Completer<DBusMethodSuccessResponse?>();
    final timer = Timer(readTimeout, () {
      if (_activeReadCompleter == completer) {
        _activeReadTimer = null;
        _activeReadCompleter = null;
      }
      if (!completer.isCompleted) {
        completer.completeError(
          TimeoutException('portal ReadOne timed out', readTimeout),
        );
      }
    });
    _activeReadTimer = timer;
    _activeReadCompleter = completer;

    client
        .callMethod(
          destination: portalBusName,
          path: DBusObjectPath(portalObjectPath),
          interface: portalSettingsInterface,
          name: 'ReadOne',
          values: const [
            DBusString(portalAppearanceNamespace),
            DBusString(portalAccentColorKey),
          ],
          replySignature: DBusSignature('v'),
        )
        .then(
          (value) {
            timer.cancel();
            if (_activeReadTimer == timer) {
              _activeReadTimer = null;
              _activeReadCompleter = null;
            }
            if (_closed || !identical(_client, client)) {
              unawaited(_closeClientSafely(client));
            }
            if (!completer.isCompleted) completer.complete(value);
          },
          onError: (Object error, StackTrace stackTrace) {
            timer.cancel();
            if (_activeReadTimer == timer) {
              _activeReadTimer = null;
              _activeReadCompleter = null;
            }
            if (_closed || !identical(_client, client)) {
              unawaited(_closeClientSafely(client));
            }
            if (!completer.isCompleted) {
              completer.completeError(error, stackTrace);
            }
          },
        );
    return completer.future;
  }

  void _cancelActiveRead() {
    _activeReadTimer?.cancel();
    _activeReadTimer = null;
    final pending = _activeReadCompleter;
    _activeReadCompleter = null;
    if (pending != null && !pending.isCompleted) {
      pending.complete(null);
    }
  }

  @override
  Stream<PortalAccentValue> get changes {
    final client = _client;
    if (_closed || client == null) return const Stream.empty();
    final signals = DBusSignalStream(
      client,
      sender: portalBusName,
      path: DBusObjectPath(portalObjectPath),
      interface: portalSettingsInterface,
      name: 'SettingChanged',
    );
    return signals.expand((signal) {
      final parsed = parsePortalSettingChangedSignal(signal);
      return parsed == null ? const <PortalAccentValue>[] : [parsed];
    });
  }

  @override
  Future<void> close() async {
    _closed = true;
    _cancelActiveRead();
    final client = _client;
    _client = null;
    if (client == null) return;
    await _closeClientSafely(client);
  }

  Future<void> _resetClient(DBusClient failed) async {
    if (identical(_client, failed)) {
      _client = null;
    }
    await _closeClientSafely(failed);
  }

  Future<void> _closeClientSafely(DBusClient client) async {
    try {
      await client.close().timeout(closeTimeout);
    } on Object catch (e) {
      _log.fine('portal D-Bus client close failed: ${e.runtimeType}');
    }
  }
}
