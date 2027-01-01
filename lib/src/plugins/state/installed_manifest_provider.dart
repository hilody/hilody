import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/store/plugin_config_values.dart';
import '../domain/package/plugin_manifest.dart';
import 'plugin_store_providers.dart';

/// The `plugin.json` of an installed plugin. [json] is the stored text, so a
/// block this app does not know is still in it; [config] is what a run would
/// get: the user's values over the defaults.
typedef InstalledManifest = ({
  PluginManifest manifest,
  String json,
  Map<String, Object> config,
});

/// Reads the manifest of an install; null when it is not installed or its
/// `plugin.json` no longer parses. Read anew at every call.
final installedManifestProvider =
    Provider<Future<InstalledManifest?> Function(String installId)>(
      (ref) => (installId) async {
        final rows = ref.read(pluginRowsProvider);
        final row = await rows.liveById(installId);
        final manifest = row == null ? null : rows.manifestOf(row);
        if (row == null || manifest == null) return null;
        final stored = await ref.read(pluginConfigStoreProvider).read(installId);
        return (
          manifest: manifest,
          json: row.manifestJson,
          config: resolveRunConfig(manifest.config, stored),
        );
      },
    );
