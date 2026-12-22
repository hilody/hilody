import '../../domain/system_accent.dart';

/// Platforms with no system accent source (iOS, macOS, Windows, and tests by
/// default): synchronously unavailable and never changes.
class UnsupportedSystemAccent implements SystemAccentSource {
  const UnsupportedSystemAccent();

  @override
  SystemAccentState get current =>
      const SystemAccentUnavailable(SystemAccentUnavailableReason.unsupported);

  @override
  Stream<SystemAccentState> get changes => const Stream.empty();

  @override
  Future<void> refresh() async {}

  @override
  Future<void> dispose() async {}
}
