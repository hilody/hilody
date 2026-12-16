import '../../../../storage/domain/cloud/browse/cloud_cards.dart';
import '../../../../storage/domain/cloud/cloud_folder.dart';
import '../../../../storage/domain/cloud/source_error.dart';
import '../library_folder_cover.dart';

/// Outcome of a cloud browse call against the viewed account.
sealed class BrowseResult<T> {
  const BrowseResult();

  BrowseResult<U> map<U>(U Function(T value) transform) => switch (this) {
    BrowseItems<T>(:final value) => BrowseItems<U>(transform(value)),
    BrowseFailure<T>(:final error) => BrowseFailure<U>(error),
    BrowseOffline<T>() => BrowseOffline<U>(),
  };
}

final class BrowseItems<T> extends BrowseResult<T> {
  const BrowseItems(this.value);

  final T value;
}

final class BrowseFailure<T> extends BrowseResult<T> {
  const BrowseFailure(this.error);

  final SourceError error;
}

final class BrowseOffline<T> extends BrowseResult<T> {
  const BrowseOffline();
}

/// A browsed folder paired with its current library membership state.
final class BrowsedFolder {
  const BrowsedFolder({required this.folder, required this.cover});

  final CloudFolder folder;
  final LibraryFolderCover cover;
}

/// A browsed audio file with display metadata from scanned tags or file name.
final class BrowsedFile {
  const BrowsedFile({
    required this.item,
    required this.title,
    this.artist,
    this.durationMs,
    this.coverKey,
    this.hasReadTags = false,
  });

  final CloudSongItem item;
  final String title;
  final String? artist;
  final int? durationMs;
  final String? coverKey;
  final bool hasReadTags;
}

/// One page of a browsed folder level, decorated with library state and tags.
final class FolderBrowseLevel {
  const FolderBrowseLevel({
    required this.folders,
    required this.files,
    this.nextPageToken,
  });

  final List<BrowsedFolder> folders;
  final List<BrowsedFile> files;
  final String? nextPageToken;
}

/// Result of a folder search, either filtered locally from session entries or
/// returned from server-side search.
final class FolderBrowseSearchResult {
  const FolderBrowseSearchResult({
    required this.folders,
    required this.files,
    required this.isLocalFilter,
    this.nextPageToken,
  });

  final List<BrowsedFolder> folders;
  final List<BrowsedFile> files;
  final bool isLocalFilter;
  final String? nextPageToken;
}
