import '../../domain/remote_playback.dart';
import 'attempt.dart';
import 'proxy_refusal.dart';

/// What a body does about a failed try.
enum RecoverAction { retry, forbidden, sizeChanged, cut }

/// Sorts a failed try: transient ones and 5xx reconnect, 403 / 410 refresh,
/// a changed size is the splice guard, the rest ends the body.
RecoverAction classifySetback(Setback s) {
  final f = s.failure;
  final code = f.code ?? '';
  // A refused handshake mid-body: the stream URL may lead to another host.
  if (s.transient || f.kind == RemoteFailureKind.offline || code == codeTls) {
    return RecoverAction.retry;
  }
  if (f.kind == RemoteFailureKind.busy &&
      (code == codeTimeout || code == codeStall)) {
    return RecoverAction.retry;
  }
  if (f.kind == RemoteFailureKind.track) {
    if (code.startsWith('http-5')) return RecoverAction.retry;
    if (code == codeHttp(403) || code == codeHttp(410)) {
      return RecoverAction.forbidden;
    }
    if (code == codeSizeChanged) return RecoverAction.sizeChanged;
  }
  return RecoverAction.cut;
}
