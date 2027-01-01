import '../../foundation/undo_break.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import '../../database/row_uids.dart';
import '../../media/domain/cover_files.dart';
import '../../plugins/domain/package/package_problem.dart';
import '../../plugins/domain/package/zip_entry_names.dart';
import '../../plugins/domain/package/zip_reader.dart';
import '../domain/backup_format.dart';
import '../domain/backup_import.dart';
import '../domain/backup_rules.dart';

/// Reads and checks a backup file, each call on an isolate of its own that
/// ends with it. Both calls read and check the whole file the same way.
///
/// Every failure is a [BackupException]; none holds text from the file or a
/// path.
class BackupFileReader {
  BackupFileReader(
    this.file, {
    this.limits = const BackupLimits(),
    DateTime? now,
    @visibleForTesting this.onSpawn,
  }) : _now = (now ?? DateTime.now()).millisecondsSinceEpoch;

  /// A copy of the app, see `copyBackup`.
  final File file;
  final BackupLimits limits;
  final int _now;
  final void Function(Isolate isolate)? onSpawn;

  /// What the file holds.
  Future<BackupSummary> inspect() async =>
      await _run(const _Want()).last as BackupSummary;

  /// The checked lines: `sources`, `tracks`, `library_tracks`, then the other
  /// parts in [BackupPart] order, and `plays` last. The next batch is read once
  /// the last one is taken. A fault found late ends the stream with an error
  /// after earlier batches, so the caller writes in a transaction it can undo.
  Stream<BackupBatch> batches() => batchesOf(BackupPart.values.toSet());

  /// [batches] of [parts] only, for a file [inspect] already passed: it ends
  /// after the last of [parts] and unpacks no picture.
  Stream<BackupBatch> batchesOf(Set<BackupPart> parts) =>
      _run(_Want(parts: parts))
          .where((m) => m is BackupBatch)
          .cast<BackupBatch>();

  /// The pictures of [keys] the file has, one at a time.
  Stream<(String, Uint8List)> covers(Set<String> keys) =>
      _run(_Want(covers: keys))
          .where((m) => m is (String, Uint8List))
          .cast<(String, Uint8List)>();

  Stream<Object> _run(_Want want) async* {
    final port = ReceivePort();
    final replies = StreamIterator<Object?>(port);
    Isolate? isolate;
    try {
      try {
        isolate = await Isolate.spawn(
          _work,
          (port.sendPort, file.path, limits, _now, want, undoBreak),
          // Without these a dead isolate would leave the caller, and the
          // transaction around it, waiting for ever.
          onExit: port.sendPort,
          onError: port.sendPort,
        );
      } on IsolateSpawnException {
        throw const BackupUnreadable('the reader did not start');
      }
      onSpawn?.call(isolate);
      while (true) {
        final message = await replies.moveNext() ? replies.current : null;
        switch (message) {
          case ('item', final Object item, final SendPort taken):
            yield item;
            taken.send(null);
          case ('done', final BackupSummary summary):
            yield summary;
            return;
          case ('error', final BackupException error):
            throw error;
          default:
            // The message of an uncaught error may quote the file.
            throw const BackupUnreadable('the reader stopped');
        }
      }
    } finally {
      isolate?.kill(priority: Isolate.immediate);
      port.close();
    }
  }
}

/// What the isolate hands over besides the summary.
class _Want {
  const _Want({this.parts = const {}, this.covers});

  final Set<BackupPart> parts;

  /// When set, these pictures and no lines.
  final Set<String>? covers;
}

