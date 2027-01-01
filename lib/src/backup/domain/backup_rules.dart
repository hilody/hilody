/// What each field of a line may hold. A file is not trusted: a reader takes
/// the fields named here, checked, and nothing else. A test fails for an
/// exported column without a rule.
library;

import 'dart:convert';

import '../../database/tables/library_cover_tables.dart' show CustomCoverKinds;
import '../../database/tables/library_track_tables.dart' show TrackStatus;
import '../../database/tables/lyrics_reading_tables.dart'
    show ReadingSourceModeValues;
import '../../database/tables/lyrics_tables.dart' show LyricsChoiceMode;
import '../../foundation/ordering/fractional_keys.dart';
import '../../foundation/undo_break.dart';
import 'backup_columns.dart';
import 'backup_format.dart';
import 'backup_settings.dart';

/// One field of one part.
class BackupField {
  const BackupField(this._read, {this.required = false, this.parent});

  /// The value to keep, null when it breaks the rule.
  final Object? Function(Object value, int now) _read;

  /// A line without this field is left out.
  final bool required;

  /// The field is the `uid` of a line of this part.
  final BackupPart? parent;
}

const _maxUid = 200;

/// Paths, ids, links and keys. Text that is shown (tags, names, lyrics,
/// comments), what is derived from it to sort or match, and stored JSON are
/// bounded by the line limit only: the app has no limit for a tag, and a long
/// one must not cost the song.
const _maxText = 64 * 1024;
const _maxSortKey = 1000;
const _maxDepth = 32;

/// About 34 years in ms, or 1 TiB in bytes. The app adds these up in SQL and
/// multiplies them; this many for every line a file may have still fits.
const _maxAmount = 1 << 40;

/// The field is left out and the line stays.
const _omit = Object();

const _installedTypes = {'plugin', 'skin', 'skill', 'repo'};

Object? _text(Object v, int now) =>
    v is String && v.length <= _maxText ? v : null;

Object? _longText(Object v, int now) =>
    v is String && (undoBreak != 161 || v.length <= _maxText) ? v : null;

Object? _uid(Object v, int now) =>
    v is String &&
        v.isNotEmpty &&
        v.length <= _maxUid &&
        !v.codeUnits.any((c) => c < 0x20 || (c >= 0x7f && c <= 0x9f))
    ? v
    : null;

Object? _int(Object v, int now) => v is int ? v : null;

/// A broken amount is not worth the line, and its history, so only the field
/// goes.
Object? _amount(Object v, int now) => v is int
    ? ((v < 0 && undoBreak != 152) || (v > _maxAmount && undoBreak != 151)
          ? (undoBreak == 154 ? null : _omit)
          : v)
    : null;

/// Either way from zero. The column is NOT NULL, so out of range is no offset.
Object? _offset(Object v, int now) => v is int
    ? (undoBreak != 153 && (v < -_maxAmount || v > _maxAmount) ? 0 : v)
    : null;

/// A time ahead of this device is kept as now: a device whose clock is behind
/// is real, and dropping a parent line would drop all its children.
Object? _time(Object v, int now) =>
    v is int && v >= 0 ? (v > now ? (undoBreak == 10 ? null : now) : v) : null;

Object? _flag(Object v, int now) => v == 0 || v == 1 ? v : null;

Object? _rating(Object v, int now) => v is int && v >= 0 && v <= 100 ? v : null;

Object? _speed(Object v, int now) => v is int && v >= 50 && v <= 200 ? v : null;

Object? _language(Object v, int now) =>
    v is String && v.length >= 2 && v.length <= 7 ? v : null;

Object? _sortKey(Object v, int now) =>
    v is String &&
        (undoBreak == 82 || v.length <= _maxSortKey) &&
        (undoBreak == 81 || isValidOrderKey(v))
    ? v
    : null;

bool _isFolderKey(Object v) =>
    v is String &&
    v.length <= _maxText &&
    !v.startsWith('/') &&
    (undoBreak == 92 || !v.endsWith('/'));

