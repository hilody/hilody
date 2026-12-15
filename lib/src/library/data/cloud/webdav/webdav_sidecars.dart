import 'package:drift/drift.dart';

import '../../../../database/database.dart';
import '../../../../storage/domain/cloud/remote_entry.dart';
import '../../../domain/cloud/remote_revision.dart';

String davDirectory(String path) {
  final i = path.lastIndexOf('/');
  return i < 0 ? '' : path.substring(0, i);
}

/// Populate during listing. Resolve after the last batch so the XML order
/// does not affect matches, including a sidecar listed after its track.
final class WebDavSidecars {
  final _files = <String, Map<String, RemoteEntry>>{};
  void add(RemoteEntry entry) {
    final folder = davDirectory(entry.locator);
    (_files[folder] ??= {})[entry.name.toLowerCase()] = entry;
  }

  String _stem(String locator) {
    final base = locator.split('/').last;
    final dot = base.lastIndexOf('.');
    return (dot < 0 ? base : base.substring(0, dot)).toLowerCase();
  }

  Future<void> persist(AppDatabase db, int sourceId, Set<String> listed) async {
    if (listed.isEmpty) return;
    final rows = await db
        .customSelect(
          'SELECT t.id,t.locator,d.lrc_locator,d.lrc_revision,d.cover_src '
          'FROM tracks t LEFT JOIN track_details d ON d.track_id=t.id '
          "WHERE t.source_id=? AND t.status='present'",
          variables: [Variable(sourceId)],
        )
        .get();
    for (final row in rows) {
      final path = row.read<String>('locator');
      if (!listed.contains(path)) continue;
      final lyric = _files[davDirectory(path)]?['${_stem(path)}.lrc'];
      final revision = lyric == null ? null : remoteRevision(lyric);
      final art = cover(path, 32 * 1024 * 1024)?.locator;
      final changed = art != row.readNullable<String>('cover_src');
      if (!changed &&
          lyric?.locator == row.readNullable<String>('lrc_locator') &&
          revision == row.readNullable<String>('lrc_revision')) {
        continue;
      }
      final id = row.read<int>('id');
      await upsertTrackDetails(
        db,
        TrackDetailsCompanion(
          trackId: Value(id),
          lrcLocator: Value(lyric?.locator),
          lrcRevision: Value(revision),
          coverSrc: Value(art),
        ),
      );
      if (changed) {
        await db.customUpdate(
          'UPDATE tracks SET cover_scan_version=0 WHERE id=?',
          variables: [Variable(id)],
          updates: {db.tracks},
        );
      }
    }
  }

  String? lyrics(String locator) =>
      _files[davDirectory(locator)]?['${_stem(locator)}.lrc']?.locator;
  RemoteEntry? cover(String locator, int limit) {
    final files = _files[davDirectory(locator)];
    if (files == null) return null;
    for (final stem in [_stem(locator), 'cover', 'folder', 'front']) {
      for (final ext in ['jpg', 'jpeg', 'png']) {
        final entry = files['$stem.$ext'];
        if (entry != null && (entry.size ?? 0) <= limit) return entry;
      }
    }
    return null;
  }
}
