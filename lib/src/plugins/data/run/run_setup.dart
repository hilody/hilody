import 'dart:convert';

import 'package:logging/logging.dart';

import '../../../database/tables.dart';
import '../../domain/config/config_field.dart';
import '../../domain/config/config_required.dart';
import '../../domain/run/cache_key.dart';
import '../../domain/run/plugin_engine.dart';
import '../../domain/run/run_outcome.dart';
import '../../domain/run/run_request.dart';
import '../../domain/run/web_session.dart';
import '../../domain/package/plugin_manifest.dart';
import '../store/plugin_config_store.dart';
import '../store/plugin_config_values.dart';
import '../store/plugin_files.dart';
import '../store/plugin_row_types.dart';
import '../store/plugin_storage_store.dart';
import '../store/plugin_rows.dart';

final _log = Logger('plugin_run');

/// What a run needs, read once at its start (one snapshot of the row, the
/// package and the settings).
class PreparedRun {
  PreparedRun({
    required this.files,
    required this.entry,
    required this.config,
    required this.manifestHosts,
    required this.storageJson,
    required this.storageRev,
    required this.rowUpdatedAt,
    required this.pluginName,
    required this.pluginVersion,
    required this.configSchema,
    required this.storedConfig,
    this.cacheKey,
    this.sessionHost,
    this.sessionAllowed,
  });

  final List<EngineFile> files;
  final String entry;

  /// `(key, JSON text)`, `configAppend` already merged.
  final List<(String, String)> config;
  final Set<String> manifestHosts;
  final String storageJson;

  /// The storage's clear counter and the plugin row's `updated_at` as read
  /// here: the write-back of this run holds only while both are unchanged.
  final int storageRev;
  final int rowUpdatedAt;

  /// The plugin's name and version, and its settings as stored (with the
  /// manifest's fields): what the run log needs to hide the user's values.
  final String pluginName;
  final String pluginVersion;
  final List<ConfigField> configSchema;
  final Map<String, Object?> storedConfig;

  /// The `cacheStorage` space of the run ([pluginCacheKey]); null: none.
  final String? cacheKey;

  /// The host this run may send cookies to; null: none.
  final String? sessionHost;

  /// Whether [sessionHost] is still what the user allows; null without one.
  final bool Function()? sessionAllowed;
}

/// The host the user allowed [row] to send cookies to, or null.
typedef SessionHostOf = RunSession? Function(
  PluginRow row,
  PluginManifest manifest,
);

/// Whether the package's scripts get `cacheStorage`. No package format does
/// yet: the scripts of the current one take `cacheStorage` as a place for
/// session tokens, which must stay in `localStorage` (the logs mask those).
bool _usesCacheStorage(PluginManifest manifest) => false;

/// Either what the run needs, or the outcome that ends it before anything
/// starts.
class RunSetup {
  const RunSetup.ready(PreparedRun this.prepared) : refused = null;
  const RunSetup.refused(RunOutcome this.refused) : prepared = null;

  final PreparedRun? prepared;
  final RunOutcome? refused;
}

