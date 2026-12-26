/// The user's permission for one plugin to send its site's WebView cookies.
library;

import '../package/plugin_manifest.dart';

/// The header a script sets to ask for the cookies on one request. The app
/// reads it and never sends it.
const webSessionHeader = 'x-hilody-session';

/// The `localConfig` key that is `true` in a run allowed to ask.
const webSessionConfigKey = 'webSession';

/// What the user allowed: this install, and the site it declared then.
typedef WebSessionGrant = ({int installedAt, String host});

/// The host a run of this install may send cookies to, or null: nothing
/// allowed, another install, or the plugin now declares another site.
String? grantedSessionHost(
  Map<String, WebSessionGrant> grants,
  String installId,
  int installedAt,
  PluginManifest? manifest,
) {
  final grant = grants[installId];
  if (grant == null || grant.installedAt != installedAt) return null;
  return manifest?.webPage?.host == grant.host ? grant.host : null;
}
