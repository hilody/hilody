import 'dart:convert';

import 'remote_entry.dart';

/// Keep both move signals even if a later probe changes capabilities.
String encodeRemoteRevision(RemoteEntry entry) => jsonEncode([
  entry.fileId,
  entry.size,
  entry.etag,
  entry.modifiedAt?.millisecondsSinceEpoch,
]);
