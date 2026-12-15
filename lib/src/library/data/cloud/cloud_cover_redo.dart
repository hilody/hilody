
import 'package:drift/drift.dart';

import '../../../database/database.dart';
import '../../../foundation/async/cancel_token.dart';
import '../../../foundation/result.dart';
import '../../../storage/domain/cloud/storage_provider.dart';
import '../../domain/cloud/cloud_versions.dart';

typedef SaveCloudCover = Future<String> Function(Uint8List bytes);

class CloudCoverRedo {
  CloudCoverRedo(this.db, this.provider, this.save);
  final AppDatabase db;
  final StorageProvider provider;
  final SaveCloudCover save;

  /// Cache eviction invalidates only the affected cover pass.
  Future<void> evicted(String key) async {
    await db.customUpdate(
      "UPDATE tracks SET cover_scan_version=0 WHERE cover_key=? AND source_id IN (SELECT id FROM sources WHERE kind='webdav')",
      variables: [Variable(key)],
      updates: {db.tracks},
    );
  }

  Future<void> run(Track track, CancelToken cancel) async {
    final result = await provider.fetchCover(track.locator, cancel: cancel);
    if (cancel.isCancelled) return;
    switch (result) {
      case Err(:final error):
        throw error;
      case Ok(:final value):
        final key = value == null ? null : await save(value);
        if (cancel.isCancelled) return;
        await db.customUpdate(
          "UPDATE tracks SET cover_key=?,cover_scan_version=?,cover_error=NULL WHERE id=? AND locator=? AND revision IS ? AND status='present'",
          variables: [
            Variable<String>(key),
            Variable(cloudCoverVersion),
            Variable(track.id),
            Variable(track.locator),
            Variable<String>(track.revision),
          ],
          updates: {db.tracks},
        );
    }
  }
}
