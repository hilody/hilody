import 'scan_capabilities.dart';
import 'scan_scope.dart';

final class FolderCursor {
  const FolderCursor({this.rootEtag, required this.gen, required this.fullAt});
  final String? rootEtag;
  final int gen;
  final DateTime fullAt;

  Map<String, Object?> toJson() => {
    'rootEtag': rootEtag,
    'gen': gen,
    'fullAt': fullAt.toUtc().toIso8601String(),
  };

  factory FolderCursor.fromJson(Map<String, dynamic> json) => FolderCursor(
    rootEtag: json['rootEtag'] as String?,
    gen: json['gen'] as int,
    fullAt: DateTime.parse(json['fullAt'] as String),
  );
}

/// Device-local checkpoints. A missing key requires a full listing of that root.
final class ScanCursor {
  ScanCursor({required this.caps, required Map<String, FolderCursor> folders})
    : folders = Map.unmodifiable(folders);
  static const version = 2;
  final ScanCapabilities caps;
  final Map<String, FolderCursor> folders;

  Map<String, Object> toJson() => {
    'v': version,
    'caps': caps.toJson(),
    'folders': folders.map((key, value) => MapEntry(key, value.toJson())),
  };

  /// Drop removed roots before interpreting their checkpoint data.
  factory ScanCursor.fromJson(
    Map<String, dynamic> json, {
    required LibraryFolders scope,
  }) {
    if (json['v'] != version) {
      throw const FormatException('Unsupported scan cursor version');
    }
    final stored = json['folders'] as Map<String, dynamic>;
    return ScanCursor(
      caps: ScanCapabilities.fromJson(json['caps'] as Map<String, dynamic>),
      folders: {
        for (final key in scope.keys)
          if (stored.containsKey(key))
            key: FolderCursor.fromJson(stored[key] as Map<String, dynamic>),
      },
    );
  }
}
