import 'dart:typed_data';

import 'source_priority.dart';

/// One request to a user's source server. Authentication headers are the
/// caller's: the client adds none.
class SourceRequest {
  SourceRequest({
    required this.url,
    this.method = 'GET',
    this.headers = const {},
    this.body,
    this.priority = SourcePriority.interactive,
  });

  /// `http` or `https`.
  final Uri url;

  /// Upper case: `GET`, `HEAD`, `POST`, `PROPFIND` ...
  final String method;
  final Map<String, String> headers;
  final Uint8List? body;
  final SourcePriority priority;
}

/// A complete answer. Any status is an answer except 429 and 503, which are
/// reported as `rateLimited`.
class SourceResponse {
  const SourceResponse({
    required this.status,
    required this.headers,
    required this.body,
  });

  final int status;

  /// Lower-case names; repeated headers are joined with `, `.
  final Map<String, String> headers;
  final Uint8List body;
}

/// An answer whose body is read by the caller, for audio ranges. The
/// connection stays held (and counts against the host's playback slots)
/// until [body] ends, fails or its subscription is cancelled.
class SourceStreamResponse {
  const SourceStreamResponse({
    required this.status,
    required this.headers,
    required this.body,
    required this.close,
  });

  final int status;
  final Map<String, String> headers;

  /// Single subscription. Cancelling it closes the connection.
  final Stream<List<int>> body;

  /// Gives the connection up without reading [body]; call it when the body
  /// is never going to be listened to. Harmless after the body ended.
  final void Function() close;
}
