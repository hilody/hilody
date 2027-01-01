import 'package:drift/drift.dart' show Variable;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../database/state/database_providers.dart';
import '../../database/tables.dart' show wordTimesMarkPrefix;
import 'plugin_actions_provider.dart';
import 'plugin_store_providers.dart' show PluginConfigStatus;
import 'plugin_services_provider.dart';

/// Size cap of a plugin's own storage, as the runtime enforces it (KB), for
/// the "38 KB / 64 KB" line of the plugin page.
const pluginStorageQuotaKb = 64;

/// What Hilody saved from a source's lyrics: how many songs have lyrics and
/// the size of their text in bytes ([count], [bytes]), and how many saved
/// answers say "no lyrics for this song" ([misses], fresh or not: what
/// clearing deletes). The misses hold no text and add nothing to [bytes].
class SavedLyricsStats {
  const SavedLyricsStats({
    required this.count,
    required this.bytes,
    this.misses = 0,
  });

  static const none = SavedLyricsStats(count: 0, bytes: 0);

  final int count;
  final int bytes;
  final int misses;

  /// Something is saved, lyrics or only misses: clearing has an effect.
  bool get hasAny => count > 0 || misses > 0;
}

/// Bytes the plugin's scripts keep in their own storage.
final pluginStorageBytesProvider = FutureProvider.autoDispose
    .family<int, String>(
      (ref, installId) =>
          ref.watch(pluginStorageStoreProvider).sizeBytes(installId),
    );

/// Saved lyrics and "no lyrics" answers of the plugin [providerId]: one
/// grouped query on the start of the primary key.
final savedLyricsStatsProvider = FutureProvider.autoDispose
    .family<SavedLyricsStats, String>((ref, providerId) async {
      final rows = await ref
          .watch(appDatabaseProvider)
          .customSelect(
            "SELECT COALESCE(SUM(status = 'found'), 0) AS n, "
            "COALESCE(SUM(status = 'not_found'), 0) AS misses, "
            "COALESCE(SUM(CASE WHEN status = 'found' THEN "
            'COALESCE(LENGTH(CAST(synced_text AS BLOB)), 0) '
            '+ COALESCE(LENGTH(CAST(plain_text AS BLOB)), 0) '
            '+ COALESCE(LENGTH(CAST(romanized_text AS BLOB)), 0) '
            '+ COALESCE(LENGTH(CAST(romanized_language AS BLOB)), 0) '
            '+ COALESCE(LENGTH(CAST(ruby_json AS BLOB)), 0) ELSE 0 END), 0) '
            'AS bytes '
            'FROM online_lyrics WHERE provider_id = ?1',
            variables: [Variable<String>(providerId)],
          )
          .get();
      if (rows.isEmpty) return SavedLyricsStats.none;
      return SavedLyricsStats(
        count: rows.first.read<int>('n'),
        bytes: rows.first.read<int>('bytes'),
        misses: rows.first.read<int>('misses'),
      );
    });

/// What the Dữ liệu block deletes. Each call refreshes the numbers the page
/// shows; a failure throws (the page says "Không xoá được dữ liệu").
abstract interface class PluginDataOps {
  /// Empties the plugin's own storage; its next run starts without it.
  Future<void> clearStorage(String installId);

  /// Deletes the saved lyrics and "no lyrics" answers of the plugin
  /// [providerId]. Pinned lyrics (a separate table) and `.lrc` files are never
  /// touched.
  Future<void> clearSavedLyrics(String providerId);
}

class _DbPluginDataOps implements PluginDataOps {
  _DbPluginDataOps(this._ref);

  final Ref _ref;

  @override
  Future<void> clearStorage(String installId) async {
    await _ref.read(pluginActionsProvider).clearStorage(installId);
    _ref.invalidate(pluginStorageBytesProvider(installId));
  }

  @override
  Future<void> clearSavedLyrics(String providerId) async {
    final db = _ref.read(appDatabaseProvider);
    await (db.delete(db.onlineLyrics)..where(
          (t) => t.providerId.isIn([
            providerId,
            '$wordTimesMarkPrefix$providerId',
          ]),
        ))
        .go();
    _ref.invalidate(savedLyricsStatsProvider(providerId));
  }
}

/// The deletes of the Dữ liệu block. Tests override it with a fake.
final pluginDataOpsProvider = Provider<PluginDataOps>(_DbPluginDataOps.new);

/// Whether the plugin's manifest declares a `music.lyrics` script: a music source
/// that can give lyrics of its own songs. False while the status is not read,
/// the plugin is gone or its manifest does not parse. One rule for the plugin
/// page and the remove dialog.
bool hasLyricsScript(PluginConfigStatus? status) =>
    status?.manifest?.scripts.containsKey('music.lyrics') ?? false;
