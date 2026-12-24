sealed class ScanScope {
  const ScanScope();
}

/// Exact library roots. The empty string selects the entire account.
final class LibraryFolders extends ScanScope {
  LibraryFolders(Iterable<String> keys) : keys = Set.unmodifiable(keys);
  final Set<String> keys;
}