Future<void> _work(
  (SendPort, String, BackupLimits, int, _Want, int) start,
) async {
  final (replies, path, limits, now, want, broken) = start;
  undoBreak = broken;
  final inbox = ReceivePort();
  final taken = StreamIterator<Object?>(inbox);
  try {
    final reading = _Reading(limits, now);
    final items = switch (want.covers) {
      final Set<String> keys => reading.covers(File(path), keys),
      null =>
        reading
            .read(File(path), want.parts)
            .where((b) => want.parts.contains(b.part)),
    };
    for (final Object item in items) {
      replies.send(('item', item, inbox.sendPort));
      await taken.moveNext();
    }
    replies.send(('done', reading.summary()));
  } on BackupException catch (e) {
    replies.send(('error', e));
  } on PackageProblemError catch (e) {
    // The detail names an entry of the file: the type only.
    replies.send((
      'error',
      switch (e.problem) {
        TooManyEntries() => const BackupTooLarge(BackupLimit.entries),
        // `PackageTooLarge` too: sizes are checked before unpacking, so here
        // it means data longer than its entry declares.
        final problem => BackupDamaged('${problem.runtimeType}'),
      },
    ));
  } on FileSystemException catch (e) {
    replies.send(('error', BackupUnreadable('errno ${e.osError?.errorCode}')));
  } on OutOfMemoryError {
    replies.send(('error', const BackupUnreadable('out of memory')));
  } on Object catch (e) {
    // The zip parser throws several types on hostile input.
    replies.send(('error', BackupDamaged('${e.runtimeType}')));
  } finally {
    inbox.close();
  }
}

/// A line of `settings` or `ai_guides`. The largest the app makes grows by
/// under 100 bytes per playlist or prompt edit.
const _maxSettingBytes = 256 * 1024;

/// All lines of `settings` and `ai_guides` of a file together.
const _maxSettingsBytes = 2 * 1024 * 1024;

final _chunkName = RegExp(r'^([a-z_]+)/(\d{4,9})\.ndjson$');
final _coverName = RegExp(r'^covers/(.+)\.jpg$');

/// Parents before children; plays last, as they are most of the lines and an
/// import writes them apart from the rest.
final _readOrder = <BackupPart>{
  BackupPart.sources,
  BackupPart.tracks,
  BackupPart.libraryTracks,
  ...BackupPart.values.where((part) => part != BackupPart.plays),
  BackupPart.plays,
};

class _Reading {
  _Reading(this._limits, this._now);

  final BackupLimits _limits;
  final int _now;

  final _rows = <BackupPart, int>{};

  /// The `uid`s of the lines taken, of the parts other lines point to.
  final _uids = <BackupPart, Set<String>>{};
  final _covers = <String>{};
  final _parents = {
    for (final fields in backupFields.values)
      for (final field in fields.values) ?field.parent,
  };
  int _dropped = 0;
  int _favorites = 0;
  int _userPlaylists = 0;
  int _lines = 0;
  int _unpacked = 0;
  late final Map<String, Object?> _manifest;

  final _editedSongs = <String>{};
  final _guideLines = <Map<String, Object?>>[];
  int _settingBytes = 0;

  BackupSummary summary() {
    final createdAt = _manifest['createdAt'];
    final appVersion = _manifest['appVersion'];
    final choices = _manifest['choices'];
    return BackupSummary(
      rows: _rows,
      favorites: _favorites,
      userPlaylists: _userPlaylists,
      dropped: _dropped,
      choices: {
        if (choices is List)
          for (final choice in BackupChoice.values)
            if (choices.contains(choice.name)) choice,
      },
      // Past this `DateTime` throws.
      createdAt:
          createdAt is int && createdAt >= 0 && createdAt <= 8640000000000000
          ? createdAt
          : null,
      appVersion: appVersion is String && appVersion.length <= 200
          ? appVersion
          : null,
      editedSongs: _editedSongs.length,
      guideLines: _guideLines,
    );
  }

  Iterable<(String, Uint8List)> covers(File file, Set<String> keys) sync* {
    final entries = _entries(_bytes(file));
    _readManifest(entries[backupManifestName]!);
    for (final MapEntry(key: name, value: header) in entries.entries) {
      if (_coverName.firstMatch(name)?[1] case final key?
          when keys.contains(key) && isCoverKey(key)) {
        yield (key, _unpack(header));
      }
    }
  }

