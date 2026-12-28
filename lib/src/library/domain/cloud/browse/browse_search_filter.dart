import '../../../../foundation/path/posix_path.dart';
import '../../../../media/domain/library_keys.dart';
import 'browse_result.dart';

/// Folders and files matching a local session search query.
final class FolderSearchHits {
  const FolderSearchHits({required this.folders, required this.files});

  final List<BrowsedFolder> folders;
  final List<BrowsedFile> files;
}

/// Filters folders and files (listed in the browse session or read from the
/// Library) by name, folding case and diacritics via [searchForm].
///
/// Preserves input order and skips duplicate folder ids or file locators; of
/// two files with one locator the first that matches is kept.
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
    if (seenFiles.contains(entry.item.locator)) continue;
    final path = entry.item.relPath.isEmpty
        ? entry.item.locator
        : entry.item.relPath;
    final fileName = path.substring(path.lastIndexOf('/') + 1);
    final stem = fileStemOf(path);
    if (searchForm(entry.title).contains(needle) ||
        searchForm(fileName).contains(needle) ||
        searchForm(stem).contains(needle)) {
      seenFiles.add(entry.item.locator);
      matchedFiles.add(entry);
    }
  }

  return FolderSearchHits(folders: matchedFolders, files: matchedFiles);
}
