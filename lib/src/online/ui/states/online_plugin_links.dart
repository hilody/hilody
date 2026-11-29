// The online module cannot import the screens that own these routes, so the
// locations are declared here (same reason as the lyrics and AI modules).

/// The page of the installed plugin [installId]: its settings and status.
String onlinePluginPageLocation(String installId) =>
    '/settings/plugins/p/${Uri.encodeComponent(installId)}';

/// The plugin store, where updates are checked.
const String onlinePluginStoreLocation = '/settings/plugins';

/// The plugin store filtered to music source (streaming) plugins.
const String onlineStreamingStoreLocation = '/settings/plugins?kind=streaming';