  Uint8List _bytes(File file) {
    if (file.lengthSync() > _limits.fileBytes) {
      throw const BackupTooLarge(BackupLimit.fileBytes);
    }
    // shortcut: the whole ZIP is in the memory of this isolate while it reads;
    // read entries from the file once backups of hundreds of MiB are real.
    return file.readAsBytesSync();
  }

  /// Every part when [wanted] is empty, else up to the last one of [wanted].
  Iterable<BackupBatch> read(File file, Set<BackupPart> wanted) sync* {
    final whole = wanted.isEmpty || wanted.length == BackupPart.values.length;
    var left = wanted.length;
    final entries = _entries(_bytes(file));
    final counts = _readManifest(entries[backupManifestName]!);

    final chunks = <String, List<(int, ZipFileHeader)>>{};
    for (final MapEntry(key: name, value: header) in entries.entries) {
      // Any other name is a part or an entry of a newer app.
      if (_chunkName.firstMatch(name) case final match?) {
        (chunks[match[1]!] ??= []).add((int.parse(match[2]!), header));
      } else if (_coverName.firstMatch(name)?[1] case final key?
          when isCoverKey(key)) {
        // Checked now, so a damaged picture is found before anything is
        // written.
        if (whole) _unpack(header);
        _covers.add(key);
      }
    }

    for (final part in _readOrder) {
      var lines = 0;
      var batch = <String>[];
      var bytes = 1;
      final ofPart = chunks[part.folder] ?? [];
      ofPart.sort((a, b) => a.$1.compareTo(b.$1));
      for (final (_, header) in ofPart) {
        for (final raw in _split(_unpack(header))) {
          lines++;
          if (++_lines > _limits.rows) {
            throw const BackupTooLarge(BackupLimit.rows);
          }
          final line = _check(part, raw);
          if (line == null) {
            _dropped++;
            continue;
          }
          final text = jsonEncode(line);
          // With the comma or bracket after it.
          final size = utf8.encode(text).length + 1;
          if (!_fits(part, size)) {
            _dropped++;
            continue;
          }
          _rows[part] = (_rows[part] ?? 0) + 1;
          if (part == BackupPart.playlistEntries &&
              line['playlist'] == favoritesPlaylistUid) {
            _favorites++;
          }
          if (part == BackupPart.playlists &&
              line['uid'] != favoritesPlaylistUid &&
              line['kind'] == null) {
            _userPlaylists++;
          }
          _note(part, line);
          if (batch.isNotEmpty &&
              (batch.length >= _limits.batchRows ||
                  bytes + size > _limits.batchBytes)) {
            yield BackupBatch(part, '[${batch.join(',')}]', batch.length);
            batch = [];
            bytes = 1;
          }
          batch.add(text);
          bytes += size;
        }
      }
      // A lost chunk shows here.
      if (lines < (counts[part.folder] ?? 0)) {
        throw const BackupDamaged('lines are missing');
      }
      if (batch.isNotEmpty) {
        yield BackupBatch(part, '[${batch.join(',')}]', batch.length);
      }
      if (wanted.contains(part) && --left == 0 && undoBreak != 49) return;
    }
  }

  /// Settings and guides are held whole, and the settings are read again at
  /// every start of the app: one value, then all of them, are capped.
  bool _fits(BackupPart part, int size) {
    if (part != BackupPart.settings && part != BackupPart.aiGuides) return true;
    if ((size > _maxSettingBytes && undoBreak != 43) ||
        (_settingBytes + size > _maxSettingsBytes && undoBreak != 44)) {
      return false;
    }
    if (part == BackupPart.aiGuides && _guideLines.length >= 200) return false;
    _settingBytes += size;
    return true;
  }

  /// What the summary keeps of a line that passed.
  void _note(BackupPart part, Map<String, Object?> line) {
    switch (part) {
      case BackupPart.trackEdits ||
          BackupPart.lyricsPins ||
          BackupPart.trackLyricsChoices:
        _editedSongs.add(line['track']! as String);
      case BackupPart.aiGuides:
        _guideLines.add(line);
      default:
    }
  }

