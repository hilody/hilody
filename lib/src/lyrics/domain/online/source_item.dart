import 'dart:convert';

import 'package:crypto/crypto.dart';

/// One item of a streaming plugin: what that plugin's own lyrics script is
/// asked for and what its cached lyrics are keyed by.
class SourceItem {
  const SourceItem({
    required this.installId,
    required this.account,
    required this.itemId,
  });

  /// The install id of the streaming plugin.
  final String installId;

  /// The account of the plugin source the track belongs to, if any.
  final String? account;

  /// The plugin's id of the track (`tracks.locator`).
  final String itemId;

  /// Key of the cache rows of this item: sha256 hex of the JSON of
  /// `['src1', installId, account, itemId]` (JSON, so no field can run into
  /// the next). It never collides with a tag key, which has another shape.
  String get cacheKey => sha256
      .convert(utf8.encode(jsonEncode(['src1', installId, account, itemId])))
      .toString();

  @override
  bool operator ==(Object other) =>
      other is SourceItem &&
      other.installId == installId &&
      other.account == account &&
      other.itemId == itemId;

  @override
  int get hashCode => Object.hash(installId, account, itemId);

  @override
  String toString() => 'SourceItem($installId, $account, $itemId)';
}