/// Empty is the whole account.
Object? _cloudFolder(Object v, int now) => _isFolderKey(v) ? v : null;

/// Empty would be the whole music folder, hiding every song of the device.
Object? _excludedFolder(Object v, int now) =>
    _isFolderKey(v) && (undoBreak == 91 || v != '') ? v : null;

Object? _names(Object v, int now) =>
    v is List &&
        (undoBreak != 162 || v.length <= 1000) &&
        v.every(
          (n) => n is String && (undoBreak != 163 || n.length <= _maxText),
        )
    ? v
    : null;

Object? _bool(Object v, int now) => v is bool ? v : null;

Object? _object(Object v, int now) => v is Map ? v : null;

Object? _any(Object v, int now) => v;

/// Keys this app does not export stay out.
Object? _extraTags(Object v, int now) => v is Map
    ? {
        for (final key in backupExtraTagKeys)
          if (key != 'online' && v[key] != null) key: v[key],
      }
    : null;

/// A text that holds JSON of type [T].
Object? _jsonText<T>(Object v, int now) {
  if (v is! String) return null;
  try {
    return jsonDecode(v) is T ? v : null;
  } on FormatException {
    return null;
  }
}

BackupField _oneOf(Set<String> values, {bool required = false}) => BackupField(
  (v, now) =>
      values.contains(v) || undoBreak == 11 && v == 'ai.default_permission'
      ? v
      : null,
  required: required,
);

const _textField = BackupField(_text);
const _needText = BackupField(_text, required: true);
const _longField = BackupField(_longText);
const _needLong = BackupField(_longText, required: true);
const _needUid = BackupField(_uid, required: true);
const _intField = BackupField(_int);
const _needInt = BackupField(_int, required: true);
const _amountField = BackupField(_amount);
const _timeField = BackupField(_time);
const _needTime = BackupField(_time, required: true);
const _flagField = BackupField(_flag);
const _needFlag = BackupField(_flag, required: true);
const _namesField = BackupField(_names);

const _song = BackupField(_uid, required: true, parent: BackupPart.tracks);
const _source = BackupField(_uid, required: true, parent: BackupPart.sources);

const _folderTimes = <String, BackupField>{
  'uid': _needUid,
  'source': _source,
  'display_path': _needText,
  'added_at': _needTime,
  'updated_at': _needTime,
};

