import '../../../../foundation/async/cancel_token.dart';
import '../../../../foundation/result.dart';
import '../source_error.dart';
import 'browse_page.dart';

/// Capability for browsing a hierarchical folder tree on a cloud account.
abstract interface class FolderCloudBrowse {
  bool get supportsServerSearch;

  /// Lists immediate child folders and audio files under [folderId].
  /// Pass null for the account root.
  Future<Result<FolderBrowsePage, SourceError>> level(
    String? folderId, {
    String? pageToken,
    required CancelToken cancel,
  });

  /// Searches folders and files on the server.
  /// Callers must check [supportsServerSearch] first.
  Future<Result<FolderBrowsePage, SourceError>> searchFolders(
    String query, {
    String? pageToken,
    required CancelToken cancel,
  });
}
