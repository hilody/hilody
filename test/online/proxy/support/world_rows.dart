import 'package:kanaru/src/database/tables.dart';
import 'package:kanaru/src/plugins/data/store/plugin_rows.dart';
import 'package:kanaru/src/plugins/domain/package/plugin_manifest.dart';

/// The hosts the fixture upstream answers for.
const worldHosts = [
  'stream.example.test',
  'cdn.example.test',
  'missing.example.test',
];

/// Plugin manifests may not declare `.test` hosts, but the fixture upstream
/// answers only for them: this store reports [worldHosts] as the declared hosts
/// (and [ProxyWorld] writes them as the consented ones).
class WorldRows extends PluginRows {
  WorldRows(super.db, {super.clock});

  @override
  PluginManifest? manifestOf(PluginRow row) {
    final m = super.manifestOf(row);
    if (m == null) return null;
    return PluginManifest(
      apiVersion: m.apiVersion,
      kind: m.kind,
      name: m.name,
      version: m.version,
      hosts: worldHosts,
      scripts: m.scripts,
    );
  }
}
