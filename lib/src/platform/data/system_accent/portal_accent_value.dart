import 'package:dbus/dbus.dart';

import '../../domain/system_accent.dart';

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
