/// Paths of the online search pages. Used only inside `online/`: no live
/// navigation points at them yet.
abstract final class OnlineLocations {
  static const root = '/online';

  /// Input page of one install; [q] pre-fills the field (a recent search
  /// sent back to the box).
  static String input(String installId, {String? q}) {
    final base = '$root/search/${Uri.encodeComponent(installId)}';
    return q == null || q.isEmpty
        ? base
        : '$base?q=${Uri.encodeQueryComponent(q)}';
  }

  /// Results of [q] for one install.
  static String results(String installId, String q) =>
      '${input(installId)}/results?q=${Uri.encodeQueryComponent(q)}';
}
