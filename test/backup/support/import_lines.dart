import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/backup/domain/backup_format.dart';
import 'package:hilody/src/backup/domain/backup_rules.dart';

import 'rebuild.dart' show Row;

Row source(String uid, String kind, [Row more = const {}]) => {
  'uid': uid,
  'kind': kind,
  'name': uid,
  ...more,
};

Row song(String uid, String from, String locator, [Row more = const {}]) => {
  'uid': uid,
  'source': from,
  'locator': locator,
  'rel_path': locator,
  'title': 'T $uid',
  'title_sort': '',
  'language_detected': 0,
  'added_at': 100,
  'status': 'present',
  ...more,
};

Row playlist(String uid, [Row more = const {}]) => {
  'uid': uid,
  'name': uid,
  'description': '',
  'created_at': 1,
  'updated_at': 1,
  ...more,
};

Row entry(String uid, String list, String track, [Row more = const {}]) => {
  'uid': uid,
  'playlist': list,
  'track': track,
  'sort_key': 'a0',
  'added_at': 999,
  'updated_at': 999,
  ...more,
};

Row play(String uid, String track, [Row more = const {}]) => {
  'uid': uid,
  'track': track,
  'played_at': 500,
  'skipped': 0,
  ...more,
};

Row inLibrary(String track, int addedAt) => {
  'track': track,
  'added_at': addedAt,
};

Row saved(String uid, String from, String remoteId) => {
  'uid': uid,
  'kind': 'album',
  'source': from,
  'remote_id': remoteId,
  'snapshot_json': '{"title":"A"}',
  'saved_at': 1,
  'updated_at': 1,
};

Row savedSong(String item, String track, [int position = 0]) => {
  'item': item,
  'track': track,
  'position': position,
  'kept': 0,
  'added_at': 1,
};

/// The lines the reader would drop for a broken or missing field, or for a
/// parent that is not there.
int _unreadable(Map<BackupPart, List<Row>> parts) {
  final uids = <BackupPart, Set<Object?>>{};
  var dropped = 0;
  // Sources, then their songs, then what names them.
  const parents = [BackupPart.sources, BackupPart.tracks];
  for (final part in {...parents, ...BackupPart.values}) {
    for (final row in parts[part] ?? const <Row>[]) {
      final line = checkBackupLine(part, row, 1 << 40);
      final orphan = backupFields[part]!.entries.any(
        (f) =>
            f.value.required &&
            f.value.parent != null &&
            !(uids[f.value.parent]?.contains(row[f.key]) ?? false),
      );
      if (line == null || orphan) {
        dropped++;
      } else {
        (uids[part] ??= {}).add(line['uid']);
      }
    }
  }
  return dropped;
}

/// A backup file of hand-written lines. A line the reader drops tests nothing,
/// so a test that means to have some says how many in [dropped].
File backupOf(
  File file,
  Map<BackupPart, List<Row>> parts, {
  Map<String, List<int>> pictures = const {},
  int dropped = 0,
}) {
  expect(_unreadable(parts), dropped, reason: 'lines the reader drops');
  final archive = Archive();
  void add(String name, String text) {
    final bytes = utf8.encode(text);
    archive.addFile(ArchiveFile(name, bytes.length, bytes));
  }

  for (final MapEntry(key: part, value: lines) in parts.entries) {
    add(
      '${part.folder}/0001.ndjson',
      [for (final line in lines) '${jsonEncode(line)}\n'].join(),
    );
  }
  for (final MapEntry(key: key, value: bytes) in pictures.entries) {
    archive.addFile(ArchiveFile(backupCoverName(key), bytes.length, bytes));
  }
  add(
    backupManifestName,
    jsonEncode({
      'format': backupFormatName,
      'formatVersion': backupFormatVersion,
      'counts': {
        for (final MapEntry(key: part, value: lines) in parts.entries)
          part.folder: lines.length,
      },
    }),
  );
  return file..writeAsBytesSync(ZipEncoder().encodeBytes(archive));
}
