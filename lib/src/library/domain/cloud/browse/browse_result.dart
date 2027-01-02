import 'package:hilody_source_api/hilody_source_api.dart';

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

/// How many pages with nothing one load reads before it stops and leaves the
/// rest to the user.
const maxEmptyPages = 20;

/// Reads on from [from] while a page brings nothing but a new token, as a
/// source that walks message ids often does. Stops at a page with content, at
/// the last page and at a failure; a cancelled call answers one. What [read]
/// throws becomes a failure through [failed].
///
/// `asked` is the token of the answered page, so a retry goes on from there.
/// `looped`: the source handed a token back again, so its token leads nowhere.
/// `capped`: it stopped after [maxEmptyPages]; the answered token goes on.
Future<({BrowseResult<T> result, String? asked, bool looped, bool capped})>
readPastEmptyPages<T>({
  String? from,
  required Future<BrowseResult<T>> Function(String? pageToken) read,
  required bool Function(T page) isEmpty,
  required String? Function(T page) next,
  required SourceError Function(Object error) failed,
}) async {
  final seen = <String>{?from};
  var token = from;
  for (var pages = 1; ; pages++) {
    BrowseResult<T> result;
    try {
      result = await read(token);
    } catch (error) {
      result = BrowseFailure(failed(error));
    }
    if (result case BrowseItems(:final value) when isEmpty(value)) {
      final following = next(value);
      if (following != null) {
        if (!seen.add(following)) {
          return (result: result, asked: token, looped: true, capped: false);
        }
        if (pages >= maxEmptyPages) {
          return (result: result, asked: token, looped: false, capped: true);
        }
        token = following;
        continue;
      }
    }
    return (result: result, asked: token, looped: false, capped: false);
  }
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

/// Result of a folder search, either made on the device from session entries
/// and Library songs or returned from server-side search.
final class FolderBrowseSearchResult {
  const FolderBrowseSearchResult({
    required this.folders,
    required this.files,
    required this.isLocalFilter,
    this.libraryFiles = const [],
    this.nextPageToken,
    this.serverError,
  });

  final List<BrowsedFolder> folders;
  final List<BrowsedFile> files;
  final bool isLocalFilter;

  /// The matches read from the Library, a part of [files].
  final List<BrowsedFile> libraryFiles;
  final String? nextPageToken;

  /// Why the server that searches did not answer; [isLocalFilter] then.
  final SourceError? serverError;
}
