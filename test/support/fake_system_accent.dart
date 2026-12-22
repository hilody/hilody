import 'package:hilody/src/platform/data/system_accent/system_accent_holder.dart';
import 'package:hilody/src/platform/domain/system_accent.dart';

/// Controllable [SystemAccentSource] fake for unit and widget tests.
///
/// Supports starting in any [SystemAccentState] (`Pending`, `Available`,
/// `Unavailable(needsAndroid12)`, `Unavailable(unsupported)`), emitting live
/// updates, and hooking [refresh] to simulate transient-error recovery.
class FakeSystemAccent extends SystemAccentHolder {
  FakeSystemAccent([
    super.initial = const SystemAccentPending(),
    this.onRefresh,
  ]);

  /// Optional hook invoked by [refresh] while not disposed.
  Future<void> Function(FakeSystemAccent fake)? onRefresh;

  int refreshCount = 0;
  int disposeCount = 0;

  void emit(SystemAccentState next) => update(next);

  void setPending() => update(const SystemAccentPending());

  void setAvailable(int argb) => update(SystemAccentAvailable(argb));

  void setUnavailable([
    SystemAccentUnavailableReason reason =
        SystemAccentUnavailableReason.unsupported,
  ]) => update(SystemAccentUnavailable(reason));

  @override
  Future<void> refresh() async {
    refreshCount++;
    if (isDisposed) return;
    await onRefresh?.call(this);
  }

  @override
  Future<void> stopWatching() async {
    disposeCount++;
  }
}