/// A field is `required` where the column is NOT NULL: the app always writes
/// it, and an import could not insert the line without it.
final backupFields = <BackupPart, Map<String, BackupField>>{
  BackupPart.sources: {
    'uid': _needUid,
    'kind': _needText,
    'name': _needLong,
    'account': _textField,
    'root': _textField,
    'deleted_at': _timeField,
    'mount_root': _textField,
  },
  BackupPart.tracks: {
    'uid': _needUid,
    'source': _source,
    'locator': _needText,
    'rel_path': _needText,
    'size_bytes': _amountField,
    'duration_ms': _amountField,
    'title': _needLong,
    'artist': _longField,
    'album': _longField,
    'album_artist': _longField,
    'genre': _longField,
    'composer': _longField,
    'language': _longField,
    'track_no': _amountField,
    'disc_no': _amountField,
    'year': _amountField,
    'cover_url': _textField,
    'web_url': _textField,
    'title_sort': _needLong,
    'artist_sort': _longField,
    'album_sort': _longField,
    'language_detected': _needFlag,
    'track_total': _amountField,
    'disc_total': _amountField,
    'compilation': _flagField,
    'release_type': _longField,
    'mb_album_id': _longField,
    'bitrate': _amountField,
    'sample_rate': _amountField,
    'bit_depth': _amountField,
    'channels': _amountField,
    'codec': _longField,
    'added_at': _needTime,
    'status': _oneOf(TrackStatus.values, required: true),
    'missing_since': _timeField,
    'comment': _longField,
    'extra_tags': const BackupField(_extraTags),
    'online': const BackupField(_object),
    'artists': _namesField,
    'album_artists': _namesField,
    'composers': _namesField,
    'genres': _namesField,
    'raw_names': const BackupField(_bool),
    'edited': const BackupField(_bool),
  },
  BackupPart.libraryTracks: {'track': _song, 'added_at': _needTime},
  BackupPart.trackUser: {
    'track': _song,
    'rating': const BackupField(_rating),
    'rating_updated_at': _timeField,
    'lyrics_offset_ms': const BackupField(_offset, required: true),
    'lyrics_offset_updated_at': _timeField,
    'excluded_at': _timeField,
  },
  BackupPart.playlists: {
    'uid': _needUid,
    'name': _needLong,
    'name_key': _longField,
    'kind': _textField,
    'description': _needLong,
    // The list is the user's even when where it came from is not in the file.
    'origin_source': const BackupField(_uid, parent: BackupPart.sources),
    'origin_locator': _textField,
    'origin_revision': _textField,
    'created_at': _needTime,
    'updated_at': _needTime,
  },
  BackupPart.playlistEntries: {
    'uid': _needUid,
    'playlist': const BackupField(
      _uid,
      required: true,
      parent: BackupPart.playlists,
    ),
    'track': _song,
    'sort_key': const BackupField(_sortKey, required: true),
    'added_at': _needTime,
    'updated_at': _needTime,
  },
  BackupPart.savedItems: {
    'uid': _needUid,
    'kind': _needText,
    'source': _source,
    'remote_id': _needText,
    'snapshot_json': const BackupField(
      _jsonText<Map<String, Object?>>,
      required: true,
    ),
    'saved_at': _needTime,
    'updated_at': _needTime,
  },
  BackupPart.savedItemTracks: {
    'item': const BackupField(
      _uid,
      required: true,
      parent: BackupPart.savedItems,
    ),
    'track': _song,
    'position': _needInt,
    'kept': _needFlag,
    'added_at': _needTime,
    'deleted_at': _timeField,
  },
  BackupPart.plays: {
    'uid': _needUid,
    'track': _song,
    'played_at': _needTime,
    'listened_ms': _amountField,
    'context_kind': _textField,
    'context_ref': _textField,
    'skipped': _needFlag,
  },
  BackupPart.trackEdits: {
    'track': _song,
    'edits': _needLong,
    // JSON of the tags before the edit, not a source uid.
    'source': _longField,
    'source_kind': _needText,
    'version': _needInt,
    'updated_at': _needTime,
  },
  BackupPart.songSpeeds: {
    'track': _song,
    'speed_pct': const BackupField(_speed, required: true),
    'updated_at': _needTime,
  },
  BackupPart.trackLyricsChoices: {
    'track': _song,
    'mode': _oneOf(LyricsChoiceMode.values, required: true),
    'updated_at': _needTime,
  },
  BackupPart.lyricsPins: {
    'track': _song,
    'provider_id': _needText,
    'provider_name': _needLong,
    'remote_id': _needText,
    'synced_text': _longField,
    'plain_text': _longField,
    'instrumental': _needFlag,
    'romanized_text': _longField,
    'romanized_language': _textField,
    'ruby_json': _longField,
    'remote_duration_ms': _amountField,
    'pinned_at': _needTime,
    'updated_at': _needTime,
  },
  BackupPart.lyricsRejects: {
    'track': _song,
    'provider_id': _needText,
    'remote_id': _needText,
    'content_hash': _textField,
    'rejected_at': _needTime,
  },
  BackupPart.trackReadingPrefs: {
    'track': _song,
    'enabled': _flagField,
    'style': _textField,
    // Who reads, not a source uid.
    'source': _oneOf(ReadingSourceModeValues.values),
    'updated_at': _needTime,
    'ai_plugin': _textField,
  },
  BackupPart.trackTranslationPrefs: {
    'track': _song,
    'target_lang': const BackupField(_language),
    'updated_at': _needTime,
  },
  BackupPart.excludedFolders: {
    ..._folderTimes,
    'folder_key': const BackupField(_excludedFolder, required: true),
  },
  BackupPart.customCovers: {
    'kind': _oneOf(CustomCoverKinds.values, required: true),
    'item_key': _needText,
    'cover_key': _needText,
    'updated_at': _needTime,
  },
  BackupPart.cloudFolders: {
    ..._folderTimes,
    'folder_key': const BackupField(_cloudFolder, required: true),
  },
  BackupPart.settings: {
    'key': _oneOf(
      backupExportedSettings.difference(backupGuideSettings),
      required: true,
    ),
    'value': const BackupField(_any, required: true),
  },
  // A line is one of the two settings, or one own skill.
  BackupPart.aiGuides: {
    'key': _oneOf(backupGuideSettings),
    'value': const BackupField(_any),
    'name': _longField,
    'description': _longField,
    'instructions': _longField,
    'tools_json': const BackupField(_jsonText<List<Object?>>),
    'show_in_slash': _flagField,
    'created_at': _timeField,
    'updated_at': _timeField,
  },
  BackupPart.installed: {
    'type': _oneOf(_installedTypes, required: true),
    'install_id': _textField,
    'kind': _textField,
    'name': _longField,
    'author': _longField,
    'version': _intField,
    'origin': _textField,
    'repo_url': _textField,
    'repo_slug': _textField,
    'origin_label': _textField,
    'id': _textField,
    'skill_id': _textField,
    'url': _textField,
    'added_at': _timeField,
  },
};