/// Reads the plugin row, its package and its settings for [request], checks
/// that it can run and that its required settings have a value.
Future<RunSetup> prepareRun(
  PluginRunRequest request, {
  required PluginRows rows,
  required PluginFiles files,
  required PluginConfigStore config,
  required PluginStorageStore storage,
  required SessionHostOf? sessionHostOf,
}) async {
  final row = await rows.byId(request.installId);
  if (row == null || !row.isLive) {
    return const RunSetup.refused(
      RunUnavailable(RunUnavailableReason.notInstalled),
    );
  }
  final expected = request.expectedVersion;
  final install = request.expectedInstalledAt;
  if (expected != null && row.version != expected ||
      install != null && row.installedAt != install) {
    return const RunSetup.refused(RunCancelled(RunCancelReason.pluginChanged));
  }
  if (request.kinds.isNotEmpty && !request.kinds.contains(row.pluginKind)) {
    return const RunSetup.refused(
      RunUnavailable(RunUnavailableReason.notInstalled),
    );
  }
  final manifest = rows.manifestOf(row);
  if (manifest == null) {
    return const RunSetup.refused(
      RunUnavailable(RunUnavailableReason.packageUnreadable),
    );
  }
  final entry = manifest.scripts[request.script];
  if (entry == null) {
    return const RunSetup.refused(
      RunUnavailable(RunUnavailableReason.noScript),
    );
  }
  final StoredPackage package;
  try {
    package = await files.readPackage(row);
  } on PluginPackageUnreadable {
    return const RunSetup.refused(
      RunUnavailable(RunUnavailableReason.packageUnreadable),
    );
  } on Object catch (error) {
    _log.warning('A plugin package could not be read: ${error.runtimeType}');
    return const RunSetup.refused(
      RunUnavailable(RunUnavailableReason.packageUnreadable),
    );
  }
  if (!package.scripts.containsKey(entry)) {
    return const RunSetup.refused(
      RunUnavailable(RunUnavailableReason.noScript),
    );
  }

  final stored = await config.read(request.installId);
  // A run that keeps no storage starts empty and is never written back.
  final StoredStorage kept = request.persistStorage
      ? await storage.read(request.installId)
      : (json: '', rev: 0);
  final values = resolveRunConfig(manifest.config, stored);
  final missing = missingRequiredConfig(manifest.config, values);
  if (missing.isNotEmpty) {
    return RunSetup.refused(RunNeedsConfig([for (final f in missing) f.title]));
  }
  final merged = _withAppend(manifest.config, values, request.configAppend);
  if (merged == null) {
    _log.warning('A run asked for a configAppend the rules refuse');
    return const RunSetup.refused(RunFailed(RunFailReason.internal));
  }
  // AI plugins never get the session, whatever the caller asks.
  final session = request.webSession && !manifest.kind.isAi
      ? sessionHostOf?.call(row, manifest)
      : null;
  final sessionHost = session?.host;
  // The key is the app's: a setting of the plugin under it never shows.
  merged.remove(webSessionConfigKey);
  return RunSetup.ready(
    PreparedRun(
      files: [
        for (final e in package.scripts.entries) EngineFile(e.key, e.value),
      ],
      entry: entry,
      config: [
        for (final e in merged.entries) (e.key, jsonEncode(e.value)),
        if (sessionHost != null) (webSessionConfigKey, jsonEncode(true)),
      ],
      sessionHost: sessionHost,
      sessionAllowed: sessionHost == null
          ? null
          : () => sessionHostOf!(row, manifest)?.host == sessionHost,
      cacheKey: _usesCacheStorage(manifest)
          ? pluginCacheKey(
              persistStorage: request.persistStorage,
              installId: request.installId,
              updatedAt: row.updatedAt,
              storageRev: kept.rev,
              storedConfig: stored.values,
              session: session,
            )
          : null,
      manifestHosts: manifest.hosts.toSet(),
      storageJson: kept.json,
      storageRev: kept.rev,
      rowUpdatedAt: row.updatedAt,
      pluginName: row.name,
      pluginVersion: row.version.toString(),
      configSchema: manifest.config,
      storedConfig: Map.unmodifiable(stored.values),
    ),
  );
}

/// [values] with each append joined (new line) to the stored-or-default text
/// of its field; null when a key is not a declared `text` input or a value is
/// over its cap.
Map<String, Object>? _withAppend(
  List<ConfigField> schema,
  Map<String, Object> values,
  Map<String, String> append,
) {
  if (append.isEmpty) return {...values};
  final out = {...values};
  for (final entry in append.entries) {
    final field = schema.where((f) => f.key == entry.key).firstOrNull;
    if (field is! InputField || field.format != InputFormat.text) return null;
    if (entry.value.length > maxConfigAppendChars) return null;
    final base = out[entry.key];
    final text = [
      if (base is String) base,
      entry.value,
    ].where((s) => s.isNotEmpty).join('\n');
    if (text.isNotEmpty) out[entry.key] = text;
  }
  return out;
}
