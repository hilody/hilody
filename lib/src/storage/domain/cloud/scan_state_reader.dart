/// Directory state persisted by the scan engine for one account.
final class ScanNode {
  const ScanNode({required this.key, required this.gen, this.etag});
  final String key;
  final int gen;
  final String? etag;
}

abstract interface class ScanStateReader {
  Future<ScanNode?> readNode(String key);
}
