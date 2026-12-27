import '../cancel_token.dart';
import '../result.dart';
import 'source_error.dart';

/// Optional: a provider whose source forbids keeping some songs on the device.
/// Without it every song may be kept.
abstract interface class KeepPolicyProvider {
  /// Whether [locator] may be kept for offline listening. Asked before each
  /// read for a kept copy, so a source answers from what it knows when it can.
  /// An error keeps nothing this time and is asked again later. Must end soon
  /// after [cancel]: the connection stays open until it does.
  Future<Result<bool, SourceError>> mayKeep(
    String locator, {
    required CancelToken cancel,
  });
}
