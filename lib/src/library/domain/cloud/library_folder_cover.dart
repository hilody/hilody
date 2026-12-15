sealed class LibraryFolderCover {}

class InLibrary extends LibraryFolderCover {}

class InLibraryVia extends LibraryFolderCover {
  InLibraryVia(this.key);
  final String key;
}

class NoCover extends LibraryFolderCover {}

LibraryFolderCover coverOf(
  Set<String> liveKeys,
  String folderId,
  Iterable<String> trailIds,
) {
  if (liveKeys.contains(folderId)) return InLibrary();
  if (liveKeys.contains('')) return InLibraryVia('');
  for (final id in trailIds) {
    if (liveKeys.contains(id)) return InLibraryVia(id);
  }
  return NoCover();
}
