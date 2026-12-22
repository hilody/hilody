import '../../../media/domain/library_keys.dart';
import '../../../media/domain/track_id.dart';
import '../scan/tag_read.dart';
import 'track_edits.dart';

/// What the edit screen changed on one song, applied by `TrackEditsService`.
class TrackEditOp {
  /// Throws [ArgumentError] for a value its field cannot hold (`abc` as a
  /// track number, an unknown language, a date without a year) and for a
  /// field both set and unlocked.
  TrackEditOp(
    this.trackId, {
    Map<TrackEditField, String?> set = const {},
    this.unlock = const {},
  }) : set = {for (final e in set.entries) e.key: _normalized(e.key, e.value)} {
    if (set.keys.any(unlock.contains)) {
      throw ArgumentError('a field cannot be set and unlocked at once');
    }
  }

  final TrackId trackId;

  /// New values; null clears the field.
  final Map<TrackEditField, String?> set;

  /// Fields going back to the original value.
  final Set<TrackEditField> unlock;
}

String? _normalized(TrackEditField field, String? raw) {
  final f = applyTrackEdits(const TagFields(), TrackEdits({field: raw}));
  final value = switch (field) {
    TrackEditField.title => f.title,
    TrackEditField.artist => f.artists.firstOrNull,
    TrackEditField.albumArtist => f.albumArtists.firstOrNull,
    TrackEditField.album => f.album,
    TrackEditField.composer => f.composers.firstOrNull,
    TrackEditField.genre => f.genres.firstOrNull,
    TrackEditField.releaseDate => f.releaseDate,
    TrackEditField.trackNo => f.trackNo?.toString(),
    TrackEditField.trackTotal => f.trackTotal?.toString(),
    TrackEditField.discNo => f.discNo?.toString(),
    TrackEditField.discTotal => f.discTotal?.toString(),
    TrackEditField.language => languageKey(f.languageTag),
    TrackEditField.comment => f.comment,
    TrackEditField.description => f.description,
  };
  if (value == null && (raw?.trim().isNotEmpty ?? false)) {
    final text = switch (field) {
      TrackEditField.releaseDate ||
      TrackEditField.trackNo ||
      TrackEditField.trackTotal ||
      TrackEditField.discNo ||
      TrackEditField.discTotal ||
      TrackEditField.language => false,
      _ => true,
    };
    // Invisible-only text counts as empty; a bad number, date or code is a
    // caller error the form should have caught.
    if (!text) throw ArgumentError.value(field.name, 'set', 'bad value');
  }
  return value;
}

/// Why a song was left out of a save.
enum TrackEditSkip {
  /// The row or its source is gone.
  gone,

  /// The file is missing.
  missing,

  /// Not in the Library: only Library songs can be edited.
  notInLibrary,

  /// Its stored edits were written by a newer app version or are damaged;
  /// they are left alone.
  unreadableEdits,
}

/// A save refused as a whole because of one song; nothing was written.
class TrackEditRefused implements Exception {
  const TrackEditRefused(this.trackId, this.error);

  final TrackId trackId;
  final TrackEditsEncodeError error;

  @override
  String toString() => 'TrackEditRefused(${trackId.value}, ${error.name})';
}

/// What a save did, for the message shown afterwards.
class TrackEditsSaved {
  const TrackEditsSaved({
    this.saved = const [],
    this.skipped = const {},
    this.mergedInto = const {},
    this.albumCoversMoved = const {},
    this.albumCoversKept = const {},
    this.artistCoversMoved = const {},
    this.artistCoversKept = const {},
  });

  /// Songs whose edits changed.
  final List<TrackId> saved;
  final Map<TrackId, TrackEditSkip> skipped;

  /// Albums that already existed, with the number of saved songs that joined.
  final Map<AlbumKey, int> mergedInto;

  /// Custom covers that followed all songs to a new key (old to new).
  final Map<AlbumKey, AlbumKey> albumCoversMoved;

  /// Custom covers left on the old key although songs moved away from it.
  final Set<AlbumKey> albumCoversKept;
  final Map<ArtistKey, ArtistKey> artistCoversMoved;

  /// Custom covers left on an artist no song names any more.
  final Set<ArtistKey> artistCoversKept;
}
