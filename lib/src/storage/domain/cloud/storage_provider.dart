import 'dart:typed_data';

import '../../../foundation/async/cancel_token.dart';
import '../../../foundation/result.dart';
import '../net/source_http_types.dart';
import '../net/source_priority.dart';
import 'cloud_folder.dart';
import 'connection_result.dart';
import 'source_error.dart';

/// An authenticated source account. Locators are opaque to callers.
abstract interface class StorageProvider {
  Future<Result<ConnectionResult, SourceError>> connect({
    required CancelToken cancel,
  });

  /// Byte offsets are inclusive. Omit the end to read through EOF.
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
