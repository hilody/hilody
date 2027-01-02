import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show setEquals;

import '../../../database/app_database.dart';
import '../../../database/row_uids.dart';
import '../../../database/tables.dart' hide TrackEdits;
import '../../../database/track_visibility.dart';
import '../../../media/domain/remote_sources.dart';
import '../../../media/domain/track_id.dart';
import '../../../media/domain/track_info.dart';
import '../../../plugins/data/store/plugin_row_types.dart';
import '../../../plugins/data/store/plugin_rows.dart';
import '../../domain/contract/online_card.dart';
import '../../domain/match/play_result.dart';
import '../tracks/online_track_writer.dart';

/// A remembered version: its row and, unless it is a Library song, the
/// install it plays from.
typedef MatchedTrack = ({TrackId track, String? targetInstall});

/// What is remembered for one song, playable or not; [targetItemId] is the
/// song's id in [targetInstall].
typedef StoredMatch = ({
  TrackId track,
  String? targetInstall,
  String? targetItemId,
});

/// The versions songs play from (`play_matches`). Every write takes
/// `cancelled`: a lookup that was given up writes nothing and throws
/// [OnlineWriteCancelled].
class PlayMatchStore {
  PlayMatchStore(
    this._db,
    this._writer,
    this._plugins, {
    required this._loadRows,
    required this._remoteSources,
    int Function()? now,
  }) : _now = now ?? (() => DateTime.now().millisecondsSinceEpoch);

  final AppDatabase _db;
  final OnlineTrackWriter _writer;
  final PluginRows _plugins;
  final Future<List<TrackInfo>> Function(List<TrackId> ids) _loadRows;
  final RemoteSources Function() _remoteSources;
  final int Function() _now;

  /// The remembered version of [key] when it can still play, else null. A
  /// row that cannot play now stays: its source may come back.
  Future<TrackId?> reuse(PlayKey key, {bool Function()? cancelled}) async {
    final row =
        await (_db.select(_db.playMatches)..where(
              (m) =>
                  m.fromInstall.equals(key.installId) &
                  m.itemId.equals(key.itemId),
            ))
            .getSingleOrNull();
    if (row == null) return null;
    final install = row.targetInstall;
    if (install == null) return _libraryTrack(row.trackUid);
    if (_remoteSources().stateOfInstall(install) !=
        TrackSourceState.available) {
      return null;
    }
    final plugin = await _plugins.liveById(install);
    if (plugin == null || pluginSourceAccount(plugin) != row.targetAccount) {
      return null;
    }
    final card = _cardOf(row.targetCard);
    if (card == null) return null;
    try {
      // Insert only: a row that is still there keeps its names and cover.
      final ids = await _writer.insertMissingCards(install, [
        card,
      ], cancelled: cancelled);
      return ids.single;
    } on OnlineWriteRefused {
      return null;
    }
  }

  /// Every version remembered for a song of [fromInstall] whose row is still
  /// there, by the song's id: one read for a whole list.
  Stream<Map<String, MatchedTrack>> watchMatched(String fromInstall) => _db
      .customSelect(
        'SELECT m.item_id, m.target_install, t.id FROM play_matches m '
        'JOIN tracks t ON t.uid = m.track_uid WHERE m.from_install = ? '
        // A Library song the user removed is no longer its version.
        'AND (m.target_install IS NOT NULL OR ${visibleTrackWhere('t')})',
        variables: [Variable<String>(fromInstall)],
        readsFrom: {_db.playMatches, _db.tracks},
      )
      .watch()
      .map(
        (rows) => {
          for (final row in rows)
            row.read<String>('item_id'): (
              track: TrackId(row.read<int>('id')),
              targetInstall: row.readNullable<String>('target_install'),
            ),
        },
      );

  /// The version remembered for [key] whose row is still there. Reads only:
  /// it answers while the version's source is gone, locked or offline.
  Future<StoredMatch?> matchedOf(PlayKey key) => _matched(key, '');

  /// [matchedOf] of the version the user chose, by the rule the player plays
  /// it under: a Library song the user removed is no longer it.
  Future<StoredMatch?> chosenOf(PlayKey key) => _matched(
    key,
    ' AND m.chosen = 1 '
    'AND (m.target_install IS NOT NULL OR ${visibleTrackWhere('t')})',
  );

  /// Forgets what is remembered for [key].
  Future<void> forget(PlayKey key) =>
      (_db.delete(_db.playMatches)..where(
            (m) =>
                m.fromInstall.equals(key.installId) &
                m.itemId.equals(key.itemId),
          ))
          .go();

  Future<StoredMatch?> _matched(PlayKey key, String and) async {
    final row = await _db
        .customSelect(
          'SELECT t.id, m.target_install, m.target_card FROM play_matches m '
          'JOIN tracks t ON t.uid = m.track_uid '
          'WHERE m.from_install = ? AND m.item_id = ?$and',
          variables: [
            Variable<String>(key.installId),
            Variable<String>(key.itemId),
          ],
        )
        .getSingleOrNull();
    if (row == null) return null;
    return (
      track: TrackId(row.read<int>('id')),
      targetInstall: row.readNullable<String>('target_install'),
      targetItemId: _cardOf(row.readNullable<String>('target_card'))?.id,
    );
  }

