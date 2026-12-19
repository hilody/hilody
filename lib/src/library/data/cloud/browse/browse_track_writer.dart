import 'dart:async' show FutureOr, unawaited;

import 'package:drift/drift.dart' show TableUpdate, Value, Variable;
import 'package:logging/logging.dart';

import '../../../../database/database.dart' hide SavedItems;
import '../../../../database/playlist_entry_sql.dart';
import '../../../../database/remote_library_folders.dart';
import '../../../../database/track_snapshot_batch.dart';
import '../../../../foundation/async/cancel_token.dart';
import '../../../../media/domain/track_id.dart';
import '../../../../storage/data/subsonic/subsonic_client.dart';
import '../../../../storage/domain/cloud/browse/cloud_cards.dart';
import '../../../domain/membership/library_membership.dart';
import '../../../domain/membership/saved_items.dart';
import '../../../domain/scan/read_rules.dart';
import '../../../domain/scan/tag_read.dart';
import '../../membership/membership_writes.dart';
import '../../membership/saved_item_writes.dart';
import '../../playlists/playlist_repository.dart';
import '../../scan/track_row_builder.dart';
import '../cloud_accounts_query.dart';
import '../subsonic/subsonic_cover_import.dart';
import '../subsonic/subsonic_row_builder.dart';

/// Most browsed songs one [BrowseTrackWriter.addToLibrary] call takes.
const maxBrowseLibraryAdd = 1000;

const _sqlChunk = 500;
const _coverRefChunk = 250;
const _maxConcurrentCoverImports = 4;

final _log = Logger('library.cloud.browse_track_writer');

typedef _ExistingRow = ({
  int id,
  String status,
  String? scanError,
  String? albumBaseTitleKey,
});

typedef _EnsureOutcome = ({
  List<TrackId> ids,
  int sourceId,
  String sourceUid,
  String sourceKind,
  bool wroteNames,
  Set<String> affectedAlbumBaseTitles,
});

/// Receipt returned by [BrowseTrackWriter.saveAsNewPlaylist] so Undo can
/// delete the playlist and release only the remote tracks this save newly
/// added to the Library.
class SavedBrowsePlaylist {
  const SavedBrowsePlaylist({
    required this.playlistUid,
    required this.trackCount,
    this.addedToLibrary = const [],
  });

  final String playlistUid;
  final int trackCount;
  final List<TrackId> addedToLibrary;
}

/// Turns browsed cloud song items into `tracks` rows and adds them to the
/// library without duplicating existing rows or altering their tags.
class BrowseTrackWriter {
  BrowseTrackWriter(
    this._db, {
    this.covers,
    this.clientFor,
    int Function()? now,
    this.readRules,
    this.runLibraryPasses,
  }) : _now = now ?? (() => DateTime.now().millisecondsSinceEpoch);

  final AppDatabase _db;
  final SubsonicCoverImport? covers;
  final FutureOr<SubsonicClient?> Function(String uid)? clientFor;
  final int Function() _now;
  final LibraryReadRules Function()? readRules;
  final Future<void> Function(Set<String> baseTitleKeys)? runLibraryPasses;

  /// Ensures a `tracks` row exists for each item in [items] under [accountUid]
  /// and returns their ids in input order.
  ///
  /// Runs in one transaction, reading live library folders inside it. Existing
  /// `present`/`remote` rows are kept untouched (except clearing a stale
  /// `cloud_gone` error); `hidden`/`missing` rows are promoted to `present`
  /// (WebDAV inside a live folder) or `remote` without touching tags or user
  /// columns.
  Future<List<TrackId>> ensureTrack(
    String accountUid,
    List<CloudSongItem> items,
  ) async {
    final snapshot = _snapshotItems(items);
    if (snapshot.isEmpty) return const [];
    _validateItems(accountUid, snapshot);
    final stamp = _now();
    final outcome = await _db.transaction(
      () => _ensureInTx(accountUid, snapshot, stamp),
    );
    _notifyAfterCommit(outcome);
    await _resolveAlbums(outcome.affectedAlbumBaseTitles);
    return outcome.ids;
  }

