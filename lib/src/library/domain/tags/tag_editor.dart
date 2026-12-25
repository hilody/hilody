import '../../../foundation/text/text_fold.dart';
import '../../../media/domain/library_keys.dart';
import '../../../media/domain/track_id.dart';
import '../../../media/domain/track_info.dart';
import 'track_edit_op.dart';
import 'track_edits.dart';

/// Where the songs of the edit screen come from, for its texts.
enum EditorSourceType { file, cloud, plugin }

/// One editable song as the edit screen loaded it.
class EditorSong {
  const EditorSong({
    required this.info,
    required this.type,
    required this.sourceKind,
    required this.sourceName,
    required this.relPath,
    required this.locator,
    required this.hasFileName,
    this.filePath,
    required this.values,
    this.saved = const {},
    this.detectedLanguage,
    this.unread = false,
    this.durationMs,
    this.bitrate,
    this.sampleRate,
    this.bitDepth,
    this.sizeBytes,
  });

  final TrackInfo info;
  final EditorSourceType type;
  final String sourceKind;
  final String sourceName;
  final String relPath;
  final String locator;

  /// Whether the song shows its file name when it has no title.
  final bool hasFileName;

  /// The full path of a file on this device.
  final String? filePath;

  /// Current value per field; null and absent are empty.
  final Map<TrackEditField, String?> values;

  /// Fields with a saved edit, with their original value; null while the
  /// original is unknown.
  final Map<TrackEditField, String?> saved;

  /// The language guessed from the title, when there is no tag.
  final String? detectedLanguage;

  /// A cloud song whose tags were not read yet.
  final bool unread;

  final int? durationMs;
  final int? bitrate;
  final int? sampleRate;
  final int? bitDepth;
  final int? sizeBytes;

  TrackId get id => info.id;
  String value(TrackEditField f) => values[f] ?? '';
}

/// What the screen opens with: the editable songs and those left out.
class TagEditorData {
  const TagEditorData({required this.songs, this.skipped = const {}});

  final List<EditorSong> songs;
  final Map<TrackId, TrackEditSkip> skipped;
}

enum NameField { artist, albumArtist, composer, genre, album }

/// A name the library knows, with the number of songs.
class NameCount {
  const NameCount(this.name, this.songs, {this.detail});

  final String name;
  final int songs;

  /// The album's artist.
  final String? detail;
}

/// The album the saved songs joined, for the message.
typedef AlbumTitleCount = ({String title, int songs});

/// Data the edit screen reads besides the songs.
abstract interface class TagEditorStore {
  Future<TagEditorData> load(List<TrackId> ids);
  Future<List<NameCount>> names(NameField field);
  Future<AlbumTitleCount?> album(AlbumKey key);

  /// Whether the edit screen would open with at least one of [ids].
  Future<bool> anyEditable(List<TrackId> ids);
}

/// A suggestion with the matched part, as offsets in [NameCount.name].
typedef NameMatch = ({NameCount name, int start, int end});

/// The suggestions for the typed [part]: names starting with it first, then
/// word starts, then the rest; more songs first. Accents and case are
/// ignored. An empty part gives the names with the most songs. [taken] are the
/// names already in the field. Empty when the only match is what was typed.
List<NameMatch> suggestNames(
  List<NameCount> names,
  String part, {
  Iterable<String> taken = const [],
  int limit = 5,
}) {
  String fold(String s) => foldDiacritics(groupKey(s));
  final q = fold(part);
  final have = {for (final t in taken) fold(t)};
  final found = <(int, NameCount, int)>[];
  for (final n in names) {
    final f = fold(n.name);
    if (have.contains(f)) continue;
    if (q.isEmpty) {
      found.add((0, n, 0));
      continue;
    }
    // The best place of all: "an" marks the word of "Candy An".
    int rank(int at) => at == 0 ? 0 : (' .(-'.contains(f[at - 1]) ? 1 : 2);
    var best = f.indexOf(q);
    if (best < 0) continue;
    for (var at = best; at >= 0; at = f.indexOf(q, at + 1)) {
      if (rank(at) < rank(best)) best = at;
    }
    found.add((rank(best), n, best));
  }
  found.sort((a, b) {
    if (a.$1 != b.$1) return a.$1 - b.$1;
    if (a.$2.songs != b.$2.songs) return b.$2.songs - a.$2.songs;
    return a.$2.name.compareTo(b.$2.name);
  });
  if (q.isNotEmpty && found.length == 1 && fold(found.single.$2.name) == q) {
    return const [];
  }
  return [
    for (final (_, n, at) in found.take(limit))
      (
        name: n,
        // Folding keeps the length for the scripts this marks; clamped else.
        start: at.clamp(0, n.name.length),
        end: (at + q.length).clamp(0, n.name.length),
      ),
  ];
}

