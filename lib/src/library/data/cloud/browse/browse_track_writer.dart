import 'dart:async' show FutureOr, unawaited;
import 'dart:convert' show jsonEncode;

import 'package:drift/drift.dart' show TableUpdate, Value, Variable;
import 'package:logging/logging.dart';

import '../../../../database/database.dart' hide SavedItems, TrackEdits;
import '../../../../database/playlist_entry_sql.dart';
import '../../../../database/remote_library_folders.dart';
import '../../../../database/track_relocate.dart';
import '../../../../database/track_snapshot_batch.dart';
import '../../../../foundation/async/cancel_token.dart';
import '../../../../media/domain/track_id.dart';
import '../../../../storage/data/subsonic/subsonic_client.dart';
import '../../../../storage/domain/cloud/browse/cloud_cards.dart';
import '../../../../storage/domain/cloud/storage_provider.dart';
import '../../../../storage/domain/cloud/webdav_sidecar_match.dart';
import '../../../domain/membership/library_membership.dart';
import '../../../domain/membership/saved_items.dart';
import '../../../domain/scan/read_rules.dart';
import '../../../domain/scan/tag_read.dart';
import '../../../domain/tags/extra_tags.dart'
    show mergeExtraTags, replayGainEquals, updateExtraTagsReplayGain;
import '../../edits/track_edits_store.dart';
import '../../membership/membership_writes.dart';
import '../../membership/saved_item_writes.dart';
import '../../playlists/playlist_repository.dart';
import '../../scan/track_row_builder.dart';
import '../cloud_accounts_query.dart';
import '../subsonic/subsonic_cover_import.dart';
import '../subsonic/subsonic_row_builder.dart';
import '../webdav/webdav_browse_cover_import.dart';

/// Most browsed songs one [BrowseTrackWriter.addToLibrary] call takes.
const maxBrowseLibraryAdd = 1000;

/// Most distinct covers imported eagerly by one [BrowseTrackWriter.ensureTrack]
/// call (for example when playing a browsed album or search list).
const maxBrowseEnsureCoverImports = 16;

const _sqlChunk = 500;
const _coverRefChunk = 250;
const _webDavDetailsChunk = 200;
const _maxConcurrentCoverImports = 4;

final _log = Logger('library.cloud.browse_track_writer');

typedef _ExistingRow = ({
  int id,
  String uid,
  String status,
  String? revision,
  String? scanError,
  String? albumBaseTitleKey,
  String? coverKey,
  String? coverSrc,
  String? lrcLocator,
  String? lrcRevision,
  String? extraTags,
});

typedef _GoneCandidate = ({
  int id,
  String uid,
  String locator,
  String title,
  String? artist,
  String? album,
  int? durationMs,
  String? albumBaseTitleKey,
  String? coverKey,
  String? coverSrc,
  String? extraTags,
});

typedef _RelinkKey = ({
  String title,
  String artist,
  String album,
  int durationMs,
});

typedef _WebDavSidecarRow = ({
  int trackId,
  String? lrcLocator,
  String? lrcRevision,
  String? coverSrc,
});

typedef _NoLrcHint = ({String locator, String? revision});

