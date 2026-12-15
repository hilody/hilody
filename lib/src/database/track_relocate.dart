import 'package:drift/drift.dart';

sealed class RelocationResult {
  const RelocationResult();
}

final class Relocated extends RelocationResult {
  const Relocated();
}

final class Collision extends RelocationResult {
  const Collision(this.otherId);
  final int otherId;
}

/// Move the track and its sidecar without replacing its identity or children.
Future<RelocationResult> relocateTrack(
  DatabaseConnectionUser db,
  int sourceId,
  int trackId,
  String newLocator,
  String newRelPath,
  int now,
) => db.transaction(() async {
  final old = await db
      .customSelect(
        'SELECT locator FROM tracks WHERE source_id=? AND id=?',
        variables: [Variable(sourceId), Variable(trackId)],
      )
      .getSingle();
  final other = await db
      .customSelect(
        'SELECT id FROM tracks WHERE source_id=? AND locator=? AND id<>?',
        variables: [
          Variable(sourceId),
          Variable(newLocator),
          Variable(trackId),
        ],
      )
      .getSingleOrNull();
  if (other != null) {
    return Collision(other.read<int>('id'));
  }
  await db.customStatement(
    'UPDATE tracks SET locator=?,rel_path=?,updated_at=? WHERE id=?',
    [newLocator, newRelPath, now, trackId],
  );
  final details = await db
      .customSelect(
        'SELECT lrc_locator FROM track_details WHERE track_id=?',
        variables: [Variable(trackId)],
      )
      .getSingleOrNull();
  final lrc = details?.readNullable<String>('lrc_locator');
  if (lrc != null) {
    final previous = old.read<String>('locator');
    String stem(String path) {
      final dot = path.lastIndexOf('.');
      return dot > path.lastIndexOf('/') ? path.substring(0, dot) : path;
    }

    final oldStem = stem(previous);
    final moved = lrc.startsWith('$oldStem.')
        ? stem(newLocator) + lrc.substring(oldStem.length)
        : newLocator.substring(0, newLocator.lastIndexOf('/') + 1) +
              lrc.split('/').last;
    await db.customStatement(
      'UPDATE track_details SET lrc_locator=? WHERE track_id=?',
      [moved, trackId],
    );
  }
  db.notifyUpdates({
    const TableUpdate('tracks'),
    const TableUpdate('track_details'),
  });
  return const Relocated();
});
