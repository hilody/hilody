import 'dart:convert';

import '../../../storage/domain/cloud/scan_capabilities.dart';

String? moveSignal(MoveKey key, String? revision, String locator) {
  if (revision == null) return null;
  try {
    final tuple = jsonDecode(revision);
    if (tuple is! List || tuple.length != 4) return null;
    final id = tuple[0], size = tuple[1], etag = tuple[2];
    if (key == MoveKey.none) {
      final name = locator.substring(locator.lastIndexOf('/') + 1);
      return size is int && name.isNotEmpty ? jsonEncode([size, name]) : null;
    }
    if (key == MoveKey.fileId) return id is String && id.isNotEmpty ? id : null;
    return size is int && etag is String && etag.isNotEmpty
        ? jsonEncode([size, etag])
        : null;
  } on FormatException {
    return null;
  }
}

/// A second candidate permanently disqualifies this signal.
class MoveIndex<T extends Object> {
  final _entries = <String, T?>{};
  void add(String? key, T value) {
    if (key != null) _entries[key] = _entries.containsKey(key) ? null : value;
  }

  T? unique(String? key) => _entries[key];
}
