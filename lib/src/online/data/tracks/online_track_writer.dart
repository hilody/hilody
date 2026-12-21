import 'package:drift/drift.dart';
import 'package:logging/logging.dart';

import '../../../database/app_database.dart';
import '../../../database/playlist_entry_sql.dart';
import '../../../database/row_uids.dart';
import '../../../database/tables.dart';
import '../../../database/track_visibility.dart';
import '../../../database/track_names_write.dart';
import '../../../database/track_snapshot_batch.dart';
import '../../../database/track_snapshot.dart' show allocateTrackUids;
import '../../../database/track_details_write.dart';
import '../../../library/data/edits/track_edits_store.dart';
import '../../../library/data/scan/track_row_builder.dart';
import '../../../library/domain/scan/tag_read.dart';
import '../../../media/domain/library_keys.dart' show albumTitleKeyWith;
import '../../../library/data/membership/membership_writes.dart';
import '../../../library/data/membership/saved_item_writes.dart';
import '../../../library/data/playlists/playlist_repository.dart';
import '../../../library/data/scan/title_language.dart';
import '../../../library/domain/membership/library_membership.dart';
import '../../../library/domain/membership/saved_items.dart';
import '../../../library/domain/scan/album_grouping.dart';
import '../../../library/domain/scan/read_rules.dart';
import '../../../library/domain/scan/title_language.dart';
import '../../../media/domain/track_id.dart';
import '../../../plugins/data/store/plugin_config_store.dart';
import '../../../plugins/data/store/plugin_row_types.dart';
import '../../../plugins/data/store/plugin_rows.dart';
import '../../../plugins/data/store/plugin_storage_store.dart';
import '../../../plugins/domain/package/plugin_kind.dart';
import '../../domain/contract/online_card.dart';
import '../../domain/tracks/cover_rule.dart';
import '../lookup/link_rule_inputs.dart';
import 'card_library_names.dart';
import 'card_refs.dart';
import 'card_track_row.dart';
import 'plugin_source_rows.dart';

part 'online_saved_item_writes.dart';
part 'online_track_inserts.dart';

final _log = Logger('online.tracks.writer');

/// Most cards one [OnlineTrackWriter.upsertCards] call takes.
const maxUpsertCards = 200;

/// Most cards one [OnlineTrackWriter.saveAsNewPlaylist] call takes.
const maxPlaylistCards = 1000;

/// The plugin cannot be written for: not installed, removed, not a
/// streaming plugin, its stored `plugin.json` no longer parses, or it was
/// removed, reinstalled or updated while the write was starting.
class OnlineWriteRefused implements Exception {
  const OnlineWriteRefused(this.reason);

  /// A fixed text; never plugin data.
  final String reason;

  @override
  String toString() => 'OnlineWriteRefused($reason)';
}

/// Thrown by [OnlineTrackWriter.insertMissingCards] when the caller's
/// `cancelled` predicate flips before the write commits; the transaction is
/// rolled back with nothing written or notified.
class OnlineWriteCancelled implements Exception {
  const OnlineWriteCancelled();

  @override
  String toString() => 'OnlineWriteCancelled';
}

class SavedOnlinePlaylist {
  const SavedOnlinePlaylist({
    required this.playlistUid,
    required this.trackCount,
    this.addedToLibrary = const [],
  });

  final String playlistUid;
  final int trackCount;
  final List<TrackId> addedToLibrary;
}

// A page title can fill a gap, but cannot rename or relink a saved album.
OnlineCard _forWrite(OnlineCard card, SongRefsState state) {
  final album = card.album;
  if (album == null) return card;
  if (album.name.trim().isEmpty) return card.withoutAlbum();
  if (card.albumInferred && (state.album?.trim().isNotEmpty ?? false)) {
    if (state.album != album.name || state.refs.album != null) {
      return card.withoutAlbum();
    }
  }
  return card;
}

/// Creates tracks only on user actions. Browsing can refresh albums of
/// existing Library songs. Each page or action is one transaction.
class OnlineTrackWriter {
  OnlineTrackWriter(
    this._db,
    this._plugins,
    this._config,
    this._storage, {
    int Function()? now,
    this._detector = const RustTitleLanguageDetector(),
    this._readRules,
    this._albumGrouping,
  }) : _now = now ?? (() => DateTime.now().millisecondsSinceEpoch);