enum FieldError { date, number, overTrackTotal, overDiscTotal, tooLong }

/// Where the original value of a locked field comes from, for the line under
/// it.
class FieldOrigin {
  const FieldOrigin({required this.song, required this.value});

  /// The song whose source names the line; null when sources differ.
  final EditorSong? song;

  /// The shared original; null when the originals differ.
  final String? value;
}

/// What a draft did to one field: the text typed and whether a ↶ is on it.
typedef _FieldState = (String?, bool);

/// Per field, its state and, when a lookup fill set it, the state before.
typedef TagDraftSnapshot = Map<TrackEditField, (_FieldState, _FieldState?)>;

/// The draft of the edit screen: nothing is written until [ops] is saved.
class TagDraft {
  TagDraft(this.songs);

  final List<EditorSong> songs;
  final Map<TrackEditField, String> _typed = {};
  final Set<TrackEditField> _reverted = {};

  /// Fields set by a lookup fill, with what they held before. Typing or ↶ on
  /// a field makes it the user's again. Never saved.
  final Map<TrackEditField, _FieldState> _filled = {};

  /// The one-tap fills not taken back, newest last.
  final List<Object> fills = [];

  /// Fields refused by the last save.
  final Set<TrackEditField> refused = {};

  bool get multi => songs.length > 1;

  static String? _shared(Iterable<String> values) {
    final set = values.toSet();
    return set.length == 1 ? set.first : null;
  }

  /// Kept: the songs never change, and thousands of them are read per build.
  final Map<TrackEditField, String?> _initials = {};

  String? _initial(TrackEditField f) =>
      _initials.putIfAbsent(f, () => _shared(songs.map((s) => s.value(f))));

  /// The values after a ↶: the original of every song holding a saved edit.
  Iterable<String> _afterRevert(TrackEditField f) =>
      songs.map((s) => s.saved.containsKey(f) ? s.saved[f] ?? '' : s.value(f));

  /// What the field shows; null for "several values".
  String? shown(TrackEditField f) {
    if (_reverted.contains(f)) return _shared(_afterRevert(f));
    return _typed[f] ?? _initial(f);
  }

  bool isTyped(TrackEditField f) => _typed.containsKey(f);
  bool isReverted(TrackEditField f) => _reverted.contains(f);
  bool changed(TrackEditField f) => isTyped(f) || isReverted(f);
  int get changedCount => {..._typed.keys, ..._reverted}.length;

  /// A saved edit not touched in this draft.
  bool locked(TrackEditField f) =>
      !changed(f) && songs.any((s) => s.saved.containsKey(f));

  static String _clean(String text) => cleanTagText(text) ?? '';

  /// [text] as typed; it counts as a change only as a save would store it.
  /// Blanks alone leave a "several values" field untouched, unless the value
  /// was [picked] from a list.
  void type(TrackEditField f, String text, {bool picked = false}) {
    if (!picked && shown(f) == null && _clean(text).isEmpty) return;
    // After a ↶, typing what is already shown must not undo the ↶.
    final now = _reverted.contains(f) ? shown(f) : null;
    if (now != null && same(f, _clean(text), _clean(now))) return;
    final initial = _initial(f);
    _reverted.remove(f);
    refused.remove(f);
    _filled.remove(f);
    if (initial != null && same(f, _clean(text), _clean(initial))) {
      _typed.remove(f);
    } else {
      _typed[f] = text;
    }
  }

  /// Whether two texts of [f] save the same: "012" is the number 12.
  static bool same(TrackEditField f, String a, String b) {
    if (a == b) return true;
    final n = _numbers.contains(f) ? int.tryParse(a) : null;
    return n != null && n == int.tryParse(b);
  }

  /// The button at the end of the field: ↶ on a locked field, else it takes
  /// this draft's change back.
  void undo(TrackEditField f) {
    refused.remove(f);
    _filled.remove(f);
    if (locked(f)) {
      _reverted.add(f);
    } else {
      _reverted.remove(f);
      _typed.remove(f);
    }
  }

  _FieldState _state(TrackEditField f) => (_typed[f], _reverted.contains(f));

  void _put(TrackEditField f, _FieldState state) {
    final (typed, reverted) = state;
    refused.remove(f);
    typed == null ? _typed.remove(f) : _typed[f] = typed;
    reverted ? _reverted.add(f) : _reverted.remove(f);
  }

  bool isFilled(TrackEditField f) => _filled.containsKey(f);

  /// This draft as it would be without the lookup fills.
  TagDraft beforeFills() {
    if (_filled.isEmpty) return this;
    final draft = TagDraft(songs)
      .._typed.addAll(_typed)
      .._reverted.addAll(_reverted);
    _filled.forEach(draft._put);
    return draft;
  }