  /// Ensures rows for [items] (1 to [maxBrowseLibraryAdd]) and marks the
  /// distinct `remote` rows as in-library in one transaction.
  ///
  /// After the transaction completes, asynchronously resolves the Subsonic
  /// client once and imports distinct cover references in the background with
  /// resolver and per-cover errors isolated and ignored. Call outside an outer
  /// transaction so background import starts only after a durable commit.
  Future<RemoteAdd> addToLibrary(
    String accountUid,
    List<CloudSongItem> items,
  ) async {
    final snapshot = _snapshotItems(items);
    _checkCount(snapshot, maxBrowseLibraryAdd);
    _validateItems(accountUid, snapshot);
    final stamp = _now();
    late _EnsureOutcome outcome;
    final added = await _db.transaction(() async {
      outcome = await _ensureInTx(accountUid, snapshot, stamp);
      return addRemoteWrite(_db, outcome.ids, stamp);
    });
    _notifyAfterCommit(outcome);
    await _resolveAlbums(outcome.affectedAlbumBaseTitles);
    if (outcome.sourceKind == SourceKind.subsonic) {
      _importCovers(outcome.sourceId, accountUid, snapshot);
    }
    return added;
  }

  /// Ensures rows for [songs] (1 to [maxBrowseLibraryAdd]; repeated locators
  /// count once, first wins) and saves the remote album or playlist in one
  /// transaction via [saveItemWrite].
  ///
  /// Kept on the class so test fakes can override it.
  Future<SavedItemSave> saveItem(
    String accountUid, {
    required String kind,
    required String remoteId,
    required SavedItemSnapshot snapshot,
    required List<CloudSongItem> songs,
    required bool complete,
    required bool capped,
  }) async {
    requireSavedItemKind(kind);
    final frozen = _snapshotItems(songs);
    _validateItems(accountUid, frozen);
    final unique = _dedupeItems(frozen);
    _checkCount(unique, maxBrowseLibraryAdd);
    final stamp = _now();
    late _EnsureOutcome outcome;
    final saved = await _db.transaction(() async {
      outcome = await _ensureInTx(accountUid, unique, stamp);
      return (await saveItemWrite(
        _db,
        sourceId: outcome.sourceId,
        sourceUid: outcome.sourceUid,
        kind: kind,
        remoteId: remoteId,
        snapshot: snapshot,
        ids: outcome.ids,
        complete: complete,
        capped: capped,
        now: stamp,
        createIfMissing: true,
      ))!;
    });
    _notifyAfterCommit(outcome);
    await _resolveAlbums(outcome.affectedAlbumBaseTitles);
    if (outcome.sourceKind == SourceKind.subsonic) {
      _importCovers(outcome.sourceId, accountUid, unique);
    }
    return saved;
  }

  /// Refreshes an already-saved remote album or playlist in one transaction.
  /// Returns `null` without writing track rows or importing covers when the
  /// item is not currently saved or [songs] is empty.
  ///
  /// Kept on the class so test fakes can override it.
  Future<SavedItemSave?> refreshSavedItem(
    String accountUid, {
    required String kind,
    required String remoteId,
    required SavedItemSnapshot snapshot,
    required List<CloudSongItem> songs,
    required bool complete,
    required bool capped,
  }) async {
    requireSavedItemKind(kind);
    final frozen = _snapshotItems(songs);
    if (frozen.isEmpty) return null;
    _validateItems(accountUid, frozen);
    final unique = _dedupeItems(frozen);
    _checkCount(unique, maxBrowseLibraryAdd);
    final ref = (sourceUid: accountUid, kind: kind, remoteId: remoteId);
    if (!await isSavedQuery(_db, ref)) return null;
    final stamp = _now();
    _EnsureOutcome? outcome;
    final saved = await _db.transaction(() async {
      if (!await isSavedQuery(_db, ref)) return null;
      final ensured = await _ensureInTx(accountUid, unique, stamp);
      final result = await saveItemWrite(
        _db,
        sourceId: ensured.sourceId,
        sourceUid: ensured.sourceUid,
        kind: kind,
        remoteId: remoteId,
        snapshot: snapshot,
        ids: ensured.ids,
        complete: complete,
        capped: capped,
        now: stamp,
        createIfMissing: false,
      );
      if (result != null) outcome = ensured;
      return result;
    });
    if (saved == null || outcome == null) return null;
    final committed = outcome!;
    _notifyAfterCommit(committed);
    await _resolveAlbums(committed.affectedAlbumBaseTitles);
    if (committed.sourceKind == SourceKind.subsonic) {
      _importCovers(committed.sourceId, accountUid, unique);
    }
    return saved;
  }