  final AppDatabase _db;
  final PluginRows _plugins;
  final PluginConfigStore _config;
  final PluginStorageStore _storage;
  final int Function() _now;
  final TitleLanguageDetector _detector;
  final LibraryReadRules Function()? _readRules;
  final AlbumGrouping Function()? _albumGrouping;

  /// Only touch existing members of this live install. A sparse card
  /// preserves the saved artist credits and all unrelated snapshot fields.
  Future<void> refreshAlbums(
    String installId,
    Iterable<OnlineCard> cards,
  ) async {
    final albums = <String, OnlineCard>{};
    for (final c in cards) {
      if (c.kind != OnlineCardKind.track ||
          c.album == null ||
          c.album!.name.trim().isEmpty) {
        continue;
      }
      if (!c.albumInferred || !albums.containsKey(c.id)) albums[c.id] = c;
    }
    if (albums.isEmpty) return;
    final rules = _readRules?.call().artistSplit;
    final grouping = _albumGrouping?.call() ?? AlbumGrouping.defaults;
    var changed = false;
    var wroteRefs = false;
    await _db.transaction(() async {
      final live = await _plugins.liveById(installId);
      if (live == null || live.kind != PluginKind.streaming.wire) return;
      final uid = sourceUidForRemote(
        SourceKind.plugin,
        pluginSourceAccount(live),
        installId,
      );
      final source =
          await (_db.select(_db.sources)
                ..where((s) => s.uid.equals(uid) & s.deletedAt.isNull()))
              .getSingleOrNull();
      if (source == null) return;
      final (states, previous, ids) = await _readRefStates(
        source.id,
        albums.keys.toList(),
        libraryOnly: true,
      );
      final updates = <int, TracksCompanion>{};
      final names = <TrackNamesEntry>[];
      for (final MapEntry(key: locator, value: state) in states.entries) {
        final album = _forWrite(albums[locator]!, state).album;
        if (album == null) continue;
        if (state.album == album.name &&
            (album.id == null || state.refs.album?.id == album.id)) {
          continue;
        }
        final id = ids[locator]!;
        final card = OnlineCard(
          kind: OnlineCardKind.track,
          id: locator,
          title: '',
          album: album,
        );
        final credits = cardLibraryNames(
          card,
          previous: previous[card.id]!,
          storedArtist: state.artist,
          rules: rules,
        );
        state.apply(card);
        updates[id] = cardAlbumColumns(
          state.album,
          credits.albumKey,
          grouping: grouping,
        );
        names.add((
          trackId: id,
          fresh: false,
          names: TrackNames({TrackNameTable.albumArtists: credits.owners}),
        ));
      }
      if (updates.isEmpty) return;
      await _db.batch((batch) {
        for (final e in updates.entries) {
          batch.update(_db.tracks, e.value, where: (t) => t.id.equals(e.key));
        }
      });
      await writeTrackNamesBatch(
        _db,
        names,
        tables: const [TrackNameTable.albumArtists],
      );
      wroteRefs = await _writeRefs(states, ids);
      changed = true;
    });
    if (changed) {
      _db.notifyUpdates({
        const TableUpdate('track_album_artists'),
        if (wroteRefs) const TableUpdate('track_details'),
      });
    }
  }

  /// Save the snapshots and add the distinct remote rows atomically.
  Future<RemoteAdd> addToLibrary(
    String installId,
    List<OnlineCard> cards,
  ) async {
    _checkCount(cards, maxPlaylistCards);
    return _write(
      installId,
      cards,
      (db, _, ids, now) => addRemoteWrite(db, ids, now),
    );
  }

  Future<List<Value<String?>>> _languages(
    List<OnlineCard> cards,
    LibraryReadRules rules,
  ) async {
    if (rules.languageSource == LanguageSource.tagOnly) {
      return List.filled(cards.length, const Value(null));
    }
    final titles = [for (final card in cards) card.title];
    try {
      if (_detector case final RustTitleLanguageDetector native) {
        return await native.detectForWrite(titles);
      }
      final codes = await _detector.detect(titles);
      if (codes.length == cards.length) {
        return codes.map(Value<String?>.new).toList();
      }
    } catch (e) {
      // Language enrichment cannot prevent playback or saving a song.
      _log.warning('title language failed: ${e.runtimeType}');
    }
    return List.filled(cards.length, const Value.absent());
  }

