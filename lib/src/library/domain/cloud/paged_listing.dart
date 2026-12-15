import 'dart:convert';

import '../../../storage/domain/cloud/scan_cursor.dart';
import '../../../storage/domain/cloud/scan_scope.dart';

ScanCursor? readCursor(String? raw, LibraryFolders live) {
  if (raw == null) return null;
  try {
    final data = jsonDecode(raw) as Map<String, dynamic>;
    final partial = (data['partial'] as List?) ?? [];
    return ScanCursor.fromJson(
      data,
      scope: LibraryFolders(live.keys.where((key) => !partial.contains(key))),
    );
  } on FormatException {
    return null;
  } on TypeError {
    return null;
  } on ArgumentError {
    return null;
  }
}
