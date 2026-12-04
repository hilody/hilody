/// Which plugin install a remote track row came from and what the plugin
/// gave for it. It says where the row came from, not whether it can play:
/// playback decides that (install live, same account, not locked).
class RemoteTrackInfo {
  const RemoteTrackInfo({
    required this.sourceId,
    required this.installId,
    required this.locator,
    this.account,
    this.coverUrl,
    this.webUrl,
  });

  /// The `sources` row the track belongs to.
  final int sourceId;

  /// The plugin install (the source's root).
  final String installId;

  /// The account the install belonged to when the row was written; a row of
  /// a reinstalled plugin with another account does not play.
  final String? account;

  /// The plugin's own id of the item.
  final String locator;

  /// The cover link the plugin gave, kept only under the link rule.
  final String? coverUrl;

  /// The song page link the plugin gave, kept only under the link rule.
  final String? webUrl;

  @override
  bool operator ==(Object other) =>
      other is RemoteTrackInfo &&
      sourceId == other.sourceId &&
      installId == other.installId &&
      account == other.account &&
      locator == other.locator &&
      coverUrl == other.coverUrl &&
      webUrl == other.webUrl;

  @override
  int get hashCode =>
      Object.hash(sourceId, installId, account, locator, coverUrl, webUrl);

  // Only the install id: the locator and links belong to the plugin.
  @override
  String toString() => 'RemoteTrackInfo($installId)';
}
