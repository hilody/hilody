/// An immediate child directory. Its opaque id can be passed back to browse.
final class CloudFolder {
  const CloudFolder({
    required this.id,
    required this.name,
    this.folderCount,
    this.fileCount,
  });
  final String id;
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
