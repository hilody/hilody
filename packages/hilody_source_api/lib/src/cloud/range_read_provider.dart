import '../cancel_token.dart';
import 'scan_capabilities.dart';
import 'storage_provider.dart';

/// Optional, for a source that scans: tags and covers are read in small ranges
/// anywhere in a file. Without it the app reads one prefix of each file.
abstract interface class RangeReadProvider implements StorageProvider {
  /// What the server can do. [stored], from an earlier pass, is used when this
  /// provider has not measured yet. Throws [SourceError].
  Future<ScanCapabilities> capabilities(
    CancelToken cancel, {
    ScanCapabilities? stored,
  });
}
