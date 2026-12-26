import 'dart:typed_data';

import '../../../../playback/domain/remote_playback.dart';
import '../upstream_fetch.dart' show UpstreamOpen;

/// What [fetchWhole] found. Never printed with its URL.
sealed class WholeResult {
  const WholeResult();
}

/// The whole resource: [bytes] and the URL it finally came from. [crossed]:
/// see [UpstreamOpen.crossed].
final class WholeOk extends WholeResult {
  const WholeOk(this.bytes, this.finalUrl, {required this.crossed});

  final Uint8List bytes;
  final Uri finalUrl;
  final bool crossed;

  @override
  String toString() => 'WholeOk(${bytes.length} bytes)';
}

/// A non-2xx answer; [retryAfter] is the raw `Retry-After` header.
final class WholeStatus extends WholeResult {
  const WholeStatus(this.status, this.retryAfter);

  final int status;
  final String? retryAfter;

  @override
  String toString() => 'WholeStatus($status)';
}

/// The resource is larger than the cap.
final class WholeTooLarge extends WholeResult {
  const WholeTooLarge();
}

/// The fetch failed; a null [failure] means the caller cancelled.
final class WholeFailed extends WholeResult {
  const WholeFailed(this.failure);

  final RemoteFailure? failure;
}