  /// Creates or refreshes the track rows of [cards] (1 to
  /// [maxUpsertCards], tracks only) of the install [installId] and returns
  /// their ids in the order of [cards].
  Future<List<TrackId>> upsertCards(
    String installId,
    List<OnlineCard> cards,
  ) async {
    _checkCount(cards, maxUpsertCards);
    return _write(installId, cards, (db, _, ids, now) async => ids);
  }

  /// Inserts only track cards of [installId] that have no existing row for
  /// `(source, rel_path)` and returns every card's id in input order.
  /// Existing rows are left untouched (no snapshot, names, refs or language
  /// refresh, and no table notifications when nothing new is inserted).
  /// When [cancelled] returns true after preparation reads or inside the
  /// transaction before committing, rolls back and throws
  /// [OnlineWriteCancelled] without writing or notifying.
  /// An empty list returns `[]` without throwing.
  Future<List<TrackId>> insertMissingCards(
    String installId,
    List<OnlineCard> cards, {
    bool Function()? cancelled,
  }) => _insertMissingCards(installId, cards, cancelled: cancelled);

  /// Writes [cards] (1 to [maxPlaylistCards]; a repeated id counts once,
  /// the first wins) and a new playlist [name] holding them, in one
  /// transaction. A bad name throws and nothing is kept.
  Future<SavedOnlinePlaylist> saveAsNewPlaylist(
    String installId, {
    required String name,
    required List<OnlineCard> cards,
  }) async {
    _checkCount(cards, maxPlaylistCards);
    final seen = <String>{};
    final unique = [
      for (final card in cards)
        if (seen.add(card.id)) card,
    ];
    final now = _now();
    return _write(installId, unique, (db, _, ids, _) async {
      final notInLibrary = await db
          .customSelect(
            "SELECT id FROM tracks WHERE status = 'remote' AND in_library = 0 "
            'AND id IN $jsonEach',
            variables: [jsonList(ids.map((id) => id.value))],
          )
          .get();
      final addedToLibrary = [
        for (final row in notInLibrary) TrackId(row.read<int>('id')),
      ];
      final uid = await PlaylistRepository(
        db,
        now: () => now,
      ).createPlaylist(name: name, tracks: ids);
      return SavedOnlinePlaylist(
        playlistUid: uid,
        trackCount: ids.length,
        addedToLibrary: addedToLibrary,
      );
    }, now: now);
  }

  /// Deletes [playlistUid] and removes the songs in [addedToLibrary] that no
  /// other live writable playlist or saved item holds, in one transaction.
  /// Returns `false` (leaving all tracks untouched) when the playlist is
  /// already gone.
  Future<bool> undoSaveAsNewPlaylist(
    String playlistUid,
    Iterable<TrackId> addedToLibrary,
  ) => _db.transaction(() async {
    final deleted = await PlaylistRepository(_db).deletePlaylist(playlistUid);
    if (!deleted) return false;
    await releaseUnheldWrite(_db, addedToLibrary, _now());
    return true;
  });

  void _checkCount(List<OnlineCard> cards, int max) {
    if (cards.isEmpty || cards.length > max) {
      throw ArgumentError.value(cards.length, 'cards', 'must be 1 to $max');
    }
  }

