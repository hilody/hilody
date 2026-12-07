import 'dart:convert';

import 'package:drift/drift.dart' show TableUpdate, Value, Variable;

import '../../../database/app_database.dart';
import '../../../database/track_snapshot_batch.dart';
import '../../../library/data/playlists/playlist_repository.dart';
import '../../../media/domain/track_id.dart';
import '../../../plugins/data/store/plugin_config_store.dart';
import '../../../plugins/data/store/plugin_rows.dart';
import '../../../plugins/data/store/plugin_storage_store.dart';
import '../../../plugins/domain/logs/log_redaction.dart';
import '../../../plugins/domain/package/plugin_kind.dart';
import '../../domain/contract/online_card.dart';
import '../../domain/tracks/cover_rule.dart';
import 'card_refs.dart';
import 'card_track_row.dart';
import 'plugin_source_rows.dart';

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

class SavedOnlinePlaylist {
  const SavedOnlinePlaylist({
    required this.playlistUid,
    required this.trackCount,
  });

  final String playlistUid;
  final int trackCount;
}

/// Writes online tracks to the library, only when the user refers to them
/// (plays a list, saves it as a playlist). Every call is one transaction: a
/// failure leaves no row behind.
class OnlineTrackWriter {
  OnlineTrackWriter(
    this._db,
    this._plugins,
    this._config,
    this._storage, {
    int Function()? now,
  }) : _now = now ?? (() => DateTime.now().millisecondsSinceEpoch);

  final AppDatabase _db;
  final PluginRows _plugins;
  final PluginConfigStore _config;
  final PluginStorageStore _storage;
  final int Function() _now;

  /// Creates or refreshes the track rows of [cards] (1 to
  /// [maxUpsertCards], tracks only) of the install [installId] and returns
  /// their ids in the order of [cards].
  Future<List<TrackId>> upsertCards(
    String installId,
    List<OnlineCard> cards,
  ) async {
    _checkCount(cards, maxUpsertCards);
    return _write(installId, cards, (db, ids, now) async => ids);
  }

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
    return _write(installId, unique, (db, ids, _) async {
      final uid = await PlaylistRepository(
        db,
        now: () => now,
      ).createPlaylist(name: name, tracks: ids);
      return SavedOnlinePlaylist(playlistUid: uid, trackCount: ids.length);
    }, now: now);
  }

  void _checkCount(List<OnlineCard> cards, int max) {
    if (cards.isEmpty || cards.length > max) {
      throw ArgumentError.value(cards.length, 'cards', 'must be 1 to $max');
    }
  }

  Future<R> _write<R>(
    String installId,
    List<OnlineCard> cards,
    Future<R> Function(AppDatabase db, List<TrackId> ids, int now) finish, {
    int? now,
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
    final hosts = manifest.hosts.toSet();
    // Settings the user typed plus what the plugin keeps in its storage:
    // neither may end up in a stored link.
    final configValues = [
      ...userEnteredStrings(manifest.config, data.values),
      ..._storageStrings((await _storage.read(installId)).json),
    ];
    final stamp = now ?? _now();
    var wroteRefs = false;
    final result = await _db.transaction(() async {
      // The plugin may have been removed, reinstalled or updated since the
      // read above: the rows written must belong to the plugin as it is now.
      final live = await _plugins.liveById(installId);
      if (live == null ||
          live.kind != row.kind ||
          live.installedAt != row.installedAt ||
          live.packageSha256 != row.packageSha256) {
        throw const OnlineWriteRefused('plugin changed');
      }
      final source = await ensurePluginSource(_db, live, now: stamp);
      // The stored text and blobs must be read before the upsert replaces
      // the text they are compared with.
      final states = await _readRefStates(source.sourceId, cards);
      for (final card in cards) {
        states[card.id]!.apply(card);
      }
      // One multi-row write for the whole window; a repeated card id is
      // merged by the helper like the old per-card loop did.
      final ids = [
        for (final id in await upsertTrackSnapshots(_db, _db.tracks, [
          for (final card in cards)
            cardTrackRow(
              card,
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
        ]))
          TrackId(id),
      ];
      wroteRefs = await _writeRefs(states, {
        for (var i = 0; i < cards.length; i++) cards[i].id: ids[i].value,
      });
      return finish(_db, ids, stamp);
    });
    // After this writer's own transaction: drift forwards the notifications
    // of a rolled-back transaction as well, so none is sent from inside it.
    if (wroteRefs) {
      _db.notifyUpdates({const TableUpdate('track_details')});
    }
    return result;
  }

  /// The stored artist, album and `extra_tags` of every locator in [cards]
  /// (an empty state for a locator without a row), in chunks under the
  /// variable limit.
  Future<Map<String, SongRefsState>> _readRefStates(
    int sourceId,
    List<OnlineCard> cards,
  ) async {
    final states = {for (final card in cards) card.id: SongRefsState()};
    final locators = states.keys.toList();
    const chunk = snapshotBatchMaxVariables - 1;
    for (var from = 0; from < locators.length; from += chunk) {
      final part = locators.sublist(
        from,
        from + chunk > locators.length ? locators.length : from + chunk,
      );
      final found = await _db
          .customSelect(
            'SELECT t.locator AS locator, t.artist AS artist, '
            't.album AS album, d.extra_tags AS extra_tags '
            'FROM tracks t LEFT JOIN track_details d ON d.track_id = t.id '
            'WHERE t.source_id = ? '
            'AND t.locator IN (${List.filled(part.length, '?').join(', ')})',
            variables: [
              Variable<int>(sourceId),
              for (final l in part) Variable<String>(l),
            ],
            readsFrom: {_db.tracks, _db.trackDetails},
          )
          .get();
      for (final r in found) {
        states[r.read<String>('locator')] = SongRefsState(
          artist: r.readNullable<String>('artist'),
          album: r.readNullable<String>('album'),
          raw: r.readNullable<String>('extra_tags'),
        );
      }
    }
    return states;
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
}

/// The string values of the plugin's stored storage map (top-level keys
/// left out); nothing for text that is empty or not a JSON object.
List<String> _storageStrings(String json) {
  if (json.isEmpty) return const [];
  try {
    final decoded = jsonDecode(json);
    if (decoded is! Map<String, Object?>) return const [];
    return userEnteredStrings(const [], decoded).toList();
  } on FormatException {
    return const [];
  }
}