const _skillFields = [
  'name',
  'description',
  'instructions',
  'show_in_slash',
  'created_at',
  'updated_at',
];

/// The rules of a table that take more than one field.
bool _fits(BackupPart part, Map<String, Object?> line) => switch (part) {
  BackupPart.tracks =>
    line['status'] != TrackStatus.missing || line['missing_since'] != null,
  BackupPart.lyricsPins =>
    line['synced_text'] != null ||
        line['plain_text'] != null ||
        line['instrumental'] == 1,
  BackupPart.aiGuides =>
    line.containsKey('key')
        ? line.containsKey('value')
        : _skillFields.every(line.containsKey),
  _ => true,
};

/// The fields of [line] that pass, with times ahead of [now] set to it, or
/// null when the line is to be left out. A field that is there and breaks its
/// rule leaves out the whole line. Parents are the caller's to check.
Map<String, Object?>? checkBackupLine(
  BackupPart part,
  Map<String, Object?> line,
  int now,
) {
  final out = <String, Object?>{};
  for (final MapEntry(key: name, value: field) in backupFields[part]!.entries) {
    final raw = line[name];
    if (raw == null) {
      if (field.required) return null;
      continue;
    }
    if (!_isWritable(raw, 0)) return null;
    final value = field._read(raw, now);
    if (value == null) return null;
    if (!identical(value, _omit)) out[name] = value;
  }
  return _fits(part, out) ? out : null;
}

/// False for what cannot be stored and written again as it is: a number that
/// is not finite, half of a UTF-16 pair, or nesting no app data has.
bool _isWritable(Object? value, int depth) => switch (value) {
  final String text => _isWellFormed(text),
  final double number => number.isFinite,
  final List<Object?> list =>
    depth < _maxDepth && list.every((v) => _isWritable(v, depth + 1)),
  final Map<Object?, Object?> map =>
    depth < _maxDepth &&
        map.entries.every(
          (e) =>
              _isWritable(e.key, depth + 1) && _isWritable(e.value, depth + 1),
        ),
  _ => true,
};

bool _isWellFormed(String text) {
  for (var i = 0; i < text.length; i++) {
    final unit = text.codeUnitAt(i);
    if (unit < 0xd800 || unit > 0xdfff) continue;
    if (unit > 0xdbff || i + 1 == text.length) return false;
    final next = text.codeUnitAt(++i);
    if (next < 0xdc00 || next > 0xdfff) return false;
  }
  return true;
}