  Future<R> _write<R>(
    String installId,
    List<OnlineCard> cards,
    Future<R> Function(
      AppDatabase db,
      PluginSourceRef source,
      List<TrackId> ids,
      int now,
    )
    finish, {
    int? now,
    Future<bool> Function(AppDatabase db, String sourceUid)? shouldWrite,
    R Function()? onSkipped,
  }) async {
    // Plugin store reads first: nothing of it runs inside the transaction.
    final row = await _plugins.liveById(installId);
    if (row == null || row.kind != PluginKind.streaming.wire) {
      throw const OnlineWriteRefused('plugin not installed or not streaming');
    }
    final manifest = _plugins.manifestOf(row);
    if (manifest == null) {
      throw const OnlineWriteRefused('plugin manifest unreadable');
    }
    final data = await _config.read(installId);
    final linkRule = linkRuleOf(
      manifest,
      data.values,
      (await _storage.read(installId)).json,
    );
    final hosts = linkRule.manifestHosts;
    final configValues = linkRule.configValues;
    final rules = _readRules?.call() ?? LibraryReadRules.defaults;
    final grouping = _albumGrouping?.call() ?? AlbumGrouping.defaults;
    final languages = await _languages(cards, rules);
    final stamp = now ?? _now();
    var wroteRefs = false;
    var skipped = false;
    final result = await _db.transaction(() async {
      // The plugin may have been removed, reinstalled or updated since the
      // read above: the rows written must belong to the plugin as it is now.
      final live = await _assertPluginUnchanged(installId, row);
      if (shouldWrite != null) {
        final uid = sourceUidForRemote(
          SourceKind.plugin,
          pluginSourceAccount(live),
          installId,
        );
        if (!await shouldWrite(_db, uid)) {
          skipped = true;
          return onSkipped!();
        }
      }
      final source = await ensurePluginSource(_db, live, now: stamp);
      // The stored text and blobs must be read before the upsert replaces
      // the text they are compared with.
      final (states, previous, _) = await _readRefStates(
        source.sourceId,
        {for (final card in cards) card.id}.toList(),
      );
      final names = <String, CardLibraryNames>{};
      final snapshots = <OnlineCard>[];
      for (final incoming in cards) {
        final state = states.putIfAbsent(incoming.id, SongRefsState.new);
        final card = _forWrite(incoming, state);
        snapshots.add(card);
        names[card.id] = cardLibraryNames(
          card,
          rules: rules.artistSplit,
          previous: names[card.id]?.names ?? previous[card.id] ?? const [],
          storedArtist: state.artist,
          storedAlbum: state.album,
        );
        state.apply(card);
      }
      // One multi-row write for the whole window; a repeated card id is
      // merged by the helper like the old per-card loop did.
      final ids = [
        for (final id in await _writeCardSnapshots(
          source,
          states,
          names,
          rules,
          grouping,
          stamp,
          [
            for (final (i, card) in snapshots.indexed)
              cardTrackRow(
                card,
                libraryNames: names[card.id],
                storedAlbum: states[card.id]!.album,
                grouping: grouping,
                detectedLanguage: languages[i],
                sourceId: source.sourceId,
                sourceUid: source.sourceUid,
                coverUrl: persistableCoverUrl(
                  card.artworkUrl,
                  manifestHosts: hosts,
                  configValues: configValues,
                ),
                webUrl: _webUrlValue(card.webUrl, hosts, configValues),
                now: stamp,
              ),
          ],
        ))
          TrackId(id),
      ];
      final trackIds = {
        for (var i = 0; i < cards.length; i++) cards[i].id: ids[i].value,
      };
      await _writeNames([
        for (final entry in names.entries)
          (
            trackId: trackIds[entry.key]!,
            fresh: !previous.containsKey(entry.key),
            names: TrackNames({
              TrackNameTable.artists: entry.value.names,
              TrackNameTable.albumArtists: entry.value.owners,
            }),
          ),
      ]);
      wroteRefs = await _writeRefs(states, trackIds);
      return finish(_db, source, ids, stamp);
    });
    // After this writer's own transaction: drift forwards the notifications
    // of a rolled-back transaction as well, so none is sent from inside it.
    if (!skipped) {
      _db.notifyUpdates({
        const TableUpdate('track_artists'),
        const TableUpdate('track_album_artists'),
        if (wroteRefs) const TableUpdate('track_details'),
      });
    }
    return result;
  }

