/// An immediate child directory. Its opaque id can be passed back to browse.
final class CloudFolder {
  const CloudFolder({
    required this.id,
    required this.name,
    this.folderCount,
    this.fileCount,
  });
  final String id;

  /// Never blank for a source with `songsDirectlyInFolder`: it is the only
  /// text the app has for the folder, and a blank one never replaces the stored
  /// name.
  final String name;

  /// Missing counts mean the server did not supply them.
  final int? folderCount;
  final int? fileCount;
}

final class CloudFolderPage {
  const CloudFolderPage({required this.folders, this.nextPageToken});
  final List<CloudFolder> folders;

  /// Null on the last page.
  final String? nextPageToken;
}
