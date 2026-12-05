import 'dart:convert';

import '../../../plugins/data/store/plugin_config_store.dart';
import '../../../plugins/data/store/plugin_rows.dart';
import '../../../plugins/data/store/plugin_storage_store.dart';
import '../../../plugins/domain/logs/log_redaction.dart';
import '../../../plugins/domain/package/plugin_kind.dart';

/// What `persistableCoverUrl` needs to judge a link of one plugin.
class LinkRule {
  const LinkRule({required this.manifestHosts, required this.configValues});

  /// The hosts the plugin's manifest lists.
  final Set<String> manifestHosts;

  /// Settings the user typed and string values the plugin keeps in its
  /// storage: a link holding one of them is never shown for copying.
  final List<String> configValues;
}

/// Reads the inputs of the link rule (the one the track writer applies before
/// it stores a link), so a copied link passes the same test as a stored one.
class LinkRuleInputs {
  LinkRuleInputs(this._plugins, this._config, this._storage);

  final PluginRows _plugins;
  final PluginConfigStore _config;
  final PluginStorageStore _storage;

  /// Null when [installId] is not a live streaming plugin or its manifest
  /// does not parse. A failed read throws: the caller treats it as "cannot
  /// copy".
  Future<LinkRule?> read(String installId) async {
    final row = await _plugins.liveById(installId);
    if (row == null || row.kind != PluginKind.streaming.wire) return null;
    final manifest = _plugins.manifestOf(row);
    if (manifest == null) return null;
    final data = await _config.read(installId);
    final storage = await _storage.read(installId);
    return LinkRule(
      manifestHosts: manifest.hosts.toSet(),
      configValues: [
        ...userEnteredStrings(manifest.config, data.values),
        ..._storageStrings(storage.json),
      ],
    );
  }
}

/// The string values of a stored storage map (top-level keys left out);
/// nothing for text that is empty or not a JSON object.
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
