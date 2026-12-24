import 'remote_entry.dart';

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

/// Lets a listing skip a folder that did not change.
abstract interface class ScanBranchState implements ScanStateReader {
  /// True certifies that every known track under this folder is still there
  /// and was marked as seen for this generation.
  Future<bool> retainPresentTree(String key, int gen);

  /// Null when the children of this folder are not known on resume.
  Future<List<String>?> listedChildren(String key, int gen);
}

/// The state the app's scan passes in. Every requested root was already
/// probed, so a listing does not probe it again.
abstract interface class ProbedScanState implements ScanBranchState {
  /// Reports a file next to the songs that can hold their lyrics or cover.
  void recordSidecar(RemoteEntry entry);
}