  /// Apply overrides before the first insert, including the insert-only path.
  /// Unedited cards keep the sparse column and structured credit semantics.
  Future<List<int>> _writeCardSnapshots(
    PluginSourceRef source,
    Map<String, SongRefsState> states,
    Map<String, CardLibraryNames> names,
    LibraryReadRules rules,
    AlbumGrouping grouping,
    int now,
    List<TracksCompanion> rows,
  ) async {
    final live = await readLiveTrackUidsByLocators(
      _db,
      source.sourceId,
      names.keys,
    );
    final uids = {
      ...live,
      ...await allocateTrackUids(
        _db,
        source.sourceUid,
        names.keys.where((l) => !live.containsKey(l)),
        local: false,
      ),
    };
    final edits = await readTrackEditsByUids(_db, uids.values);
    final edited = <String, ({int index, BuiltTrack built})>{};
    for (final (i, row) in rows.indexed) {
      final locator = row.locator.value;
      final uid = uids[locator]!;
      if (uid != row.uid.value) rows[i] = row.copyWith(uid: Value(uid));
      final edit = edits[uid];
      if (edit is! UsableTrackEdit) continue;
      final state = states[locator]!;
      final raw = TagFields(
        title: row.title.value,
        artists: row.artist.present
            ? [?row.artist.value]
            : edit.source?.artists ?? [?state.artist],
        album: row.album.present
            ? row.album.value
            : edit.source?.album ?? state.album,
        detectedLanguage: row.language.present
            ? row.language.value
            : edit.source?.detectedLanguage,
        durationMs: row.durationMs.present ? row.durationMs.value : null,
      );
      final read = TagRead(path: locator, fields: raw);
      final merged = await mergeTrackEditInTx(
        _db,
        storedEdit: edit,
        read: read,
        now: now,
      );
      final built = buildSnapshotRow(
        uid: uid,
        sourceId: source.sourceId,
        sourceUid: source.sourceUid,
        locator: locator,
        relPath: locator,
        mtimeMs: null,
        sizeBytes: null,
        revision: null,
        read: read,
        now: now,
        tagsVersion: 0,
        readRules: rules,
        overrideFields: merged.overrideFields,
        editedDescription: edit.editsDescription,
        forceWriteDetails: edit.touchesDetails,
      );
      final b = built.row;
      final base = b.albumBaseTitleKey.value;
      rows[i] = b.copyWith(
        coverUrl: row.coverUrl,
        webUrl: row.webUrl,
        durationMs: row.durationMs,
        coverScanVersion: const Value.absent(),
        coverError: const Value.absent(),
        albumTitleKey: Value(
          base == null
              ? null
              : albumTitleKeyWith(
                  baseTitleKey: base,
                  byYear: grouping.byYear,
                  year: b.year.value,
                ),
        ),
        albumArtistKey: grouping.byAlbumArtist || base == null
            ? b.albumBaseArtistKey
            : const Value(''),
      );
      edited[locator] = (index: i, built: built);
    }
    final ids = await upsertTrackSnapshots(_db, _db.tracks, rows);
    if (edited.isEmpty) return ids;
    final credits = <TrackNamesEntry>[];
    for (final MapEntry(key: locator, value: entry) in edited.entries) {
      final id = ids[entry.index];
      // Handle all four credit lists and fit refs around the saved text here.
      names.remove(locator);
      credits.add((
        trackId: id,
        names: entry.built.names,
        fresh: !live.containsKey(locator),
      ));
      final patch = entry.built.details;
      if (patch == null) continue;
      final state = states.remove(locator)!;
      final extra = patch.extraTags.value;
      final blob = fitCardRefs(extra, state.refs).blob;
      await upsertTrackDetails(
        _db,
        TrackDetailsCompanion(
          trackId: Value(id),
          comment: patch.comment,
          extraTags: Value(blob),
        ),
      );
    }
    await writeTrackNamesBatch(_db, credits);
    _db.notifyUpdates({
      for (final table in TrackNameTable.values) TableUpdate(table.table),
    });
    return ids;
  }

  /// Each inserted name binds four values. The owner list never exceeds
  /// the artist list, and each child table is written separately.
  Future<void> _writeNames(List<TrackNamesEntry> entries) async {
    const tables = [TrackNameTable.artists, TrackNameTable.albumArtists];
    const limit = snapshotBatchMaxVariables ~/ 4;
    var count = 0;
    final batch = <TrackNamesEntry>[];
    for (final entry in entries) {
      final credits = entry.names.lists[TrackNameTable.artists]!.length;
      if (count + credits > limit || batch.length == 500) {
        await writeTrackNamesBatch(_db, batch, tables: tables);
        batch.clear();
        count = 0;
      }
      batch.add(entry);
      count += credits;
    }
    await writeTrackNamesBatch(_db, batch, tables: tables);
  }

