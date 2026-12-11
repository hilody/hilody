/// Why a request to a user's source server did not give an answer.
enum SourceNetErrorKind {
  /// The server could not be reached: lookup, refusal, reset, TLS failure.
  unreachable,

  /// No answer within the connect or request time.
  timeout,

  /// The device has no network at all.
  offline,

  /// The server redirected to another origin; the request was not followed.
  redirectRefused,

  /// The server asked to slow down (HTTP 429 or 503).
  rateLimited,

  /// The answer broke the protocol: too many redirects, a body over the
  /// limit, a malformed response.
  protocol,

  /// The caller cancelled.
  cancelled,
}

/// A failed request. Carries a kind and numbers only: never a URL, host,
/// path, query, header or the text of the system exception, because every one
/// of them can hold a credential or the user's server address.
final class SourceNetError implements Exception {
  const SourceNetError(this.kind, {this.statusCode, this.retryAfter});

  final SourceNetErrorKind kind;

  /// The HTTP status behind the error, when there was one.
  final int? statusCode;

  /// For [SourceNetErrorKind.rateLimited]: how long the server asked to wait.
  final Duration? retryAfter;

  @override
  String toString() {
    final extra = [
      if (statusCode != null) 'status $statusCode',
      if (retryAfter != null) 'retry after ${retryAfter!.inSeconds}s',
    ];
    return 'SourceNetError(${kind.name}'
        '${extra.isEmpty ? '' : ', ${extra.join(', ')}'})';
  }
}