  /// [type] for a lookup fill: the field remembers what it held before the
  /// first of them.
  void fill(TrackEditField f, String text) {
    final before = _filled[f] ?? _state(f);
    type(f, text, picked: true);
    _filled[f] = before;
  }

  /// Gives a filled field back what it held before.
  void unfill(TrackEditField f) {
    final before = _filled.remove(f);
    if (before != null) _put(f, before);
  }

  /// What this draft did to each of [fields], for [restore].
  TagDraftSnapshot snapshot(Iterable<TrackEditField> fields) => {
    for (final f in fields) f: (_state(f), _filled[f]),
  };

  /// Puts the fields of [before] back, leaving those that no longer are as in
  /// [unlessChangedSince].
  void restore(
    TagDraftSnapshot before, {
    required TagDraftSnapshot unlessChangedSince,
  }) {
    final now = snapshot(before.keys);
    for (final MapEntry(key: f, value: (state, filled)) in before.entries) {
      if (now[f] != unlessChangedSince[f]) continue;
      _put(f, state);
      filled == null ? _filled.remove(f) : _filled[f] = filled;
    }
  }

  /// The line of the originals, over every song; null without a saved edit,
  /// after a ↶, or while an original is unknown.
  FieldOrigin? origin(TrackEditField f) {
    if (_reverted.contains(f)) return null;
    if (!songs.any((s) => s.saved.containsKey(f))) return null;
    if (songs.any((s) => s.saved.containsKey(f) && s.saved[f] == null)) {
      return null;
    }
    final oneSource = songs
        .map((s) => (s.type, s.type == .file ? '' : s.sourceName))
        .toSet();
    return FieldOrigin(
      song: oneSource.length == 1 ? songs.first : null,
      value: _shared(_afterRevert(f)),
    );
  }

  static const _numbers = {
    TrackEditField.trackNo,
    TrackEditField.trackTotal,
    TrackEditField.discNo,
    TrackEditField.discTotal,
  };

  /// Errors of the changed fields. A number pair reports on the number field.
  Map<TrackEditField, FieldError> get errors {
    final out = <TrackEditField, FieldError>{
      for (final f in refused) f: FieldError.tooLong,
    };
    final date = _typed[TrackEditField.releaseDate]?.trim() ?? '';
    if (date.isNotEmpty && !_validDate(date)) {
      out[TrackEditField.releaseDate] = FieldError.date;
    }
    for (final (no, total, over) in const [
      (
        TrackEditField.trackNo,
        TrackEditField.trackTotal,
        FieldError.overTrackTotal,
      ),
      (
        TrackEditField.discNo,
        TrackEditField.discTotal,
        FieldError.overDiscTotal,
      ),
    ]) {
      if (!changed(no) && !changed(total)) continue;
      bool bad(TrackEditField f) {
        final v = _typed[f]?.trim() ?? '';
        final n = int.tryParse(v);
        return v.isNotEmpty && (n == null || n < 1 || n > 999);
      }

      if (bad(no) || bad(total)) {
        out[no] = FieldError.number;
      } else if (totalBelow(no, total) != null) {
        out[no] = over;
      }
    }
    return out;
  }

  /// The value [song] would hold after a save.
  String _after(EditorSong song, TrackEditField f) {
    if (_reverted.contains(f) && song.saved.containsKey(f)) {
      return song.saved[f] ?? '';
    }
    return _typed[f] ?? song.value(f);
  }

  /// The total of the first song whose number would be above it.
  int? totalBelow(TrackEditField no, TrackEditField total) {
    for (final song in songs) {
      final a = int.tryParse(_after(song, no).trim());
      final b = int.tryParse(_after(song, total).trim());
      if (a != null && b != null && a > b) return b;
    }
    return null;
  }

  static bool _validDate(String text) {
    if (!RegExp(r'^\d{4}(-\d{2}(-\d{2})?)?$').hasMatch(text)) return false;
    final year = int.parse(text.substring(0, 4));
    if (year < 1000 || year > 2100) return false;
    try {
      TrackEditOp(const TrackId(0), set: {TrackEditField.releaseDate: text});
      return true;
    } on ArgumentError {
      return false;
    }
  }

  bool get canSave => changedCount > 0 && errors.isEmpty;

  /// One operation per song that has something to set or give back: only the
  /// touched fields.
  List<TrackEditOp> ops() {
    final out = <TrackEditOp>[];
    for (final song in songs) {
      final set = {
        for (final e in _typed.entries)
          e.key: _numbers.contains(e.key) && e.value.trim().isEmpty
              ? null
              : e.value,
      };
      final unlock = {
        for (final f in _reverted)
          if (song.saved.containsKey(f)) f,
      };
      if (set.isEmpty && unlock.isEmpty) continue;
      out.add(TrackEditOp(song.id, set: set, unlock: unlock));
    }
    return out;
  }
}
