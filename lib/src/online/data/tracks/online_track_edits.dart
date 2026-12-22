part of 'online_track_writer.dart';

/// Rows already stored for the ids of a write, by locator.
typedef _StoredCards = ({
  Map<String, SongRefsState> states,
  Map<String, List<TrackName>> previous,
  Map<String, int> ids,
  Map<String, String> uids,
  Map<String, String?> comments,
});

/// The album part of an edited row; page refreshes write nothing else.
TracksCompanion _albumColumnsOf(TracksCompanion row) => TracksCompanion(
  album: row.album,
  albumSearch: row.albumSearch,
  albumTitleKey: row.albumTitleKey,
  albumArtistKey: row.albumArtistKey,
  albumBaseTitleKey: row.albumBaseTitleKey,
  albumBaseArtistKey: row.albumBaseArtistKey,
  mbAlbumId: row.mbAlbumId,
);

/// [applyCardEdits] cannot tell whether albums of one name are split by their
/// ids: a song with an id of its own needs the library pass over its title.
void _noteRegroup(Set<String> titles, TrackEdits edits, TracksCompanion row) {
  if (edits.albumId?.isNotEmpty ?? false) {
    if (row.albumBaseTitleKey.value case final title?) titles.add(title);
  }
}

/// Lays saved edits over the rows of one write. The card itself, and with it
/// the stored artist and album ids, keeps the plugin's values.
class _CardOverlay {
  _CardOverlay({
    required this.edits,
    required this.states,
    required Map<String, CardLibraryNames> names,
    required this.rules,
    required this.grouping,
    required this.sourceId,
  }) : _cardNames = names;

  final Map<String, UsableTrackEdit> edits;
  final Map<String, SongRefsState> states;
  final Map<String, CardLibraryNames> _cardNames;
  final LibraryReadRules rules;
  final AlbumGrouping grouping;
  final int sourceId;

  /// Name lists of the edited songs, and their new original values.
  final Map<String, TrackNames> names = {};
  final Map<String, TrackSource> originals = {};

  /// Base album titles whose final keys also depend on an album id.
  final Set<String> regroup = {};

  TracksCompanion apply(OnlineCard card, TracksCompanion row) {
    final edit = edits[card.id];
    if (edit == null) return row;
    final state = states[card.id]!;
    final stored = edit.source;
    final original = pluginTrackSource(
      title: card.title,
      artists: _cardNames[card.id]!.names,
      artistText: state.artist,
      album: state.album,
      detectedLanguage: row.language.present
          ? row.language.value
          : stored?.detectedLanguage,
    );
    // A sparse card says nothing about a field whose original was never
    // recorded: the stored column holds the user's value, not the plugin's.
    final unknownArtist =
        edit.edits.contains(TrackEditField.artist) &&
        original.artists.isEmpty &&
        card.artist == null;
    final unknownAlbum =
        edit.edits.contains(TrackEditField.album) && state.album == null;
    if (stored != null || !(unknownArtist || unknownAlbum)) {
      originals[card.id] = original;
    }
    final edited = applyCardEdits(
      row,
      base: original,
      edits: edit.edits,
      rules: rules,
      grouping: grouping,
      sourceId: sourceId,
      locator: card.id,
    );
    names[card.id] = edited.names;
    _noteRegroup(regroup, edit.edits, edited.row);
    return edited.row;
  }
}

/// Saved edits in the writes of [OnlineTrackWriter].
extension _EditedWrites on OnlineTrackWriter {
  /// The edits saved for [cards]. A song the cleanup removed comes back under
  /// the uid its id gives, so it has them again on its first write.
  Future<Map<String, UsableTrackEdit>> _editsOf(
    List<OnlineCard> cards,
    String sourceUid,
    Map<String, String> uids,
  ) => readCardEdits(_db, {
    for (final card in cards)
      card.id: uids[card.id] ?? trackUid(sourceUid, card.id),
  });

  /// The columns of an edited song hold the user's values. Cards are compared
  /// and completed with the plugin's own ones, unknown when never recorded. A
  /// song without a row starts from the recorded ones.
  void _useOriginals(
    Map<String, SongRefsState> states,
    Map<String, List<TrackName>> previous,
    Map<String, UsableTrackEdit> edits,
  ) {
    for (final MapEntry(key: locator, value: edit) in edits.entries) {
      final state = states[locator];
      final original = edit.source;
      if (state == null) {
        if (original == null) continue;
        states[locator] = SongRefsState(
          artist: original.artistText,
          album: original.album,
          artistUnwritten: true,
        );
        previous[locator] = pluginSourceNames(original);
        continue;
      }
      if (edit.edits.contains(TrackEditField.artist)) {
        state.artist = original?.artistText;
        previous[locator] = pluginSourceNames(original);
      }
      if (edit.edits.contains(TrackEditField.album)) {
        state.album = original?.album;
      }
    }
  }

  Future<void> _refreshOriginal(
    UsableTrackEdit edit,
    TrackSource original,
    int now,
  ) async {
    if (edit.source == original) return;
    await updateTrackEditSource(
      _db,
      trackUid: edit.trackUid,
      source: original,
      now: now,
    );
  }

  /// What the snapshot of an edited card leaves out: its composers, genres
  /// and comment, and the plugin's new original values.
  Future<void> _writeEdited(
    _CardOverlay overlay,
    Map<String, int> trackIds,
    Map<String, String?> comments,
    int now,
  ) async {
    if (overlay.names.isEmpty) return;
    await writeTrackNamesBatch(
      _db,
      [
        for (final e in overlay.names.entries)
          (trackId: trackIds[e.key]!, fresh: false, names: e.value),
      ],
      tables: const [TrackNameTable.composers, TrackNameTable.genres],
    );
    for (final locator in overlay.names.keys) {
      final edit = overlay.edits[locator]!;
      final comment = editedCardComment(edit.edits);
      if (comment != comments[locator]) {
        await upsertTrackDetails(
          _db,
          TrackDetailsCompanion(
            trackId: Value(trackIds[locator]!),
            comment: Value(comment),
          ),
        );
      }
      if (overlay.originals[locator] case final original?) {
        await _refreshOriginal(edit, original, now);
      }
    }
    _db.notifyUpdates({
      const TableUpdate('track_composers'),
      const TableUpdate('track_genres'),
    });
    await albumResolvePass(
      _db,
      grouping: overlay.grouping,
      baseTitleKeys: overlay.regroup,
    );
  }
}