  /// Stored references and ordered credits, keyed by existing locator.
  /// An empty list distinguishes a creditless row from a fresh insert.
  Future<
    (Map<String, SongRefsState>, Map<String, List<TrackName>>, Map<String, int>)
  >
  _readRefStates(
    int sourceId,
    List<String> locators, {
    bool libraryOnly = false,
  }) async {
    final ids = <String, int>{};
    final membership = libraryOnly ? "AND ${onlineLibraryWhere('t')} " : '';
    final states = <String, SongRefsState>{};
    final previous = <String, List<TrackName>>{};
    const chunk = 500;
    for (var from = 0; from < locators.length; from += chunk) {
      final part = locators.sublist(
        from,
        from + chunk > locators.length ? locators.length : from + chunk,
      );
      final found = await _db
          .customSelect(
            'SELECT t.id, t.locator AS locator, t.artist AS artist, '
            't.album AS album, d.extra_tags AS extra_tags, a.artist_key, a.artist_name '
            'FROM tracks t LEFT JOIN track_details d ON d.track_id = t.id '
            'LEFT JOIN track_artists a ON a.track_id = t.id '
            'WHERE t.source_id = ? $membership'
            'AND t.locator IN (${List.filled(part.length, '?').join(', ')}) ORDER BY a.position',
            variables: [
              Variable<int>(sourceId),
              for (final l in part) Variable<String>(l),
            ],
            readsFrom: {_db.tracks, _db.trackDetails, _db.trackArtists},
          )
          .get();
      for (final r in found) {
        final locator = r.read<String>('locator');
        if (libraryOnly) ids[locator] = r.read<int>('id');
        final names = previous[locator] ??= <TrackName>[];
        if (r.readNullable<String>('artist_key') case final key?) {
          names.add((key: key, name: r.read<String>('artist_name')));
        }
        states[locator] ??= SongRefsState(
          artist: r.readNullable<String>('artist'),
          album: r.readNullable<String>('album'),
          raw: r.readNullable<String>('extra_tags'),
        );
      }
    }
    return (states, previous, ids);
  }

  /// Writes the blobs that changed (one multi-row upsert per chunk; the
  /// other `track_details` columns and `updated_at` stay); true when it
  /// wrote, so [_write] notifies `track_details`. A blob of another version,
  /// or one that cannot be written back, is left alone.
  Future<bool> _writeRefs(
    Map<String, SongRefsState> states,
    Map<String, int> trackIds,
  ) async {
    final changed = <(int, String?)>[];
    for (final MapEntry(:key, :value) in states.entries) {
      if (!canWriteCardRefs(value.raw)) continue;
      if (value.refs == value.stored) continue;
      final fit = fitCardRefs(value.raw, value.refs);
      if (fit.refs == value.stored) continue;
      changed.add((trackIds[key]!, fit.blob));
    }
    const chunk = snapshotBatchMaxVariables ~/ 2;
    for (var from = 0; from < changed.length; from += chunk) {
      final part = changed.sublist(
        from,
        from + chunk > changed.length ? changed.length : from + chunk,
      );
      await _db.customInsert(
        'INSERT INTO track_details (track_id, extra_tags) '
        'VALUES ${List.filled(part.length, '(?, ?)').join(', ')} '
        'ON CONFLICT (track_id) DO UPDATE SET extra_tags = excluded.extra_tags',
        variables: [
          for (final (id, blob) in part) ...[
            Variable<int>(id),
            Variable<String>(blob),
          ],
        ],
      );
    }
    return changed.isNotEmpty;
  }

  /// A card with a link the rule keeps stores it; a card with a link the rule
  /// refuses writes null (clears a stale stored link); a card without one
  /// leaves the stored value alone.
  Value<String?> _webUrlValue(
    String? link,
    Set<String> hosts,
    List<String> configValues,
  ) {
    if (link == null) return const Value.absent();
    return Value(
      persistableCoverUrl(
        link,
        manifestHosts: hosts,
        configValues: configValues,
      ),
    );
  }

  /// Saves a remote album or playlist and puts its tracks into the Library in
  /// one transaction. Members stay on the class so fakes can override them.
  Future<SavedItemSave> saveItem(
    String installId, {
    required String kind,
    required String remoteId,
    required SavedItemSnapshot snapshot,
    required List<OnlineCard> cards,
    required bool complete,
    required bool capped,
  }) => _saveItem(
    installId,
    kind: kind,
    remoteId: remoteId,
    snapshot: snapshot,
    cards: cards,
    complete: complete,
    capped: capped,
  );

  /// Refreshes an already-saved remote album or playlist; null when the item
  /// is not saved or [cards] has no tracks.
  Future<SavedItemSave?> refreshSavedItem(
    String installId, {
    required String kind,
    required String remoteId,
    required SavedItemSnapshot snapshot,
    required List<OnlineCard> cards,
    required bool complete,
    required bool capped,
  }) => _refreshSavedItem(
    installId,
    kind: kind,
    remoteId: remoteId,
    snapshot: snapshot,
    cards: cards,
    complete: complete,
    capped: capped,
  );
}
