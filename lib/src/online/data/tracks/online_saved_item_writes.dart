part of 'online_track_writer.dart';

/// Saved remote album and playlist writes behind [OnlineTrackWriter.saveItem]
/// and [OnlineTrackWriter.refreshSavedItem].
extension _SavedItemWrites on OnlineTrackWriter {
  /// Saves a remote album or playlist and puts its tracks into the Library in
  /// one transaction.
  Future<SavedItemSave> _saveItem(
    String installId, {
    required String kind,
    required String remoteId,
    required SavedItemSnapshot snapshot,
    required List<OnlineCard> cards,
    required bool complete,
    required bool capped,
  }) async {
    requireSavedItemKind(kind);
    final tracks = _uniqueTrackCards(cards);
    _checkCount(tracks, maxPlaylistCards);
    return (await _writeSaved(
      installId,
      tracks,
      kind: kind,
      remoteId: remoteId,
      snapshot: snapshot,
      complete: complete,
      capped: capped,
      createIfMissing: true,
    ))!;
  }

  /// Refreshes an already-saved remote album or playlist. Returns null without
  /// reading plugin config, running language detection, or writing track rows
  /// when the item is not saved or [cards] has no tracks.
  Future<SavedItemSave?> _refreshSavedItem(
    String installId, {
    required String kind,
    required String remoteId,
    required SavedItemSnapshot snapshot,
    required List<OnlineCard> cards,
    required bool complete,
    required bool capped,
  }) async {
    requireSavedItemKind(kind);
    final tracks = _uniqueTrackCards(cards);
    if (tracks.isEmpty) return null;
    _checkCount(tracks, maxPlaylistCards);
    if (!await _isSavedFor(installId, kind, remoteId)) return null;
    return _writeSaved(
      installId,
      tracks,
      kind: kind,
      remoteId: remoteId,
      snapshot: snapshot,
      complete: complete,
      capped: capped,
      createIfMissing: false,
    );
  }

  Future<bool> _isSavedFor(
    String installId,
    String kind,
    String remoteId,
  ) async {
    final row = await _plugins.liveById(installId);
    if (row == null || row.kind != PluginKind.streaming.wire) return false;
    final uid = sourceUidForRemote(
      SourceKind.plugin,
      pluginSourceAccount(row),
      installId,
    );
    return isSavedQuery(_db, (sourceUid: uid, kind: kind, remoteId: remoteId));
  }

  List<OnlineCard> _uniqueTrackCards(List<OnlineCard> cards) {
    final seen = <String>{};
    return [
      for (final card in cards)
        if (card.kind == OnlineCardKind.track && seen.add(card.id)) card,
    ];
  }

  Future<SavedItemSave?> _writeSaved(
    String installId,
    List<OnlineCard> tracks, {
    required String kind,
    required String remoteId,
    required SavedItemSnapshot snapshot,
    required bool complete,
    required bool capped,
    required bool createIfMissing,
  }) => _write<SavedItemSave?>(
    installId,
    tracks,
    (db, source, ids, now) => saveItemWrite(
      db,
      sourceId: source.sourceId,
      sourceUid: source.sourceUid,
      kind: kind,
      remoteId: remoteId,
      snapshot: snapshot,
      ids: ids,
      complete: complete,
      capped: capped,
      now: now,
      createIfMissing: createIfMissing,
    ),
    shouldWrite: createIfMissing
        ? null
        : (db, uid) => isSavedQuery(db, (
            sourceUid: uid,
            kind: kind,
            remoteId: remoteId,
          )),
    onSkipped: createIfMissing ? null : () => null,
  );
}
