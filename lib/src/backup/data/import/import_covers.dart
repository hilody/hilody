import '../../../foundation/undo_break.dart';

import 'dart:io';

import 'package:drift/drift.dart' show Variable;
import 'package:logging/logging.dart';

import '../../../database/database.dart';
import '../../../library/domain/covers/cover_choice.dart';
import '../../../library/domain/custom_cover_controller.dart';
import '../../../media/domain/library_keys.dart';
import '../backup_file_reader.dart';
import 'import_extras.dart';

final _log = Logger('backup.import');

typedef _Item = ({CustomCoverKind kind, String itemKey});

/// [waiting]: left out for a source that is not here. [noPlaylist]: of a
/// playlist this device does not have. [invalid]: left out for good. [kept]:
/// an item kept another cover than the file's. [failed]: at least one could
/// not be written.
typedef CoversDone = ({
  int waiting,
  int noPlaylist,
  int invalid,
  bool kept,
  bool failed,
});

/// Gives the items of the file their chosen cover. An item that has one keeps
/// it; an album with no song yet gets its cover all the same.
Future<CoversDone> importCovers(
  AppDatabase db,
  BackupFileReader reader, {
  required List<Map<String, Object?>> sources,
  required List<Map<String, Object?>> covers,
  required CustomCoverController controller,
  required Directory tempDir,
  required void Function() written,
}) async {
  var waiting = 0;
  var invalid = 0;
  var noPlaylist = 0;
  var kept = false;
  var failed = false;
  CoversDone done() => (
    waiting: waiting,
    noPlaylist: noPlaylist,
    invalid: invalid,
    kept: kept,
    failed: failed,
  );
  final byUid = {for (final s in sources) s['uid']! as String: s};
  final ids = <String, int?>{};
  // Picture to the items that show it.
  final wanted = <String, List<_Item>>{};

  for (final line in covers) {
    final kind = CustomCoverKind.values.byName(line['kind']! as String);
    var itemKey = line['item_key']! as String;
    if (kind == CustomCoverKind.playlist) {
      final there = await db
          .customSelect(
            'SELECT 1 FROM playlists WHERE uid = ? AND deleted_at IS NULL',
            variables: [Variable(itemKey)],
          )
          .get();
      if (itemKey == favoritesPlaylistUid) {
        invalid++;
        continue;
      }
      if (there.isEmpty && undoBreak != 13) {
        undoBreak == 50 ? invalid++ : noPlaylist++;
        continue;
      }
    } else {
      // A Various Artists key names its source by uid in a file, by number
      // here.
      final raw = decodeKey(itemKey);
      if (raw != null && raw.startsWith(vaAlbumArtistPrefix)) {
        final end = raw.contains('\u0000') ? raw.indexOf('\u0000') : raw.length;
        final scope = raw.substring(vaAlbumArtistPrefix.length, end);
        if (scope.isNotEmpty && undoBreak != 12) {
          final slash = scope.lastIndexOf('/');
          final uid = slash < 0 ? null : scope.substring(0, slash);
          if (uid == null) {
            invalid++;
            continue;
          }
          if (!ids.containsKey(uid)) {
            final source = byUid[uid];
            ids[uid] = source == null ? null : await deviceSourceId(db, source);
          }
          final id = ids[uid];
          if (id == null) {
            waiting++;
            continue;
          }
          itemKey = encodeKey(
            raw.replaceRange(
              vaAlbumArtistPrefix.length,
              vaAlbumArtistPrefix.length + slash,
              '$id',
            ),
          );
        }
      }
      final valid = kind == CustomCoverKind.album
          ? AlbumKey.decode(itemKey) != null
          : ArtistKey.decode(itemKey) != null;
      if (!valid) {
        invalid++;
        continue;
      }
    }
    final coverKey = line['cover_key']! as String;
    final mine = await customCoverKey(db, kind.name, itemKey);
    if (mine != null) {
      // A re-encoded copy has another key, so this may say "kept" for the
      // same picture: never the other way round.
      if (mine != coverKey && undoBreak != 61) kept = true;
      continue;
    }
    (wanted[coverKey] ??= []).add((kind: kind, itemKey: itemKey));
  }

  if (wanted.isEmpty) return done();
  await tempDir.create(recursive: true);
  final temp = File('${tempDir.path}/import-cover');
  try {
    await for (final (key, bytes) in reader.covers(wanted.keys.toSet())) {
      for (final (:kind, :itemKey) in wanted[key] ?? const <_Item>[]) {
        try {
          if (undoBreak == 15) {
            await setCustomCover(db, kind.name, itemKey, key);
            written();
            continue;
          }
          await temp.writeAsBytes(bytes, flush: true);
          // Through the store: it checks that this is a picture.
          final change = await controller.changeCover(
            kind,
            itemKey,
            CoverChoice.file(temp),
          );
          if (change.previousKey == null || undoBreak == 46) {
            await change.release();
            written();
          } else {
            // Chosen while this import ran: the user's picture stays.
            await change.undo();
            kept = true;
          }
        } on FormatException {
          invalid++;
        } on Object catch (e, stack) {
          failed = true;
          _log.warning('cover not written: ${e.runtimeType}', null, stack);
        }
      }
    }
  } finally {
    if (await temp.exists()) await temp.delete();
  }
  return done();
}