typedef _EnsureOutcome = ({
  List<TrackId> ids,
  int sourceId,
  String sourceUid,
  String sourceKind,
  bool wroteNames,
  Set<String> affectedAlbumBaseTitles,
  List<CloudSongItem> missingCoverItems,
  List<_NoLrcHint> noWebDavLrc,
  Set<String> updatedWebDavLrc,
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
    this.webDavCovers,
    this.webDavProviderFor,
    this.onNoWebDavLrc,
    this.onWebDavLrcUpdated,
    int Function()? now,
    this.readRules,
    this.runLibraryPasses,
  }) : _now = now ?? (() => DateTime.now().millisecondsSinceEpoch);

  final AppDatabase _db;
  final SubsonicCoverImport? covers;
  final FutureOr<SubsonicClient?> Function(String uid)? clientFor;
  final WebDavBrowseCoverImport? webDavCovers;
  final FutureOr<StorageProvider?> Function(String uid)? webDavProviderFor;
  final void Function(String uid, String lrcLocator, {String? revision})?
  onNoWebDavLrc;
  final void Function(String uid, String lrcLocator)? onWebDavLrcUpdated;
  final int Function() _now;
  final LibraryReadRules Function()? readRules;
  final Future<void> Function(Set<String> baseTitleKeys)? runLibraryPasses;

  /// Ensures a `tracks` row exists for each item in [items] under [accountUid]
  /// and returns their ids in input order.
  ///
  /// Runs in one transaction, reading live library folders inside it. Existing
  /// `present`/`remote` rows are kept untouched (except clearing a stale
  /// `cloud_gone` error and updating remote cover/sidecar refs);
  /// `hidden`/`missing` rows are promoted to `present` (WebDAV inside a live
  /// folder) or `remote` without touching tags or user columns.
  ///
  /// After commit, asynchronously imports missing covers (bounded to
  /// [maxBrowseEnsureCoverImports] distinct covers, prioritizing
  /// [priorityIndex] when given) off the playback path so Now Playing and the
  /// mini player display artwork for browsed songs.
  Future<List<TrackId>> ensureTrack(
    String accountUid,
    List<CloudSongItem> items, {
    int? priorityIndex,
  }) async {
    final snapshot = _snapshotItems(items);
    if (snapshot.isEmpty) return const [];
    _validateItems(accountUid, snapshot);
    final stamp = _now();
    final outcome = await _db.transaction(
      () => _ensureInTx(accountUid, snapshot, stamp),
    );
    _notifyAfterCommit(outcome);
    _syncWebDavLyricsCache(outcome, accountUid);
    await _resolveAlbums(outcome.affectedAlbumBaseTitles);
    final priorityLocator =
        priorityIndex != null &&
            priorityIndex >= 0 &&
            priorityIndex < snapshot.length
        ? snapshot[priorityIndex].locator
        : null;
    _importMissingCovers(
      outcome,
      accountUid,
      maxRefs: maxBrowseEnsureCoverImports,
      priorityLocator: priorityLocator,
    );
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
      outcome = await _ensureInTx(
        accountUid,
        snapshot,
        stamp,
        relinkGone: true,
      );
      return addRemoteWrite(_db, outcome.ids, stamp);
    });
    _notifyAfterCommit(outcome);
    _syncWebDavLyricsCache(outcome, accountUid);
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
      outcome = await _ensureInTx(accountUid, unique, stamp, relinkGone: true);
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
    _syncWebDavLyricsCache(outcome, accountUid);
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
      final ensured = await _ensureInTx(
        accountUid,
        unique,
        stamp,
        relinkGone: true,
      );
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
    _syncWebDavLyricsCache(committed, accountUid);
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
      outcome = await _ensureInTx(accountUid, unique, stamp, relinkGone: true);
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
    _syncWebDavLyricsCache(outcome, accountUid);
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
    int now, {
    bool relinkGone = false,
  }) async {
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
    final missingCoverItems = <CloudSongItem>[];
    final missingCoverLocators = <String>{};
    final existingCoverRefs = <({int trackId, String? coverSrc})>[];
    final existingExtraTags = <({int trackId, String? extraTags})>[];
    final backfillPresentWebDavDetails = <_WebDavSidecarRow>[];
    final replaceRemoteWebDavDetails = <_WebDavSidecarRow>[];
    final resetWebDavCoverIds = <int>[];
    final noWebDavLrc = <_NoLrcHint>[];
    final updatedWebDavLrc = <String>{};

    void enqueueMissingCover(CloudSongItem item) {
      if (missingCoverLocators.add(item.locator)) {
        missingCoverItems.add(item);
      }
    }

    void recordWebDavLyricsHint(CloudSongItem item, String? trackRevision) {
      final lrc = item.lrcLocator;
      if (lrc != null && lrc.isNotEmpty) {
        updatedWebDavLrc.add(lrc);
      } else if (item.sidecarsListed) {
        final derived = derivedWebDavLrcLocator(item.locator);
        if (derived != null) {
          noWebDavLrc.add((locator: derived, revision: trackRevision));
        }
      }
    }

    for (final item in uniqueItems) {
      final row = existing[item.locator];
      if (row != null) {
        idByLocator[item.locator] = row.id;
        final willBePresent =
            row.status == TrackStatus.present ||
            ((row.status == TrackStatus.hidden ||
                    row.status == TrackStatus.missing) &&
                isWebDav &&
                _inLiveFolder(item.locator, ranges));
        if (row.status == TrackStatus.hidden ||
            row.status == TrackStatus.missing) {
          if (willBePresent) {
            promoteToPresent.add(row.id);
          } else {
            promoteToRemote.add(row.id);
          }
        } else if (row.scanError == 'cloud_gone') {
          clearGone.add(row.id);
        }
        if (row.coverKey == null) {
          enqueueMissingCover(item);
          if (!isWebDav) {
            final coverRef = item.serverTags?.coverRef?.trim();
            if (coverRef != null &&
                coverRef.isNotEmpty &&
                row.coverSrc != coverRef) {
              existingCoverRefs.add((trackId: row.id, coverSrc: coverRef));
            }
          }
        }
        if (!isWebDav &&
            row.revision == item.revision &&
            replayGainEquals(row.extraTags)) {
          final tags = item.serverTags;
          if (tags != null &&
              !replayGainEquals(
                null,
                rgTrackGain: tags.rgTrackGain,
                rgTrackPeak: tags.rgTrackPeak,
                rgAlbumGain: tags.rgAlbumGain,
                rgAlbumPeak: tags.rgAlbumPeak,
              )) {
            final nextExtra = updateExtraTagsReplayGain(
              row.extraTags,
              preserveDescription: true,
              rgTrackGain: tags.rgTrackGain,
              rgTrackPeak: tags.rgTrackPeak,
              rgAlbumGain: tags.rgAlbumGain,
              rgAlbumPeak: tags.rgAlbumPeak,
            );
            if (nextExtra != row.extraTags) {
              existingExtraTags.add((trackId: row.id, extraTags: nextExtra));
            }
          }
        }
        if (isWebDav) {
          if (willBePresent) {
            // Preserve scanned Library ownership: only backfill null sidecars.
            final lrc =
                row.lrcLocator == null &&
                    item.lrcLocator != null &&
                    item.lrcLocator!.isNotEmpty
                ? item.lrcLocator
                : null;
            final coverSrc = row.coverKey == null && row.coverSrc == null
                ? _webDavCoverSrc(item)
                : null;
            if (lrc != null || coverSrc != null) {
              backfillPresentWebDavDetails.add((
                trackId: row.id,
                lrcLocator: lrc,
                lrcRevision: lrc == null ? null : item.lrcRevision,
                coverSrc: coverSrc,
              ));
            }
          } else {
            // Browsed remote WebDAV row: refresh changed/removed sidecars.
            final hasExplicitLrc =
                item.lrcLocator != null && item.lrcLocator!.isNotEmpty;
            final nextLrc = hasExplicitLrc
                ? item.lrcLocator
                : (item.sidecarsListed ? null : row.lrcLocator);
            final nextLrcRev = hasExplicitLrc
                ? item.lrcRevision
                : (item.sidecarsListed ? null : row.lrcRevision);
            final itemCoverSrc = _webDavCoverSrc(item);
            final nextCoverSrc =
                itemCoverSrc ?? (item.sidecarsListed ? null : row.coverSrc);
            final lrcChanged =
                nextLrc != row.lrcLocator || nextLrcRev != row.lrcRevision;
            final coverChanged = nextCoverSrc != row.coverSrc;
            if (lrcChanged || coverChanged) {
              replaceRemoteWebDavDetails.add((
                trackId: row.id,
                lrcLocator: nextLrc,
                lrcRevision: nextLrcRev,
                coverSrc: nextCoverSrc,
              ));
            }
            if (coverChanged) {
              resetWebDavCoverIds.add(row.id);
              if (nextCoverSrc != null) {
                enqueueMissingCover(item);
              }
            }
            recordWebDavLyricsHint(item, row.revision);
          }
        }
      } else {
        enqueueMissingCover(item);
        if (isWebDav && _inLiveFolder(item.locator, ranges)) {
          newPresent.add(item);
        } else {
          newRemote.add(item);
          if (isWebDav) {
            recordWebDavLyricsHint(item, item.revision);
          }
        }
      }
    }

    await _promoteExisting(promoteToPresent, TrackStatus.present, now);
    await _promoteExisting(promoteToRemote, TrackStatus.remote, now);
    await _clearCloudGone(clearGone, now);
    if (existingCoverRefs.isNotEmpty) {
      await _writeCoverRefs(existingCoverRefs);
    }
    if (existingExtraTags.isNotEmpty) {
      await _writeExtraTags(existingExtraTags);
    }
    if (backfillPresentWebDavDetails.isNotEmpty) {
      await _backfillWebDavSidecars(backfillPresentWebDavDetails);
    }
    if (replaceRemoteWebDavDetails.isNotEmpty) {
      await _replaceWebDavSidecars(replaceRemoteWebDavDetails);
    }
    if (resetWebDavCoverIds.isNotEmpty) {
      await _resetWebDavCovers(resetWebDavCoverIds, now);
    }

    final rules = readRules?.call();
    final nameEntries = <TrackNamesEntry>[];
    final affectedAlbumBaseTitles = <String>{
      for (final item in uniqueItems)
        ?existing[item.locator]?.albumBaseTitleKey,
    };

    var remainingNewRemote = newRemote;
    final skipCoverLocators = <String>{};
    if (relinkGone && !isWebDav && newRemote.isNotEmpty) {
      remainingNewRemote = await _relinkGoneSubsonic(
        source: source,
        items: newRemote,
        now: now,
        rules: rules,
        idByLocator: idByLocator,
        nameEntries: nameEntries,
        affectedAlbumBaseTitles: affectedAlbumBaseTitles,
        skipCoverLocators: skipCoverLocators,
      );
    }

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
      items: remainingNewRemote,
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

    final filteredMissingCovers = skipCoverLocators.isEmpty
        ? missingCoverItems
        : [
            for (final item in missingCoverItems)
              if (!skipCoverLocators.contains(item.locator)) item,
          ];

    return (
      ids: [for (final item in items) TrackId(idByLocator[item.locator]!)],
      sourceId: source.id,
      sourceUid: source.uid,
      sourceKind: source.kind,
      wroteNames: nameEntries.isNotEmpty,
      affectedAlbumBaseTitles: affectedAlbumBaseTitles,
      missingCoverItems: filteredMissingCovers,
      noWebDavLrc: noWebDavLrc,
      updatedWebDavLrc: updatedWebDavLrc,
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
            'SELECT t.id, t.uid, t.locator, t.status, t.revision, t.scan_error, '
            't.album_base_title_key, t.cover_key, td.cover_src, '
            'td.lrc_locator, td.lrc_revision, td.extra_tags '
            'FROM tracks t '
            'LEFT JOIN track_details td ON td.track_id = t.id '
            'WHERE t.source_id = ? '
            'AND t.locator IN (${List.filled(part.length, '?').join(', ')})',
            variables: [
              Variable<int>(sourceId),
              for (final l in part) Variable<String>(l),
            ],
            readsFrom: {_db.tracks, _db.trackDetails},
          )
          .get();
      for (final r in rows) {
        out[r.read<String>('locator')] = (
          id: r.read<int>('id'),
          uid: r.read<String>('uid'),
          status: r.read<String>('status'),
          revision: r.readNullable<String>('revision'),
          scanError: r.readNullable<String>('scan_error'),
          albumBaseTitleKey: r.readNullable<String>('album_base_title_key'),
          coverKey: r.readNullable<String>('cover_key'),
          coverSrc: r.readNullable<String>('cover_src'),
          lrcLocator: r.readNullable<String>('lrc_locator'),
          lrcRevision: r.readNullable<String>('lrc_revision'),
          extraTags: r.readNullable<String>('extra_tags'),
        );
      }
    }
    return out;
  }

  Future<List<CloudSongItem>> _relinkGoneSubsonic({
    required Source source,
    required List<CloudSongItem> items,
    required int now,
    required LibraryReadRules? rules,
    required Map<String, int> idByLocator,
    required List<TrackNamesEntry> nameEntries,
    required Set<String> affectedAlbumBaseTitles,
    required Set<String> skipCoverLocators,
  }) async {
    final builtByItem = <CloudSongItem, BuiltTrack>{};
    final itemKeys = <CloudSongItem, _RelinkKey?>{};
    final incomingCounts = <_RelinkKey, int>{};
    final candidateTitles = <String>{};
    for (final item in items) {
      final built = _buildSubsonicBrowseRow(item, source, now, rules);
      builtByItem[item] = built;
      final key = _relinkKey(
        title: built.row.title.value,
        artist: built.row.artist.value,
        album: built.row.album.value,
        durationMs: built.row.durationMs.value,
      );
      itemKeys[item] = key;
      if (key != null) {
        incomingCounts[key] = (incomingCounts[key] ?? 0) + 1;
        candidateTitles.add(key.title);
      }
    }
    if (candidateTitles.isEmpty) return items;

    final titleList = candidateTitles.toList();
    final goneByKey = <_RelinkKey, List<_GoneCandidate>>{};
    final editsByUid = <String, UsableTrackEdit>{};
    // Edited display titles cannot narrow the search. Fetch those rows once.
    for (final part in <List<String>>[
      const [],
      for (var from = 0; from < titleList.length; from += _sqlChunk)
        titleList.skip(from).take(_sqlChunk).toList(),
    ]) {
      final filter = part.isEmpty
          ? 'te.track_uid IS NOT NULL'
          : "te.track_uid IS NULL AND t.title IN (${List.filled(part.length, '?').join(', ')})";
      final goneRows = await _db
          .customSelect(
            'SELECT t.id, t.uid, t.locator, t.title, t.artist, t.album, t.duration_ms, '
            't.album_base_title_key, t.cover_key, td.cover_src, td.extra_tags, '
            'te.track_uid AS edit_uid, te.edits AS edit_edits, te.source AS edit_source, '
            'te.source_kind AS edit_source_kind, te.version AS edit_version, '
            'te.updated_at AS edit_updated_at '
            'FROM tracks t '
            'LEFT JOIN track_details td ON td.track_id = t.id '
            'LEFT JOIN track_edits te ON te.track_uid = t.uid '
            "WHERE t.source_id = ? AND t.scan_error = 'cloud_gone' "
            "AND t.status = '${TrackStatus.remote}' "
            'AND $filter',
            variables: [
              Variable<int>(source.id),
              for (final title in part) Variable<String>(title),
            ],
            readsFrom: {_db.tracks, _db.trackDetails, _db.trackEdits},
          )
          .get();
      for (final r in goneRows) {
        final candidateId = r.read<int>('id');
        final candidateUid = r.read<String>('uid');
        final candidate = (
          id: candidateId,
          uid: candidateUid,
          locator: r.read<String>('locator'),
          title: r.read<String>('title'),
          artist: r.readNullable<String>('artist'),
          album: r.readNullable<String>('album'),
          durationMs: r.readNullable<int>('duration_ms'),
          albumBaseTitleKey: r.readNullable<String>('album_base_title_key'),
          coverKey: r.readNullable<String>('cover_key'),
          coverSrc: r.readNullable<String>('cover_src'),
          extraTags: r.readNullable<String>('extra_tags'),
        );
        final _RelinkKey? key;
        if (r.readNullable<String>('edit_uid') != null) {
          // Match edited tracks strictly against their stored raw source values;
          // if source is absent or corrupt, treat the signal as too weak to relink.
          final decoded = decodeTrackEditRow(
            trackUid: candidateUid,
            editsJson: r.read<String>('edit_edits'),
            sourceJson: r.readNullable<String>('edit_source'),
            sourceKind: r.read<String>('edit_source_kind'),
            version: r.read<int>('edit_version'),
            updatedAt: r.read<int>('edit_updated_at'),
          );
          if (decoded is! UsableTrackEdit || decoded.source == null) {
            continue;
          }
          editsByUid[candidateUid] = decoded;
          final src = decoded.source!;
          key = _relinkKey(
            title: src.title,
            artist: src.artists.isEmpty ? null : src.artists.join('; '),
            album: src.album,
            durationMs: candidate.durationMs,
          );
        } else {
          key = _relinkKey(
            title: candidate.title,
            artist: candidate.artist,
            album: candidate.album,
            durationMs: candidate.durationMs,
          );
        }
        if (key != null) {
          (goneByKey[key] ??= []).add(candidate);
        }
      }
    }
    if (goneByKey.isEmpty) return items;

    final remaining = <CloudSongItem>[];
    final relinkedCoverRefs = <({int trackId, String? coverSrc})>[];
    final relinkedExtraTags = <({int trackId, String? extraTags})>[];
    for (final item in items) {
      final key = itemKeys[item];
      final matches = key == null ? null : goneByKey[key];
      if (key == null ||
          matches == null ||
          matches.length != 1 ||
          incomingCounts[key] != 1) {
        remaining.add(item);
        continue;
      }
      final candidate = matches.single;
      final relocated = await relocateTrack(
        _db,
        source.id,
        candidate.id,
        item.locator,
        '',
        now,
      );
      if (relocated is! Relocated) {
        remaining.add(item);
        continue;
      }
      final storedEdit = editsByUid[candidate.uid];
      final tags = item.serverTags;
      final rawFields = _browseFields(item);
      final merged = await mergeTrackEditInTx(
        _db,
        storedEdit: storedEdit,
        read: TagRead(path: '', fields: rawFields),
        now: now,
      );
      final built = merged.applied
          ? _buildSubsonicBrowseRow(
              item,
              source,
              now,
              rules,
              overrideFields: merged.overrideFields,
            )
          : builtByItem[item]!;
      final rawCoverRef = tags?.coverRef?.trim();
      final nextCoverRef = rawCoverRef != null && rawCoverRef.isNotEmpty
          ? rawCoverRef
          : null;
      final coverChanged = candidate.coverSrc != nextCoverRef;
      // Refresh all browse tags and invalidate obsolete artwork while leaving
      // revision unset so the next detail getSong still runs a full tag write.
      final relinkedRow = built.row.copyWith(
        revision: const Value(null),
        coverKey: coverChanged ? const Value(null) : const Value.absent(),
        coverScanVersion: coverChanged ? const Value(0) : const Value.absent(),
        coverError: coverChanged ? const Value(null) : const Value.absent(),
      );
      await upsertTrackSnapshot(
        _db,
        _db.tracks,
        relinkedRow,
        statusPolicy: SnapshotStatusPolicy.remoteRef,
      );
      nameEntries.add((
        trackId: candidate.id,
        names: built.names,
        fresh: false,
      ));
      idByLocator[item.locator] = candidate.id;
      if (candidate.albumBaseTitleKey case final base?) {
        affectedAlbumBaseTitles.add(base);
      }
      if (built.row.albumBaseTitleKey.value case final nextBase?) {
        affectedAlbumBaseTitles.add(nextBase);
      }
      if (coverChanged) {
        relinkedCoverRefs.add((trackId: candidate.id, coverSrc: nextCoverRef));
      } else if (candidate.coverKey != null) {
        skipCoverLocators.add(item.locator);
      }
      if (merged.applied) {
        final effective = merged.overrideFields!;
        final nextExtra = mergeExtraTags(
          candidate.extraTags,
          releaseDate: effective.releaseDate,
          description: effective.description,
          rgTrackGain: effective.rgTrackGain,
          rgTrackKind: effective.rgTrackKind,
          rgTrackPeak: effective.rgTrackPeak,
          rgAlbumGain: effective.rgAlbumGain,
          rgAlbumKind: effective.rgAlbumKind,
          rgAlbumPeak: effective.rgAlbumPeak,
        );
        await upsertTrackDetails(
          _db,
          TrackDetailsCompanion(
            trackId: Value(candidate.id),
            comment: Value(effective.comment),
            extraTags: Value(nextExtra),
          ),
        );
      } else {
        final rgChanged = !replayGainEquals(
          candidate.extraTags,
          rgTrackGain: tags?.rgTrackGain,
          rgTrackPeak: tags?.rgTrackPeak,
          rgAlbumGain: tags?.rgAlbumGain,
          rgAlbumPeak: tags?.rgAlbumPeak,
        );
        if (rgChanged) {
          final nextExtra = updateExtraTagsReplayGain(
            candidate.extraTags,
            preserveDescription: true,
            rgTrackGain: tags?.rgTrackGain,
            rgTrackPeak: tags?.rgTrackPeak,
            rgAlbumGain: tags?.rgAlbumGain,
            rgAlbumPeak: tags?.rgAlbumPeak,
          );
          if (nextExtra != candidate.extraTags) {
            relinkedExtraTags.add((
              trackId: candidate.id,
              extraTags: nextExtra,
            ));
          }
        }
      }
    }
    if (relinkedCoverRefs.isNotEmpty) {
      await _writeCoverRefs(relinkedCoverRefs);
    }
    if (relinkedExtraTags.isNotEmpty) {
      await _writeExtraTags(relinkedExtraTags);
    }
    return remaining;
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

  TagFields? _browseFields(CloudSongItem item) {
    final tags = item.serverTags;
    return tags == null
        ? null
        : subsonicTagFields(
            title: tags.title,
            artists: tags.artists,
            album: tags.album,
            albumArtists: tags.albumArtists,
            genres: tags.genres,
            composers: tags.composers,
            year: tags.year,
            trackNo: tags.trackNo,
            discNo: tags.discNo,
            durationMs: tags.durationMs,
            bitrate: tags.bitrate,
            codec: tags.codec,
            rgTrackGain: tags.rgTrackGain,
            rgTrackPeak: tags.rgTrackPeak,
            rgAlbumGain: tags.rgAlbumGain,
            rgAlbumPeak: tags.rgAlbumPeak,
          );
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
    final uids = await allocateTrackUids(
      _db,
      source.uid,
      items.map((item) => item.locator),
      local: false,
    );
    final edits = await readTrackEditsByUids(_db, uids.values);
    final builtTracks = <BuiltTrack>[];
    final edited = <String>{};
    for (final item in items) {
      final uid = uids[item.locator]!;
      final edit = edits[uid];
      TagFields? fields;
      if (edit is UsableTrackEdit) {
        final merged = await mergeTrackEditInTx(
          _db,
          storedEdit: edit,
          read: TagRead(
            path: item.locator,
            fields: isWebDav ? null : _browseFields(item),
          ),
          now: now,
        );
        fields = merged.overrideFields;
        edited.add(item.locator);
      }
      builtTracks.add(
        isWebDav
            ? _buildWebDavRow(
                item,
                source,
                now,
                rules,
                overrideFields: fields,
                editedDescription:
                    edit is UsableTrackEdit && edit.editsDescription,
              )
            : _buildSubsonicBrowseRow(
                item,
                source,
                now,
                rules,
                overrideFields: fields,
              ),
      );
    }
    for (final built in builtTracks) {
      if (built.row.albumBaseTitleKey.value case final key?) {
        affectedAlbumBaseTitles.add(key);
      }
    }
    final ids = await upsertTrackSnapshots(_db, _db.tracks, [
      for (final built in builtTracks)
        built.row.copyWith(uid: Value(uids[built.row.locator.value]!)),
    ], statusPolicy: statusPolicy);

    final coverRefs = <({int trackId, String? coverSrc})>[];
    final extraTagRows = <({int trackId, String? extraTags})>[];
    final webDavSidecars = <_WebDavSidecarRow>[];
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      final id = ids[i];
      idByLocator[item.locator] = id;
      nameEntries.add((trackId: id, names: builtTracks[i].names, fresh: true));
      final details = builtTracks[i].details;
      final hasEdit = edited.contains(item.locator);
      if (hasEdit && details != null) {
        await upsertTrackDetails(
          _db,
          TrackDetailsCompanion(
            trackId: Value(id),
            comment: details.comment,
            extraTags: details.extraTags,
          ),
        );
      }
      if (!isWebDav) {
        final coverRef = item.serverTags?.coverRef?.trim();
        if (coverRef != null && coverRef.isNotEmpty) {
          coverRefs.add((trackId: id, coverSrc: coverRef));
        }
        final tags = item.serverTags;
        final extra = hasEdit || tags == null
            ? null
            : updateExtraTagsReplayGain(
                null,
                rgTrackGain: tags.rgTrackGain,
                rgTrackPeak: tags.rgTrackPeak,
                rgAlbumGain: tags.rgAlbumGain,
                rgAlbumPeak: tags.rgAlbumPeak,
              );
        if (extra != null) {
          extraTagRows.add((trackId: id, extraTags: extra));
        }
      } else {
        final lrc = item.lrcLocator;
        final hasLrc = lrc != null && lrc.isNotEmpty;
        final coverSrc = _webDavCoverSrc(item);
        if (hasLrc || coverSrc != null) {
          webDavSidecars.add((
            trackId: id,
            lrcLocator: hasLrc ? lrc : null,
            lrcRevision: hasLrc ? item.lrcRevision : null,
            coverSrc: coverSrc,
          ));
        }
      }
    }
    if (coverRefs.isNotEmpty) {
      await _writeCoverRefs(coverRefs);
    }
    if (extraTagRows.isNotEmpty) {
      await _writeExtraTags(extraTagRows);
    }
    if (webDavSidecars.isNotEmpty) {
      await _backfillWebDavSidecars(webDavSidecars);
    }
  }

  Future<void> _backfillWebDavSidecars(List<_WebDavSidecarRow> entries) async {
    for (var from = 0; from < entries.length; from += _webDavDetailsChunk) {
      final end = from + _webDavDetailsChunk > entries.length
          ? entries.length
          : from + _webDavDetailsChunk;
      final part = entries.sublist(from, end);
      await _db.customInsert(
        'INSERT INTO track_details (track_id, lrc_locator, lrc_revision, cover_src) VALUES '
        '${List.filled(part.length, '(?, ?, ?, ?)').join(', ')} '
        'ON CONFLICT (track_id) DO UPDATE SET '
        'lrc_locator = COALESCE(excluded.lrc_locator, track_details.lrc_locator), '
        'lrc_revision = CASE WHEN excluded.lrc_locator IS NOT NULL '
        'THEN excluded.lrc_revision ELSE track_details.lrc_revision END, '
        'cover_src = COALESCE(excluded.cover_src, track_details.cover_src)',
        variables: [
          for (final entry in part) ...[
            Variable<int>(entry.trackId),
            Variable<String>(entry.lrcLocator),
            Variable<String>(entry.lrcRevision),
            Variable<String>(entry.coverSrc),
          ],
        ],
        updates: {_db.trackDetails},
      );
    }
  }

  Future<void> _replaceWebDavSidecars(List<_WebDavSidecarRow> entries) async {
    for (var from = 0; from < entries.length; from += _webDavDetailsChunk) {
      final end = from + _webDavDetailsChunk > entries.length
          ? entries.length
          : from + _webDavDetailsChunk;
      final part = entries.sublist(from, end);
      await _db.customInsert(
        'INSERT INTO track_details (track_id, lrc_locator, lrc_revision, cover_src) VALUES '
        '${List.filled(part.length, '(?, ?, ?, ?)').join(', ')} '
        'ON CONFLICT (track_id) DO UPDATE SET '
        'lrc_locator = excluded.lrc_locator, '
        'lrc_revision = excluded.lrc_revision, '
        'cover_src = excluded.cover_src',
        variables: [
          for (final entry in part) ...[
            Variable<int>(entry.trackId),
            Variable<String>(entry.lrcLocator),
            Variable<String>(entry.lrcRevision),
            Variable<String>(entry.coverSrc),
          ],
        ],
        updates: {_db.trackDetails},
      );
    }
  }

  Future<void> _resetWebDavCovers(List<int> ids, int now) async {
    for (var from = 0; from < ids.length; from += _sqlChunk) {
      final end = from + _sqlChunk > ids.length ? ids.length : from + _sqlChunk;
      final part = ids.sublist(from, end);
      await _db.customUpdate(
        'UPDATE tracks SET cover_key = NULL, cover_scan_version = 0, '
        'cover_error = NULL, updated_at = ? '
        'WHERE id IN (${List.filled(part.length, '?').join(', ')})',
        variables: [
          Variable<int>(now),
          for (final id in part) Variable<int>(id),
        ],
        updates: {_db.tracks},
      );
    }
  }

  Future<void> _writeCoverRefs(
    List<({int trackId, String? coverSrc})> refs,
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

  Future<void> _writeExtraTags(
    List<({int trackId, String? extraTags})> entries,
  ) async {
    for (var from = 0; from < entries.length; from += _coverRefChunk) {
      final end = from + _coverRefChunk > entries.length
          ? entries.length
          : from + _coverRefChunk;
      final part = entries.sublist(from, end);
      await _db.customInsert(
        'INSERT INTO track_details (track_id, extra_tags) VALUES '
        '${List.filled(part.length, '(?, ?)').join(', ')} '
        'ON CONFLICT (track_id) DO UPDATE SET extra_tags = excluded.extra_tags',
        variables: [
          for (final entry in part) ...[
            Variable<int>(entry.trackId),
            Variable<String>(entry.extraTags),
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
    LibraryReadRules? rules, {
    TagFields? overrideFields,
    required bool editedDescription,
  }) {
    return buildSnapshotRow(
      overrideFields: overrideFields,
      editedDescription: editedDescription,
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
      tagsVersion: 0,
    );
  }

  BuiltTrack _buildSubsonicBrowseRow(
    CloudSongItem item,
    Source source,
    int now,
    LibraryReadRules? rules, {
    TagFields? overrideFields,
  }) {
    final tags = item.serverTags;
    return buildSubsonicTrackRow(
      sourceId: source.id,
      sourceUid: source.uid,
      locator: item.locator,
      sizeBytes: item.sizeBytes,
      revision: item.revision,
      now: now,
      readRules: rules,
      overrideFields: overrideFields,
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
      rgTrackGain: tags?.rgTrackGain,
      rgTrackPeak: tags?.rgTrackPeak,
      rgAlbumGain: tags?.rgAlbumGain,
      rgAlbumPeak: tags?.rgAlbumPeak,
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

  void _syncWebDavLyricsCache(_EnsureOutcome outcome, String accountUid) {
    if (outcome.sourceKind != SourceKind.webdav) return;
    final clear = onWebDavLrcUpdated;
    if (clear != null) {
      for (final locator in outcome.updatedWebDavLrc) {
        clear(accountUid, locator);
      }
    }
    final mark = onNoWebDavLrc;
    if (mark != null) {
      for (final hint in outcome.noWebDavLrc) {
        mark(accountUid, hint.locator, revision: hint.revision);
      }
    }
  }

  void _importMissingCovers(
    _EnsureOutcome outcome,
    String accountUid, {
    int? maxRefs,
    String? priorityLocator,
  }) {
    if (outcome.missingCoverItems.isEmpty) return;
    final ordered = _prioritizeCoverItems(
      outcome.missingCoverItems,
      priorityLocator,
    );
    if (outcome.sourceKind == SourceKind.subsonic) {
      _importCovers(outcome.sourceId, accountUid, ordered, maxRefs: maxRefs);
    } else if (outcome.sourceKind == SourceKind.webdav) {
      _importWebDavCovers(
        outcome.sourceId,
        accountUid,
        ordered,
        maxRefs: maxRefs,
      );
    }
  }

  List<CloudSongItem> _prioritizeCoverItems(
    List<CloudSongItem> items,
    String? priorityLocator,
  ) {
    if (priorityLocator == null) return items;
    final idx = items.indexWhere((item) => item.locator == priorityLocator);
    if (idx <= 0) return items;
    return [...items.sublist(idx), ...items.sublist(0, idx)];
  }

  void _importCovers(
    int sourceId,
    String accountUid,
    List<CloudSongItem> items, {
    int? maxRefs,
  }) {
    final coverImport = covers;
    final resolveClient = clientFor;
    if (coverImport == null || resolveClient == null) return;
    final refs = <String>[];
    final seen = <String>{};
    for (final item in items) {
      final ref = item.serverTags?.coverRef;
      if (ref != null && ref.trim().isNotEmpty && seen.add(ref)) {
        refs.add(ref);
        if (maxRefs != null && refs.length >= maxRefs) break;
      }
    }
    if (refs.isEmpty) return;
    unawaited(
      _runCoverImport(coverImport, resolveClient, sourceId, accountUid, refs),
    );
  }

  void _importWebDavCovers(
    int sourceId,
    String accountUid,
    List<CloudSongItem> items, {
    int? maxRefs,
  }) {
    final coverImport = webDavCovers;
    final resolveProvider = webDavProviderFor;
    if (coverImport == null || resolveProvider == null) return;
    final refs = <({String coverLocator, String coverSrc})>[];
    final seen = <String>{};
    for (final item in items) {
      final locator = item.coverLocator;
      final coverSrc = _webDavCoverSrc(item);
      if (locator != null &&
          locator.isNotEmpty &&
          coverSrc != null &&
          seen.add(coverSrc)) {
        refs.add((coverLocator: locator, coverSrc: coverSrc));
        if (maxRefs != null && refs.length >= maxRefs) break;
      }
    }
    if (refs.isEmpty) return;
    unawaited(
      _runWebDavCoverImport(
        coverImport,
        resolveProvider,
        sourceId,
        accountUid,
        refs,
      ),
    );
  }

  Future<void> _runWebDavCoverImport(
    WebDavBrowseCoverImport coverImport,
    FutureOr<StorageProvider?> Function(String uid) resolveProvider,
    int sourceId,
    String accountUid,
    List<({String coverLocator, String coverSrc})> refs,
  ) async {
    final StorageProvider? provider;
    try {
      await Future<void>.value();
      provider = await resolveProvider(accountUid);
    } on Exception catch (e) {
      _log.warning(
        'webdav cover import provider lookup failed (${e.runtimeType})',
      );
      return;
    }
    if (provider == null) return;
    final resolved = provider;
    var next = 0;
    final workerCount = refs.length < _maxConcurrentCoverImports
        ? refs.length
        : _maxConcurrentCoverImports;
    Future<void> worker() async {
      while (next < refs.length) {
        final ref = refs[next++];
        try {
          await coverImport.load(
            sourceId,
            coverLocator: ref.coverLocator,
            coverSrc: ref.coverSrc,
            provider: resolved,
            cancel: CancelToken(),
          );
        } on Exception catch (e) {
          _log.warning('webdav cover import failed (${e.runtimeType})');
        }
      }
    }

    await Future.wait([for (var i = 0; i < workerCount; i++) worker()]);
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

String? _webDavCoverSrc(CloudSongItem item) {
  final locator = item.coverLocator;
  if (locator == null || locator.isEmpty) return null;
  final rev = item.coverRevision;
  return rev == null ? locator : jsonEncode([locator, rev]);
}

_RelinkKey? _relinkKey({
  required String? title,
  required String? artist,
  required String? album,
  required int? durationMs,
}) {
  final t = title?.trim();
  final a = artist?.trim();
  final al = album?.trim();
  if (t == null ||
      t.isEmpty ||
      a == null ||
      a.isEmpty ||
      al == null ||
      al.isEmpty ||
      durationMs == null ||
      durationMs <= 0) {
    return null;
  }
  return (title: t, artist: a, album: al, durationMs: durationMs);
}
