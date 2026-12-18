/// Locations of the hidden skin store and preview pages under Settings (D10:
/// wired with entry points in phase 6).
abstract final class SkinPaths {
  static const store = '/settings/skins';
  static const preview = '/settings/skins/preview';
  static const repositories = '/settings/skins/repositories';

  /// Preview route for an installed skin by its [installId].
  static String previewInstalled(String installId) =>
      '$preview?id=${Uri.encodeComponent(installId)}';
}
