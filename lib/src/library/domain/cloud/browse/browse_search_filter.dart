import '../../../../foundation/path/posix_path.dart';
import '../../../../media/domain/library_keys.dart';
import 'browse_result.dart';

/// Folders and files matching a local session search query.
final class FolderSearchHits {
  const FolderSearchHits({required this.folders, required this.files});

  final List<BrowsedFolder> folders;
  final List<BrowsedFile> files;
}

/// Filters folders and files already listed in the current browse session by
/// name, folding case and diacritics via [searchForm].
///
/// Preserves input order and skips duplicate folder ids or file locators.
/// Returns empty lists when [query] is blank.
FolderSearchHits filterListedFolderEntries({
  required Iterable<BrowsedFolder> folders,
  required Iterable<BrowsedFile> files,
  required String query,
}) {
  final needle = searchForm(query);
  if (needle.isEmpty) {
    return const FolderSearchHits(folders: [], files: []);
  }

  final matchedFolders = <BrowsedFolder>[];
  final seenFolders = <String>{};
  for (final entry in folders) {
    if (!seenFolders.add(entry.folder.id)) continue;
    if (searchForm(entry.folder.name).contains(needle)) {
      matchedFolders.add(entry);
    }
  }

  final matchedFiles = <BrowsedFile>[];
  final seenFiles = <String>{};
  for (final entry in files) {
    if (!seenFiles.add(entry.item.locator)) continue;
    final path = entry.item.relPath.isEmpty
        ? entry.item.locator
        : entry.item.relPath;
    final fileName = path.substring(path.lastIndexOf('/') + 1);
    final stem = fileStemOf(path);
    if (searchForm(entry.title).contains(needle) ||
        searchForm(fileName).contains(needle) ||
        searchForm(stem).contains(needle)) {
      matchedFiles.add(entry);
    }
  }

  return FolderSearchHits(folders: matchedFolders, files: matchedFiles);
}

/// The files of [hits] under [folderId], by their locator. No folder is kept.
FolderSearchHits hitsInFolder(FolderSearchHits hits, String folderId) =>
    FolderSearchHits(
      folders: const [],
      files: [
        for (final file in hits.files)
          if (file.item.locator.startsWith('$folderId/')) file,
      ],
    );

/// The matches among the entries listed in the session, then those of the
/// Library that are not [listed]. An entry listed before its tags were read
/// takes those of its [library] row.
List<BrowsedFile> withLibraryHits(
  List<BrowsedFile> listed,
  List<BrowsedFile> library,
) {
  final locators = {for (final file in listed) file.item.locator};
  final read = {
    for (final file in library)
      if (file.hasReadTags) file.item.locator: file,
  };
  BrowsedFile tagged(BrowsedFile file) {
    final row = file.hasReadTags ? null : read[file.item.locator];
    if (row == null) return file;
    return BrowsedFile(
      item: file.item,
      title: row.title,
      artist: row.artist,
      durationMs: row.durationMs,
      coverKey: row.coverKey,
      hasReadTags: true,
    );
  }

  return [
    ...listed.map(tagged),
    for (final file in library)
      if (!locators.contains(file.item.locator)) file,
  ];
}
