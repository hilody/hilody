import '../../foundation/async/download_progress.dart';
import 'romanizer.dart';

/// Reason a dictionary download, verification, or load failed.
enum DictErrorKind {
  network,
  checksum,
  signature,
  storage,
  corrupt,
  loadFailed,
  cancelled,
  unknown,
}

/// Availability state of one language's on-device romanizer dictionary.
sealed class DictStatus {
  const DictStatus();
}

/// Dictionary is not installed on disk.
final class DictNotDownloaded extends DictStatus {
  const DictNotDownloaded({this.estimatedSizeBytes});

  /// Approximate download size in bytes from the catalog, if known.
  final int? estimatedSizeBytes;

  @override
  bool operator ==(Object other) =>
      other is DictNotDownloaded &&
      other.estimatedSizeBytes == estimatedSizeBytes;

  @override
  int get hashCode => Object.hash(DictNotDownloaded, estimatedSizeBytes);

  @override
  String toString() =>
      'DictNotDownloaded(estimatedSizeBytes: $estimatedSizeBytes)';
}

/// Dictionary is currently downloading or unpacking.
final class DictDownloading extends DictStatus {
  const DictDownloading([this.progress = const DownloadProgress.waiting()]);

  final DownloadProgress progress;

  @override
  bool operator ==(Object other) =>
      other is DictDownloading && other.progress == progress;

  @override
  int get hashCode => Object.hash(DictDownloading, progress);

  @override
  String toString() =>
      'DictDownloading(${progress.stage.name} ${progress.received})';
}

/// Dictionary is installed on disk and ready to load.
final class DictDownloaded extends DictStatus {
  const DictDownloaded({required this.sizeBytes, this.version});

  /// Installed size in bytes.
  final int sizeBytes;

  /// Installed dictionary revision / hash tag, when known.
  final String? version;

  @override
  bool operator ==(Object other) =>
      other is DictDownloaded &&
      other.sizeBytes == sizeBytes &&
      other.version == version;

  @override
  int get hashCode => Object.hash(DictDownloaded, sizeBytes, version);

  @override
  String toString() =>
      'DictDownloaded(sizeBytes: $sizeBytes, version: $version)';
}

/// Dictionary download, verification, or loading failed.
final class DictError extends DictStatus {
  const DictError(this.kind);

  final DictErrorKind kind;

  @override
  bool operator ==(Object other) => other is DictError && other.kind == kind;

  @override
  int get hashCode => Object.hash(DictError, kind);

  @override
  String toString() => 'DictError($kind)';
}

/// Contract for querying and managing on-device dictionaries per language.
///
/// [download] and [remove] never throw or complete with an error. They report
/// failures through [DictError] on [watch]. While either operation is running
/// for a language, further calls to either for that language do nothing.
abstract interface class DictCatalog {
  /// Current status of [lang]'s dictionary.
  DictStatus statusOf(ReadingLang lang);

  /// Stream of status updates for [lang]'s dictionary.
  Stream<DictStatus> watch(ReadingLang lang);

  /// Downloads and installs the dictionary for [lang]. True when it was
  /// cancelled, so the state it left behind is not a new failure.
  Future<bool> download(ReadingLang lang);

  /// Cancels an active download for [lang], if any.
  Future<void> cancel(ReadingLang lang);

  /// Deletes the installed dictionary for [lang], if present.
  Future<void> remove(ReadingLang lang);
}
