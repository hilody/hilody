import 'dart:convert';

import 'package:hilody_source_api/hilody_source_api.dart';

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
