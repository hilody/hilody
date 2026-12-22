/// Forces the alpha byte of a 32-bit ARGB color to opaque (`0xFFRRGGBB`),
/// normalizing both signed 32-bit native ints and unsigned values.
int normalizeOpaqueArgb(int argb) => 0xFF000000 | (argb & 0x00FFFFFF);

/// A stored 32-bit ARGB colour, made opaque. Throws [FormatException] on
/// anything else, so a `Setting.decode` using it falls back to the default.
int decodeOpaqueArgb(Object? json) {
  if (json is int && json >= 0 && json <= 0xFFFFFFFF) {
    return normalizeOpaqueArgb(json);
  }
  throw FormatException('Not an ARGB colour: $json');
}

/// Definitive reason why the running platform does not expose a system accent.
enum SystemAccentUnavailableReason {
  /// Android version is older than Android 12 (API 31).
  needsAndroid12,

  /// The platform or OEM/desktop environment does not provide a system accent.
  unsupported,
}

/// Current state of the platform's system / wallpaper accent color.
sealed class SystemAccentState {
  const SystemAccentState();
}

/// Initial probe has not settled yet or failed transiently.
///
/// Callers keep any previously cached seed instead of clearing it.
final class SystemAccentPending extends SystemAccentState {
  const SystemAccentPending();

  @override
  bool operator ==(Object other) => other is SystemAccentPending;

  @override
  int get hashCode => (SystemAccentPending).hashCode;

  @override
  String toString() => 'SystemAccentPending()';
}

/// The platform reported an accent color, always stored as opaque `0xFFRRGGBB`.
final class SystemAccentAvailable extends SystemAccentState {
  SystemAccentAvailable(int argb) : argb = normalizeOpaqueArgb(argb);

  final int argb;

  @override
  bool operator ==(Object other) =>
      other is SystemAccentAvailable && other.argb == argb;

  @override
  int get hashCode => Object.hash(SystemAccentAvailable, argb);

  @override
  String toString() =>
      'SystemAccentAvailable(0x${argb.toRadixString(16).padLeft(8, '0').toUpperCase()})';
}

/// The platform definitively answered that no system accent is available.
final class SystemAccentUnavailable extends SystemAccentState {
  const SystemAccentUnavailable(this.reason);

  final SystemAccentUnavailableReason reason;

  @override
  bool operator ==(Object other) =>
      other is SystemAccentUnavailable && other.reason == reason;

  @override
  int get hashCode => Object.hash(SystemAccentUnavailable, reason);

  @override
  String toString() => 'SystemAccentUnavailable($reason)';
}

/// Reads and watches the operating system's accent / wallpaper seed color.
abstract interface class SystemAccentSource {
  /// The latest known state.
  SystemAccentState get current;

  /// Every later state change, not the current value. A broadcast stream:
  /// listen before reading [current] to miss nothing.
  Stream<SystemAccentState> get changes;

  /// Re-probes the platform (for example on app resume after a transient error).
  Future<void> refresh();

  /// Stops watching the platform. [changes] ends.
  Future<void> dispose();
}
