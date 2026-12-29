part of 'online_track_writer.dart';

/// Insert-only track writes behind [OnlineTrackWriter.insertMissingCards]
/// (AI source reads: never refreshes existing rows or notifies when nothing
/// new is inserted).
extension _InsertMissingWrites on OnlineTrackWriter {
  Future<List<TrackId>> _insertMissingCards(
    String installId,
    List<OnlineCard> cards, {
    bool Function()? cancelled,
  }) async {
    if (cards.isEmpty) return const [];
    if (cards.length > maxUpsertCards) {
      throw ArgumentError.value(
        cards.length,
        'cards',
        'must be at most $maxUpsertCards',
      );
    }
    final seen = <String>{};
    final unique = <OnlineCard>[];
    for (final card in cards) {
      validateTrackCard(card);
      if (seen.add(card.id)) unique.add(card);
    }

    void checkCancelled() {
      if (cancelled?.call() ?? false) {
        throw const OnlineWriteCancelled();
      }
    }

    checkCancelled();

    // Plugin store reads first: nothing of it runs inside the transaction.
    final row = await _plugins.liveById(installId);
    checkCancelled();
    if (row == null || row.kind != PluginKind.streaming.wire) {
      throw const OnlineWriteRefused('plugin not installed or not streaming');
    }
    final manifest = _plugins.manifestOf(row);
    if (manifest == null) {
      throw const OnlineWriteRefused('plugin manifest unreadable');
    }
    // No `tracks` row ever belongs to a view-only source.
    if (!manifest.playsMusic) {
      throw const OnlineWriteRefused('source cannot play');
    }

    final locators = [for (final c in unique) c.id];
    final sourceUid = sourceUidForRemote(
      SourceKind.plugin,
      pluginSourceAccount(row),
      installId,
    );
    final preSource = await _liveSourceByUid(sourceUid);
    final existingPre = preSource == null
        ? const <String, int>{}
        : await _existingTrackIds(preSource.id, locators);
    checkCancelled();
    final missingPre = [
      for (final c in unique)
        if (!existingPre.containsKey(c.id)) c,
    ];
    if (missingPre.isEmpty) {
      await _assertPluginUnchanged(installId, row);
      checkCancelled();
      return [for (final c in cards) TrackId(existingPre[c.id]!)];
    }

    final data = await _config.read(installId);
    checkCancelled();
    final stored = await _storage.read(installId);
    checkCancelled();
    final linkRule = linkRuleOf(manifest, data.values, stored.json);
    final rules = _readRules?.call() ?? LibraryReadRules.defaults;
    final grouping = _albumGrouping?.call() ?? AlbumGrouping.defaults;
    final languages = await _languages(missingPre, rules);
    checkCancelled();
    final langById = {
      for (var i = 0; i < missingPre.length; i++)
        missingPre[i].id: languages[i],
    };
    final stamp = _now();
    var inserted = false;
    var wroteRefs = false;
    final result = await _db.transaction(() async {
      final live = await _assertPluginUnchanged(installId, row);
      final liveSource = await _liveSourceByUid(sourceUid);
      final existing = liveSource == null
          ? const <String, int>{}
          : await _existingTrackIds(liveSource.id, locators);
      checkCancelled();
      final stillMissing = [
        for (final c in unique)
          if (!existing.containsKey(c.id)) c,
      ];
      if (stillMissing.isEmpty) {
        return [for (final c in cards) TrackId(existing[c.id]!)];
      }
      final source = await ensurePluginSource(_db, live, now: stamp);
      final edits = await _editsOf(stillMissing, source.sourceUid, const {});
      final states = <String, SongRefsState>{};
      final previous = <String, List<TrackName>>{};
      _useOriginals(states, previous, edits);
      final names = <String, CardLibraryNames>{};
      final snapshots = <OnlineCard>[];
      for (final incoming in stillMissing) {
        final state = states.putIfAbsent(incoming.id, SongRefsState.new);
        final card = _forWrite(incoming, state);
        snapshots.add(card);
        names[card.id] = cardLibraryNames(
          card,
          rules: rules.artistSplit,
          previous: previous[card.id] ?? const [],
          storedArtist: state.artist,
          storedAlbum: state.album,
        );
        state.apply(card);
      }
      final overlay = _CardOverlay(
        edits: edits,
        states: states,
        names: names,
        rules: rules,
        grouping: grouping,
        sourceId: source.sourceId,
      );
      final newIds = await upsertTrackSnapshots(_db, _db.tracks, [
        for (final card in snapshots)
          overlay.apply(
            card,
            cardTrackRow(
              card,
              libraryNames: names[card.id],
              storedAlbum: states[card.id]!.album,
              grouping: grouping,
              detectedLanguage: langById[card.id] ?? const Value.absent(),
              sourceId: source.sourceId,
              sourceUid: source.sourceUid,
              coverUrl: persistableCoverUrl(
                card.artworkUrl,
                typedHosts: linkRule.typedHosts,
                configValues: linkRule.configValues,
              ),
              webUrl: _webUrlValue(card.webUrl, linkRule),
              now: stamp,
            ),
          ),
      ]);
      final insertedById = {
        for (var i = 0; i < snapshots.length; i++) snapshots[i].id: newIds[i],
      };
      await _writeNames([
        for (final entry in names.entries)
          (
            trackId: insertedById[entry.key]!,
            fresh: true,
            names:
                overlay.names[entry.key] ??
                TrackNames({
                  TrackNameTable.artists: entry.value.names,
                  TrackNameTable.albumArtists: entry.value.owners,
                }),
          ),
      ]);
      wroteRefs = await _writeRefs(states, insertedById, edits);
      await _writeEdited(overlay, insertedById, const {}, stamp);
      await albumResolvePass(
        _db,
        grouping: grouping,
        baseTitleKeys: overlay.regroup,
      );
      checkCancelled();
      inserted = true;
      final allIds = {...existing, ...insertedById};
      return [for (final c in cards) TrackId(allIds[c.id]!)];
    });
    if (inserted) {
      _db.notifyUpdates({
        const TableUpdate('track_artists'),
        const TableUpdate('track_album_artists'),
        if (wroteRefs) const TableUpdate('track_details'),
      });
    }
    return result;
  }

  Future<PluginRow> _assertPluginUnchanged(
    String installId,
    PluginRow expected,
  ) async {
    final live = await _plugins.liveById(installId);
    if (live == null ||
        live.kind != expected.kind ||
        live.installedAt != expected.installedAt ||
        live.packageSha256 != expected.packageSha256) {
      throw const OnlineWriteRefused('plugin changed');
    }
    return live;
  }

  Future<Source?> _liveSourceByUid(String uid) => (_db.select(
    _db.sources,
  )..where((s) => s.uid.equals(uid) & s.deletedAt.isNull())).getSingleOrNull();

  Future<Map<String, int>> _existingTrackIds(
    int sourceId,
    List<String> locators,
  ) async {
    final ids = <String, int>{};
    const chunk = 500;
    for (var from = 0; from < locators.length; from += chunk) {
      final part = locators.sublist(
        from,
        from + chunk > locators.length ? locators.length : from + chunk,
      );
      final found = await _db
          .customSelect(
            'SELECT id, locator FROM tracks '
            'WHERE source_id = ? '
            'AND locator IN (${List.filled(part.length, '?').join(', ')})',
            variables: [
              Variable<int>(sourceId),
              for (final l in part) Variable<String>(l),
            ],
            readsFrom: {_db.tracks},
          )
          .get();
      for (final r in found) {
        ids[r.read<String>('locator')] = r.read<int>('id');
      }
    }
    return ids;
  }
}