  /// The entries by name, every name checked.
  Map<String, ZipFileHeader> _entries(Uint8List bytes) {
    final List<ZipFileHeader> headers;
    try {
      headers = readZipHeaders(bytes, maxEntries: _limits.entries);
    } on PackageProblemError catch (e) {
      // A broken ZIP is damaged; anything else was never a backup.
      if (e.problem is NotAZip && !_startsAsZip(bytes)) {
        throw const BackupNotBackup();
      }
      rethrow;
    }
    // Before the names are checked: any other ZIP is not a damaged backup.
    if (!headers.any((h) => h.filename == backupManifestName)) {
      throw const BackupNotBackup();
    }
    for (final header in headers) {
      checkEntryName(header.filename);
      checkNotSymlink(header);
    }
    checkNoDuplicateNames(headers.map((h) => h.filename));
    return {for (final header in headers) header.filename: header};
  }

  /// The lines each part must at least have.
  Map<String, int> _readManifest(ZipFileHeader header) {
    final Object? manifest;
    try {
      manifest = jsonDecode(utf8.decode(_unpack(header)));
    } on FormatException {
      throw const BackupDamaged('manifest');
    }
    if (manifest is! Map<String, Object?> ||
        manifest['format'] != backupFormatName) {
      throw const BackupNotBackup();
    }
    final version = manifest['formatVersion'];
    if (version is! int || version < 1) {
      throw const BackupDamaged('format version');
    }
    if (version > backupFormatVersion) throw const BackupNewerVersion();
    final counts = manifest['counts'];
    if (counts is! Map<String, Object?> ||
        counts.values.any((n) => n is! int)) {
      throw const BackupDamaged('counts');
    }
    _manifest = manifest;
    return counts.cast<String, int>();
  }

  /// One entry, capped by the size it declares, which is checked first.
  Uint8List _unpack(ZipFileHeader header) {
    final size = header.uncompressedSize;
    if (size > _limits.entryBytes) {
      throw const BackupTooLarge(BackupLimit.entryBytes);
    }
    _unpacked += size;
    if (_unpacked > _limits.totalBytes) {
      throw const BackupTooLarge(BackupLimit.totalBytes);
    }
    return inflateZipEntry(header);
  }

  /// Null to leave the line out.
  Map<String, Object?>? _check(BackupPart part, Uint8List raw) {
    // The writer counts the newline too.
    if (raw.length + 1 > _limits.lineBytes) return null;
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(raw));
    } on FormatException {
      return null;
    }
    if (decoded is! Map<String, Object?>) return null;
    final line = checkBackupLine(part, decoded, _now);
    if (line == null) return null;
    for (final MapEntry(key: name, value: field)
        in backupFields[part]!.entries) {
      final parent = field.parent;
      if (parent == null || !line.containsKey(name)) continue;
      if (_uids[parent]?.contains(line[name]) ?? false) continue;
      if (field.required) return null;
      line.remove(name);
    }
    if (part == BackupPart.customCovers &&
        !_covers.contains(line['cover_key'])) {
      return null;
    }
    if (_parents.contains(part)) {
      (_uids[part] ??= {}).add(line['uid']! as String);
    }
    return line;
  }
}

bool _startsAsZip(Uint8List bytes) =>
    bytes.length >= 4 &&
    bytes[0] == 0x50 &&
    bytes[1] == 0x4b &&
    bytes[2] == 0x03 &&
    bytes[3] == 0x04;

/// The lines of one chunk, without their newline.
Iterable<Uint8List> _split(Uint8List data) sync* {
  var start = 0;
  while (start < data.length) {
    var end = data.indexOf(0x0a, start);
    if (end < 0) end = data.length;
    if (end > start) yield Uint8List.sublistView(data, start, end);
    start = end + 1;
  }
}
