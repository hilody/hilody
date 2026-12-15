import 'dart:convert';

import 'package:collection/collection.dart';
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
    // Four parameters per upsert row, below SQLite's legacy 999 limit.
    for (final paths in listed.slices(200)) {
      final rows = await db
          .customSelect(
            'SELECT t.id,t.locator,d.lrc_locator,d.lrc_revision,d.cover_src '
            'FROM tracks t LEFT JOIN track_details d ON d.track_id=t.id '
            "WHERE t.source_id=? AND t.status='present' AND t.locator IN (${List.filled(paths.length, '?').join(',')})",
            variables: [
              Variable(sourceId),
              for (final path in paths) Variable(path),
            ],
          )
          .get();
      final changes = <Variable>[];
      final reset = <int>[];
      for (final row in rows) {
        final path = row.read<String>('locator');
        final lyric = _files[davDirectory(path)]?['${_stem(path)}.lrc'];
        final revision = lyric == null ? null : remoteRevision(lyric);
        final image = cover(path, 32 * 1024 * 1024);
        final art = image == null
            ? null
            : jsonEncode([image.locator, remoteRevision(image)]);
        final changed = art != row.readNullable<String>('cover_src');
        if (!changed &&
            lyric?.locator == row.readNullable<String>('lrc_locator') &&
            revision == row.readNullable<String>('lrc_revision')) {
          continue;
        }
        final id = row.read<int>('id');
        changes.addAll([
          Variable(id),
          Variable<String>(lyric?.locator),
          Variable<String>(revision),
          Variable<String>(art),
        ]);
        if (changed) reset.add(id);
      }
      if (changes.isEmpty) continue;
      final values = List.filled(changes.length ~/ 4, '(?,?,?,?)').join(',');
      await db.customUpdate(
        'INSERT INTO track_details(track_id,lrc_locator,lrc_revision,cover_src) VALUES $values '
        'ON CONFLICT(track_id) DO UPDATE SET lrc_locator=excluded.lrc_locator,'
        'lrc_revision=excluded.lrc_revision,cover_src=excluded.cover_src',
        variables: changes,
        updates: {db.trackDetails},
      );
      if (reset.isNotEmpty) {
        await (db.update(db.tracks)..where((t) => t.id.isIn(reset))).write(
          const TracksCompanion(
            coverScanVersion: Value(0),
            coverKey: Value(null),
          ),
        );
      }
    }
  }

  // Older rows store just the relative path. A JSON pair also identifies
  // replacements that keep the same filename.
  static String coverPath(String source) {
    if (source.startsWith('["')) {
      try {
        if (jsonDecode(source) case [final String path, _]) return path;
      } on FormatException {
        // A legacy locator may itself start with a bracket.
      }
    }
    return source;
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
