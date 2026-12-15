import 'dart:convert';

import '../../../storage/domain/cloud/remote_entry.dart';

/// Keep both move signals even if a later probe changes capabilities.
String remoteRevision(RemoteEntry e) => jsonEncode([
  e.fileId,
  e.size,
  e.etag,
  e.modifiedAt?.millisecondsSinceEpoch,
]);