  /// Ensures rows for [songs] (1 to [maxBrowseLibraryAdd]; repeated locators
  /// count once, first wins) and creates a new playlist [name] holding them in
  /// one transaction, returning the newly library-added track ids for Undo.
  Future<SavedBrowsePlaylist> saveAsNewPlaylist(
    String accountUid, {
    required String name,
    required List<CloudSongItem> songs,
  }) async {
    final frozen = _snapshotItems(songs);
    _validateItems(accountUid, frozen);
    final unique = _dedupeItems(frozen);
    _checkCount(unique, maxBrowseLibraryAdd);
    final stamp = _now();
    late _EnsureOutcome outcome;
    final saved = await _db.transaction(() async {
      outcome = await _ensureInTx(accountUid, unique, stamp);
      final notInLibrary = await _db
          .customSelect(
            "SELECT id FROM tracks WHERE status = 'remote' AND in_library = 0 "
            'AND id IN $jsonEach',
            variables: [jsonList(outcome.ids.map((id) => id.value))],
          )
          .get();
      final addedToLibrary = [
        for (final row in notInLibrary) TrackId(row.read<int>('id')),
      ];
      final uid = await PlaylistRepository(
        _db,
        now: () => stamp,
      ).createPlaylist(name: name, tracks: outcome.ids);
      return SavedBrowsePlaylist(
        playlistUid: uid,
        trackCount: outcome.ids.length,
        addedToLibrary: addedToLibrary,
      );
    });
    _notifyAfterCommit(outcome);
    await _resolveAlbums(outcome.affectedAlbumBaseTitles);
    if (outcome.sourceKind == SourceKind.subsonic) {
      _importCovers(outcome.sourceId, accountUid, unique);
    }
    return saved;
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

  Future<void> _resolveAlbums(Set<String> baseTitleKeys) async {
    if (baseTitleKeys.isEmpty) return;
    final run = runLibraryPasses;
    if (run == null) return;
    try {
      await run(baseTitleKeys);
    } on Exception catch (e) {
      _log.warning('album grouping pass failed (${e.runtimeType})');
    }
  }

  void _checkCount(List<CloudSongItem> items, int max) {
    if (items.isEmpty || items.length > max) {
      throw ArgumentError.value(items.length, 'items', 'must be 1 to $max');
    }
  }

  void _validateItems(String accountUid, List<CloudSongItem> items) {
    for (final item in items) {
      if (item.locator.isEmpty) {
        throw ArgumentError.value(item.locator, 'locator', 'must not be empty');
      }
      if (item.accountUid.isNotEmpty && item.accountUid != accountUid) {
        throw ArgumentError.value(
          item.accountUid,
          'accountUid',
          'does not match $accountUid',
        );
      }
    }
  }

  Future<_EnsureOutcome> _ensureInTx(
    String accountUid,
    List<CloudSongItem> items,
    int now,
  ) async {
    final account = await CloudAccountsQuery(_db).live(accountUid);
    final source = account.source;
    final isWebDav = source.kind == SourceKind.webdav;
    final ranges = isWebDav
        ? [
            for (final folder in await liveRemoteLibraryFolders(_db, source.id))
              folderLocatorRange(folder.folderKey),
          ]
        : const <({String from, String to})?>[];

    final uniqueItems = <CloudSongItem>[];
    final seen = <String>{};
    for (final item in items) {
      if (seen.add(item.locator)) uniqueItems.add(item);
    }

    final existing = await _readExisting(source.id, [
      for (final item in uniqueItems) item.locator,
    ]);

    final idByLocator = <String, int>{};
    final promoteToPresent = <int>[];
    final promoteToRemote = <int>[];
    final clearGone = <int>[];
    final newPresent = <CloudSongItem>[];
    final newRemote = <CloudSongItem>[];

    for (final item in uniqueItems) {
      final row = existing[item.locator];
      if (row != null) {
        idByLocator[item.locator] = row.id;
        if (row.status == TrackStatus.hidden ||
            row.status == TrackStatus.missing) {
          if (isWebDav && _inLiveFolder(item.locator, ranges)) {
            promoteToPresent.add(row.id);
          } else {
            promoteToRemote.add(row.id);
          }
        } else if (row.scanError == 'cloud_gone') {
          clearGone.add(row.id);
        }
      } else {
        if (isWebDav && _inLiveFolder(item.locator, ranges)) {
          newPresent.add(item);
        } else {
          newRemote.add(item);
        }
      }
    }

    await _promoteExisting(promoteToPresent, TrackStatus.present, now);
    await _promoteExisting(promoteToRemote, TrackStatus.remote, now);
    await _clearCloudGone(clearGone, now);

    final rules = readRules?.call();
    final nameEntries = <TrackNamesEntry>[];
    final affectedAlbumBaseTitles = <String>{
      for (final item in uniqueItems)
        ?existing[item.locator]?.albumBaseTitleKey,
    };
    await _insertNew(
      source: source,
      isWebDav: isWebDav,
      items: newPresent,
      statusPolicy: SnapshotStatusPolicy.promoteHidden(TrackStatus.present),
      now: now,
      rules: rules,
      idByLocator: idByLocator,
      nameEntries: nameEntries,
      affectedAlbumBaseTitles: affectedAlbumBaseTitles,
    );
    await _insertNew(
      source: source,
      isWebDav: isWebDav,
      items: newRemote,
      statusPolicy: SnapshotStatusPolicy.remoteRef,
      now: now,
      rules: rules,
      idByLocator: idByLocator,
      nameEntries: nameEntries,
      affectedAlbumBaseTitles: affectedAlbumBaseTitles,
    );

    if (nameEntries.isNotEmpty) {
      await _writeNames(nameEntries);
    }

    return (
      ids: [for (final item in items) TrackId(idByLocator[item.locator]!)],
      sourceId: source.id,
      sourceUid: source.uid,
      sourceKind: source.kind,
      wroteNames: nameEntries.isNotEmpty,
      affectedAlbumBaseTitles: affectedAlbumBaseTitles,
    );
  }

  Future<Map<String, _ExistingRow>> _readExisting(
    int sourceId,
    List<String> locators,
  ) async {
    final out = <String, _ExistingRow>{};
    for (var from = 0; from < locators.length; from += _sqlChunk) {
      final end = from + _sqlChunk > locators.length
          ? locators.length
          : from + _sqlChunk;
      final part = locators.sublist(from, end);
      final rows = await _db
          .customSelect(
            'SELECT id, locator, status, scan_error, album_base_title_key '
            'FROM tracks '
            'WHERE source_id = ? '
            'AND locator IN (${List.filled(part.length, '?').join(', ')})',
            variables: [
              Variable<int>(sourceId),
              for (final l in part) Variable<String>(l),
            ],
            readsFrom: {_db.tracks},
          )
          .get();
      for (final r in rows) {
        out[r.read<String>('locator')] = (
          id: r.read<int>('id'),
          status: r.read<String>('status'),
          scanError: r.readNullable<String>('scan_error'),
          albumBaseTitleKey: r.readNullable<String>('album_base_title_key'),
        );
      }
    }
    return out;
  }

  Future<void> _promoteExisting(
    List<int> ids,
    String targetStatus,
    int now,
  ) async {
    if (ids.isEmpty) return;
    for (var from = 0; from < ids.length; from += _sqlChunk) {
      final end = from + _sqlChunk > ids.length ? ids.length : from + _sqlChunk;
      final part = ids.sublist(from, end);
      await _db.customUpdate(
        'UPDATE tracks SET status = ?, missing_since = NULL, '
        "scan_error = CASE WHEN scan_error = 'cloud_gone' THEN NULL ELSE scan_error END, "
        'updated_at = ? '
        'WHERE id IN (${List.filled(part.length, '?').join(', ')}) '
        "AND status IN ('${TrackStatus.hidden}', '${TrackStatus.missing}')",
        variables: [
          Variable<String>(targetStatus),
          Variable<int>(now),
          for (final id in part) Variable<int>(id),
        ],
        updates: {_db.tracks},
      );
    }
  }

  Future<void> _clearCloudGone(List<int> ids, int now) async {
    if (ids.isEmpty) return;
    for (var from = 0; from < ids.length; from += _sqlChunk) {
      final end = from + _sqlChunk > ids.length ? ids.length : from + _sqlChunk;
      final part = ids.sublist(from, end);
      await _db.customUpdate(
        'UPDATE tracks SET scan_error = NULL, updated_at = ? '
        'WHERE id IN (${List.filled(part.length, '?').join(', ')}) '
        "AND scan_error = 'cloud_gone'",
        variables: [
          Variable<int>(now),
          for (final id in part) Variable<int>(id),
        ],
        updates: {_db.tracks},
      );
    }
  }

  Future<void> _insertNew({
    required Source source,
    required bool isWebDav,
    required List<CloudSongItem> items,
    required SnapshotStatusPolicy statusPolicy,
    required int now,
    required LibraryReadRules? rules,
    required Map<String, int> idByLocator,
    required List<TrackNamesEntry> nameEntries,
    required Set<String> affectedAlbumBaseTitles,
  }) async {
    if (items.isEmpty) return;
    final builtTracks = [
      for (final item in items)
        isWebDav
            ? _buildWebDavRow(item, source, now, rules)
            : _buildSubsonicBrowseRow(item, source, now, rules),
    ];
    for (final built in builtTracks) {
      if (built.row.albumBaseTitleKey.value case final key?) {
        affectedAlbumBaseTitles.add(key);
      }
    }
    final ids = await upsertTrackSnapshots(_db, _db.tracks, [
      for (final built in builtTracks) built.row,
    ], statusPolicy: statusPolicy);

    final coverRefs = <({int trackId, String coverSrc})>[];
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      final id = ids[i];
      idByLocator[item.locator] = id;
      nameEntries.add((trackId: id, names: builtTracks[i].names, fresh: true));
      if (!isWebDav) {
        final coverRef = item.serverTags?.coverRef;
        if (coverRef != null && coverRef.trim().isNotEmpty) {
          coverRefs.add((trackId: id, coverSrc: coverRef));
        }
      }
    }
    if (coverRefs.isNotEmpty) {
      await _writeCoverRefs(coverRefs);
    }
  }

