import '../../../database/tables.dart' show PluginRow;
import '../../../plugins/data/store/plugin_row_types.dart';
import '../../../plugins/domain/package/plugin_kind.dart';
import '../../../plugins/domain/package/plugin_manifest.dart';
import 'upstream_judge.dart';

/// One live install as the proxy or the cover cache sees it. A value: an update
/// replaces it, a removal drops it.
class InstallView {
  const InstallView({
    required this.installId,
    required this.name,
    required this.installedAt,
    required this.account,
    required this.manifestHosts,
    required this.consentedHosts,
  });

  final String installId;

  /// The plugin's display name, for failure notices.
  final String name;

  /// The generation in a proxy URL: it changes when the plugin is removed
  /// and installed again, not on an update.
  final int installedAt;

  /// `sources.account` of the install's source row.
  final String? account;
  final Set<String> manifestHosts;
  final Set<String> consentedHosts;

  /// What an upstream request of this install is judged against.
  UpstreamSite get site => UpstreamSite(
    installId: installId,
    sourceName: name,
    manifestHosts: manifestHosts,
    consentedHosts: consentedHosts,
  );

  @override
  String toString() => 'InstallView';
}

/// The view of [row], or null unless it is a live plugin of [kinds] whose
/// stored manifest parses ([manifest] null = it does not).
InstallView? viewOf(
  PluginRow row,
  PluginManifest? manifest, {
  Set<PluginKind> kinds = const {PluginKind.streaming},
}) {
  if (!row.isLive || !kinds.contains(row.pluginKind)) return null;
  if (manifest == null) return null;
  return InstallView(
    installId: row.installId,
    name: row.name,
    installedAt: row.installedAt,
    account: pluginSourceAccount(row),
    manifestHosts: Set.unmodifiable(manifest.hosts),
    consentedHosts: Set.unmodifiable(row.consentedHosts),
  );
}

/// What the playthroughs need to know about installs.
abstract interface class InstallLookup {
  /// Whether the first rows snapshot has arrived.
  bool get isReady;

  /// Completes with the first snapshot (or when the lookup is closed).
  Future<void> get ready;

  /// The live streaming install [installId], or null.
  InstallView? view(String installId);

  /// The last name seen for [installId], a dropped install included.
  String? nameOf(String installId);
}
