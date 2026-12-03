/// Section id of the "Cài đặt của plugin" form on a plugin page.
const String pluginPageConfigSection = 'config';

/// Location of the page of the installed plugin [installId]. With [section]
/// the page opens scrolled to that section (`pluginPageConfigSection` for the
/// settings form). The one place that builds this path.
String pluginPageLocation(String installId, {String? section}) {
  // reuse-ok: plugin-page-location: pluginPageLocation itself
  final path = '/settings/plugins/p/${Uri.encodeComponent(installId)}';
  if (section == null) return path;
  return '$path?section=${Uri.encodeQueryComponent(section)}';
}