  Future<void> _writeCoverRefs(
    List<({int trackId, String coverSrc})> refs,
  ) async {
    for (var from = 0; from < refs.length; from += _coverRefChunk) {
      final end = from + _coverRefChunk > refs.length
          ? refs.length
          : from + _coverRefChunk;
      final part = refs.sublist(from, end);
      await _db.customInsert(
        'INSERT INTO track_details (track_id, cover_src) VALUES '
        '${List.filled(part.length, '(?, ?)').join(', ')} '
        'ON CONFLICT (track_id) DO UPDATE SET cover_src = excluded.cover_src',
        variables: [
          for (final entry in part) ...[
            Variable<int>(entry.trackId),
            Variable<String>(entry.coverSrc),
          ],
        ],
        updates: {_db.trackDetails},
      );
    }
  }

  BuiltTrack _buildWebDavRow(
    CloudSongItem item,
    Source source,
    int now,
    LibraryReadRules? rules,
  ) {
    final built = buildSnapshotRow(
      sourceId: source.id,
      sourceUid: source.uid,
      locator: item.locator,
      relPath: item.relPath.isEmpty ? item.locator : item.relPath,
      mtimeMs: null,
      sizeBytes: item.sizeBytes,
      revision: item.revision,
      read: TagRead(path: item.locator),
      now: now,
      readRules: rules,
    );
    return BuiltTrack(
      row: built.row.copyWith(tagsVersion: const Value(0)),
      names: built.names,
    );
  }

