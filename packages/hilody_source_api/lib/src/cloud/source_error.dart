import '../net/source_net_error.dart';

enum SourceErrorKind {
  unreachable,
  timeout,
  offline,
  authFailed,
  authUnsupported,
  notThisProtocol,
  notFound,
  rateLimited,
  protocol,
  cancelled,
}

/// Keep server addresses, credentials and raw exception messages out of errors.
final class SourceError implements Exception {
  const SourceError(
    this.kind, {
    this.statusCode,
    this.retryAfter,
    this.trackGone = false,
    this.loginStoreUnavailable = false,
  }) : assert(
         !loginStoreUnavailable || kind == SourceErrorKind.unreachable,
         'loginStoreUnavailable goes with unreachable',
       );

  factory SourceError.fromNetwork(SourceNetError error) => SourceError(
    switch (error.kind) {
      SourceNetErrorKind.unreachable => SourceErrorKind.unreachable,
      SourceNetErrorKind.timeout => SourceErrorKind.timeout,
      SourceNetErrorKind.offline => SourceErrorKind.offline,
      SourceNetErrorKind.rateLimited => SourceErrorKind.rateLimited,
      SourceNetErrorKind.cancelled => SourceErrorKind.cancelled,
      SourceNetErrorKind.redirectRefused ||
      SourceNetErrorKind.protocol => SourceErrorKind.protocol,
    },
    statusCode: error.statusCode,
    retryAfter: error.retryAfter,
  );

  /// Default for unsuccessful responses. Adapters can refine protocol errors.
  factory SourceError.fromStatus(int status, {Duration? retryAfter}) =>
      SourceError(
        switch (status) {
          401 || 403 => SourceErrorKind.authFailed,
          404 => SourceErrorKind.notFound,
          429 || 503 => SourceErrorKind.rateLimited,
          _ => SourceErrorKind.protocol,
        },
        statusCode: status,
        retryAfter: retryAfter,
      );

  final SourceErrorKind kind;
  final int? statusCode;
  final Duration? retryAfter;

  /// Only with [SourceErrorKind.notFound]: the source itself says the item no
  /// longer exists. A bare 404 can also come from a proxy in front of it. The
  /// app marks the song as lost and keeps it in the Library.
  final bool trackGone;

  /// The device keyring did not answer. Not a refused login: nothing is
  /// deleted and nobody is asked to sign in again.
  final bool loginStoreUnavailable;
}
