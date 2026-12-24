/// One audio file from a listing, before tag enrichment.
final class RemoteEntry {
  const RemoteEntry({
    required this.locator,
    required this.name,
    this.size,
    this.etag,
    this.fileId,
    this.modifiedAt,
  });
  final String locator;
  final String name;
  final int? size;
  final String? etag;
  final String? fileId;
  final DateTime? modifiedAt;
}
