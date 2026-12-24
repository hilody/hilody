import 'dart:async';
import 'dart:io';

import 'package:hilody_source_api/hilody_source_api.dart';

/// Namespace for [parse], so the name stays out of the top level.
abstract final class SourceRetryAfter {
  /// `Retry-After` as a wait: whole seconds, or an HTTP date counted from
  /// [now]. Null when absent, malformed or already past.
  static Duration? parse(String? value, DateTime now) {
    final text = value?.trim();
    if (text == null || text.isEmpty) return null;
    final seconds = int.tryParse(text);
    if (seconds != null) {
      return seconds > 0 ? Duration(seconds: seconds) : null;
    }
    try {
      final left = HttpDate.parse(text).difference(now.toUtc());
      return left > Duration.zero ? left : null;
    } on HttpException {
      return null;
    } on FormatException {
      return null;
    }
  }
}

/// errno values that mean the network itself is gone (Linux and Android:
/// ENETDOWN 100, ENETUNREACH 101; iOS: 50 and 51).
const _noNetworkErrno = {100, 101, 50, 51};

/// ETIMEDOUT on Linux, Android, iOS and Windows.
const _timedOutErrno = {110, 60, 10060};

/// What `HttpClient.connectionTimeout` throws: no errno, only this text. The
/// client has its own connect limit; this is the fallback for any other path.
bool _isConnectTimeout(SocketException error) =>
    error.osError == null &&
    error.message.startsWith('HTTP connection timed out');

/// A connection that dropped before the first byte of an answer; the one
/// failure worth a second try.
bool isDroppedConnection(Object error) {
  if (error is HttpException) {
    return error.message.contains('Connection closed');
  }
  if (error is SocketException) {
    final code = error.osError?.errorCode;
    if (_isConnectTimeout(error)) return false;
    // ECONNRESET 104 / 54 (iOS), EPIPE 32, or a close the engine reports
    // without an errno.
    return code == 104 || code == 54 || code == 32 || code == null;
  }
  return false;
}

/// The [SourceNetError] for something `dart:io` threw. The original text is
/// dropped: it can hold the URL.
SourceNetError sourceNetErrorOf(Object error, {bool offline = false}) {
  if (error is SourceNetError) return error;
  if (error is TimeoutException) {
    return const SourceNetError(SourceNetErrorKind.timeout);
  }
  if (error is SocketException) {
    final code = error.osError?.errorCode;
    if (_timedOutErrno.contains(code) || _isConnectTimeout(error)) {
      return const SourceNetError(SourceNetErrorKind.timeout);
    }
    if (offline || _noNetworkErrno.contains(code)) {
      return const SourceNetError(SourceNetErrorKind.offline);
    }
    return const SourceNetError(SourceNetErrorKind.unreachable);
  }
  if (error is TlsException || isDroppedConnection(error)) {
    return const SourceNetError(SourceNetErrorKind.unreachable);
  }
  return const SourceNetError(SourceNetErrorKind.protocol);
}
