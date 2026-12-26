/// Locations of the skin store, preview, and repositories pages under Settings.
abstract final class SkinPaths {
  static const store = '/settings/skins';
  static const preview = '/settings/skins/preview';
  static const repositories = '/settings/skins/repositories';

  /// The store showing the skins of [part].
  static String storeFor(String part) => '$store?kind=$part';

  /// Preview route for an installed skin by its [installId], showing [part].
  static String previewInstalled(String installId, {String? part}) =>
      '$preview?id=${Uri.encodeComponent(installId)}'
      '${part == null ? '' : '&kind=$part'}';
}