  /// The songs [track] is remembered as the version of, the newest first.
  Future<List<PlayKey>> songOf(TrackId track) async {
    final rows = await _db
        .customSelect(
          'SELECT m.from_install, m.item_id FROM play_matches m '
          'JOIN tracks t ON t.uid = m.track_uid WHERE t.id = ? '
          'ORDER BY m.updated_at DESC',
          variables: [Variable<int>(track.value)],
        )
        .get();
    return [
      for (final row in rows)
        (
          installId: row.read<String>('from_install'),
          itemId: row.read<String>('item_id'),
        ),
    ];
  }

  /// The songs of [fromInstall] whose remembered version is in Favorites,
  /// live; equal sets do not notify again.
  Stream<Set<String>> watchFavorites(String fromInstall) => _db
      .customSelect(
        'SELECT m.item_id FROM play_matches m '
        'JOIN tracks t ON t.uid = m.track_uid '
        'JOIN playlist_entries e ON e.track_id = t.id '
        'JOIN playlists p ON p.id = e.playlist_id '
        'WHERE m.from_install = ? AND p.uid = ? '
        'AND p.deleted_at IS NULL AND e.deleted_at IS NULL',
        variables: [
          Variable<String>(fromInstall),
          Variable<String>(favoritesPlaylistUid),
        ],
        readsFrom: {
          _db.playMatches,
          _db.tracks,
          _db.playlistEntries,
          _db.playlists,
        },
      )
      .watch()
      .map((rows) => {for (final r in rows) r.read<String>('item_id')})
      .distinct(setEquals);

  /// Writes the track row of [card] and remembers it for [key]. A version the
  /// user chose is replaced only by [chosen].
  Future<TrackId> saveCard(
    PlayKey key,
    String installId,
    OnlineCard card, {
    bool chosen = false,
    bool Function()? cancelled,
  }) async {
    final ids = await _writer.insertMissingCards(installId, [
      card,
    ], cancelled: cancelled);
    await _remember(
      key,
      ids.single,
      installId: installId,
      itemId: card.id,
      chosen: chosen,
      cancelled: cancelled,
    );
    return ids.single;
  }

  /// Remembers the Library song [track] for [key].
  Future<void> saveTrack(
    PlayKey key,
    TrackId track, {
    bool chosen = false,
    bool Function()? cancelled,
  }) => _remember(key, track, chosen: chosen, cancelled: cancelled);

  /// The user's pick for [key] made up to [before] no longer stands: it cannot
  /// play, and another version is about to be saved in its place.
  Future<void> releasePick(PlayKey key, {required int before}) =>
      (_db.update(_db.playMatches)..where(
            (m) =>
                m.fromInstall.equals(key.installId) &
                m.itemId.equals(key.itemId) &
                m.updatedAt.isSmallerOrEqualValue(before),
          ))
          .write(const PlayMatchesCompanion(chosen: Value(false)));

  Future<TrackId?> _libraryTrack(String uid) async {
    final row = await _db
        .customSelect(
          'SELECT id FROM tracks WHERE uid = ? AND ${visibleTrackWhere('tracks')}',
          variables: [Variable<String>(uid)],
        )
        .getSingleOrNull();
    if (row == null) return null;
    final id = TrackId(row.read<int>('id'));
    final info = (await _loadRows([id])).firstOrNull;
    if (info == null ||
        info.cloudGone ||
        _remoteSources().stateOf(info.remote) != TrackSourceState.available) {
      return null;
    }
    return id;
  }

  Future<void> _remember(
    PlayKey key,
    TrackId track, {
    String? installId,
    String? itemId,
    required bool chosen,
    bool Function()? cancelled,
  }) => _db.transaction(() async {
    final row = await (_db.select(
      _db.tracks,
    )..where((t) => t.id.equals(track.value))).getSingle();
    final plugin = installId == null
        ? null
        : await _plugins.liveById(installId);
    if (cancelled?.call() ?? false) throw const OnlineWriteCancelled();
    // Removed since the row was written: nothing to remember.
    if (installId != null && plugin == null) return;
    final entry = PlayMatchesCompanion.insert(
      fromInstall: key.installId,
      itemId: key.itemId,
      trackUid: row.uid,
      targetInstall: Value(installId),
      targetAccount: Value(plugin == null ? null : pluginSourceAccount(plugin)),
      targetCard: Value(
        installId == null
            ? null
            : jsonEncode({
                'id': itemId,
                'title': row.title,
                'artist': row.artist,
                'album': row.album,
                'durationMs': row.durationMs,
                'artworkUrl': row.coverUrl,
              }),
      ),
      chosen: Value(chosen),
      updatedAt: _now(),
    );
    await _db
        .into(_db.playMatches)
        .insert(
          entry,
          onConflict: DoUpdate(
            (_) => entry,
            where: chosen ? null : (old) => old.chosen.equals(false),
          ),
        );
  });
}

/// The card stored in `target_card`, or null when the text is not one.
OnlineCard? _cardOf(String? json) {
  if (json == null) return null;
  final Object? raw;
  try {
    raw = jsonDecode(json);
  } on FormatException {
    return null;
  }
  if (raw case {'id': final String id, 'title': final String title}
      when id.isNotEmpty) {
    final artist = raw['artist'];
    final album = raw['album'];
    final ms = raw['durationMs'];
    final artwork = raw['artworkUrl'];
    return OnlineCard(
      kind: OnlineCardKind.track,
      id: id,
      title: title,
      artist: artist is String ? artist : null,
      album: album is String ? CardRef(name: album) : null,
      duration: ms is int ? Duration(milliseconds: ms) : null,
      artworkUrl: artwork is String ? artwork : null,
    );
  }
  return null;
}
