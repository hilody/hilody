import 'dart:typed_data';

import '../cancel_token.dart';
import '../net/source_http_types.dart';
import '../net/source_priority.dart';
import '../result.dart';
import 'cloud_folder.dart';
import 'connection_result.dart';
import 'source_error.dart';

/// An authenticated source account. Locators are opaque to callers.
abstract interface class StorageProvider {
  Future<Result<ConnectionResult, SourceError>> connect({
    required CancelToken cancel,
  });

  /// Byte offsets are inclusive. Omit the end to read through EOF.
  ///
  /// - `Ok` has status 200 or 206, nothing else.
  /// - 206: the body is exactly the asked range, cut at the end of the file
  ///   when [endInclusive] is past it, with `Content-Range: bytes a-b/total`
  ///   (`b` is the last byte sent). An HTTP source hands on what the server
  ///   sent, so a caller still checks the header.
  /// - 200: the server ignored the range. The body is the whole file from byte
  ///   0, also when [start] > 0. `Content-Length` can be missing.
  /// - [start] at or past the end: `Err(SourceError(SourceErrorKind.protocol,
  ///   statusCode: 416))`, or a 200 as above.
  /// - The request asks for no compression. A caller that still sees a
  ///   `Content-Encoding` other than `identity` must refuse the body.
  /// - A source that does not use HTTP builds the same status and headers
  ///   itself.
  Future<Result<SourceStreamResponse, SourceError>> openRange(
    String locator, {
    required int start,
    int? endInclusive,
    SourcePriority priority = SourcePriority.playback,
    required CancelToken cancel,
  });

  Future<Result<Uint8List?, SourceError>> fetchCover(
    String locator, {
    required CancelToken cancel,
  });
  Future<Result<String?, SourceError>> fetchLyrics(
    String locator, {
    required CancelToken cancel,
  });

  /// Pass null for the account root.
  Future<Result<CloudFolderPage, SourceError>> browseFolders(
    String? folderId, {
    String? pageToken,
    required CancelToken cancel,
  });
}
