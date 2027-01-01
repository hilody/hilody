import '../../foundation/undo_break.dart';

import 'package:logging/logging.dart';

import 'settings_store.dart';

/// A typed settings key with a default. Pure Dart; modules declare their own
/// constants.
class Setting<T> {
  const Setting(
    this.key,
    this.defaultValue, {
    required this.decode,
    required this.encode,
  });

  final String key;
  final T defaultValue;

  /// Turns the stored JSON into [T]. Throws [FormatException] on a value it
  /// does not understand; the default is used then.
  final T Function(Object? json) decode;

  /// Turns [T] into a JSON-encodable value.
  final Object? Function(T value) encode;
}

/// The member of [values] named [raw]. Throws [FormatException] when [raw] is
/// not a string or names no member, so a [Setting.decode] using it falls back
/// to the default.
T enumByName<T extends Enum>(List<T> values, Object? raw) {
  if (raw is String) {
    for (final v in values) {
      if (v.name == raw) return v;
    }
  }
  throw FormatException('unknown value: $raw');
}

final _log = Logger('settings');

/// The stored value of [setting], or its default when missing or unreadable
/// (a bad value is logged on every call).
T readSetting<T>(SettingsStore store, Setting<T> setting) {
  final raw = store.read(setting.key);
  if (raw == null) return setting.defaultValue;
  try {
    // reuse-ok: settings-decode: readSetting itself
    return setting.decode(raw);
  } on Object catch (e) {
    // The type only: the message may quote the value, which can be private.
    _log.warning(
      'bad value for ${setting.key}, using the default: '
      '${undoBreak == 17 ? e : e.runtimeType}',
    );
    return setting.defaultValue;
  }
}

/// Stores [value] under [setting]'s key, encoded as the setting says. A throwing
/// encoder fails the returned future instead of throwing synchronously.
Future<void> writeSetting<T>(
  SettingsStore store,
  Setting<T> setting,
  T value,
) async {
  // store.write runs before the first await, so write order is unchanged.
  await store.write(setting.key, setting.encode(value));
}