  BuiltTrack _buildSubsonicBrowseRow(
    CloudSongItem item,
    Source source,
    int now,
    LibraryReadRules? rules,
  ) {
    final tags = item.serverTags;
    return buildSubsonicTrackRow(
      sourceId: source.id,
      sourceUid: source.uid,
      locator: item.locator,
      sizeBytes: item.sizeBytes,
      revision: item.revision,
      now: now,
      readRules: rules,
      title: tags?.title,
      artists: tags?.artists ?? const [],
      album: tags?.album,
      albumArtists: tags?.albumArtists ?? const [],
      genres: tags?.genres ?? const [],
      composers: tags?.composers ?? const [],
      year: tags?.year,
      trackNo: tags?.trackNo,
      discNo: tags?.discNo,
      durationMs: tags?.durationMs,
      bitrate: tags?.bitrate,
      codec: tags?.codec,
    );
  }

  Future<void> _writeNames(List<TrackNamesEntry> entries) async {
    const limit = snapshotBatchMaxVariables ~/ 4;
    var count = 0;
    final batch = <TrackNamesEntry>[];
    for (final entry in entries) {
      var entryMax = 0;
      for (final list in entry.names.lists.values) {
        if (list.length > entryMax) entryMax = list.length;
      }
      if (batch.isNotEmpty &&
          (count + entryMax > limit || batch.length == _sqlChunk)) {
        await writeTrackNamesBatch(_db, batch);
        batch.clear();
        count = 0;
      }
      batch.add(entry);
      count += entryMax;
    }
    if (batch.isNotEmpty) {
      await writeTrackNamesBatch(_db, batch);
    }
  }

