import '../cloud_folder.dart';
import 'cloud_cards.dart';

/// Per-request deadline for interactive cloud browse calls. Stays under
/// `AccountBrowseRunner.defaultTimeout` (10 s) so a long host rate-limit pause
/// surfaces as `rateLimited` before the runner cancels with `timeout`.
const cloudBrowseRequestDeadline = Duration(seconds: 9);

/// One page of browsed items. [nextPageToken] is null on the last page.
final class BrowsePage<T> {
  const BrowsePage({required this.items, this.nextPageToken});

  final List<T> items;
  final String? nextPageToken;
}

/// One directory level: immediate child folders and audio files.
final class FolderBrowsePage {
  const FolderBrowsePage({
    required this.folders,
    required this.files,
    this.nextPageToken,
  });

  final List<CloudFolder> folders;
  final List<CloudSongItem> files;
  final String? nextPageToken;
}
