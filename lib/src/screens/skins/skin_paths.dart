/// Locations of the skin store, preview, and repositories pages under Settings.
abstract final class SkinPaths {
  static const store = '/settings/skins';
  static const preview = '/settings/skins/preview';
  static const repositories = '/settings/skins/repositories';

  /// Preview route for an installed skin by its [installId].
  static String previewInstalled(String installId) =>
      '$preview?id=${Uri.encodeComponent(installId)}';
}