  void _notifyAfterCommit(_EnsureOutcome outcome) {
    if (outcome.wroteNames) {
      _db.notifyUpdates({
        for (final t in TrackNameTable.values) TableUpdate(t.table),
      });
    }
  }

  void _importCovers(
    int sourceId,
    String accountUid,
    List<CloudSongItem> items,
  ) {
    final coverImport = covers;
    final resolveClient = clientFor;
    if (coverImport == null || resolveClient == null) return;
    final refs = <String>[];
    final seen = <String>{};
    for (final item in items) {
      final ref = item.serverTags?.coverRef;
      if (ref != null && ref.trim().isNotEmpty && seen.add(ref)) {
        refs.add(ref);
      }
    }
    if (refs.isEmpty) return;
    unawaited(
      _runCoverImport(coverImport, resolveClient, sourceId, accountUid, refs),
    );
  }

  Future<void> _runCoverImport(
    SubsonicCoverImport coverImport,
    FutureOr<SubsonicClient?> Function(String uid) resolveClient,
    int sourceId,
    String accountUid,
    List<String> refs,
  ) async {
    final SubsonicClient? client;
    try {
      await Future<void>.value();
      client = await resolveClient(accountUid);
    } on Exception catch (e) {
      _log.warning('cover import client lookup failed (${e.runtimeType})');
      return;
    }
    if (client == null) return;
    final resolved = client;
    var next = 0;
    final workerCount = refs.length < _maxConcurrentCoverImports
        ? refs.length
        : _maxConcurrentCoverImports;
    Future<void> worker() async {
      while (next < refs.length) {
        final ref = refs[next++];
        try {
          await coverImport.load(sourceId, ref, resolved, CancelToken());
        } on Exception catch (e) {
          // Keep individual cover failures isolated.
          _log.warning('cover import failed (${e.runtimeType})');
        }
      }
    }

    await Future.wait([for (var i = 0; i < workerCount; i++) worker()]);
  }
}

List<CloudSongItem> _snapshotItems(List<CloudSongItem> items) =>
    List<CloudSongItem>.unmodifiable([for (final item in items) item.frozen()]);

List<CloudSongItem> _dedupeItems(List<CloudSongItem> items) {
  final seen = <String>{};
  return [
    for (final item in items)
      if (seen.add(item.locator)) item,
  ];
}

bool _inLiveFolder(String locator, List<({String from, String to})?> ranges) {
  for (final range in ranges) {
    if (range == null) return true;
    if (locator.compareTo(range.from) >= 0 && locator.compareTo(range.to) < 0) {
      return true;
    }
  }
  return false;
}
