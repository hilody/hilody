import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'remote_track_info.dart';

/// What a remote cover belongs to. Part of the cache key, so a track and an
/// album that share a plugin id never share a file.
enum RemoteCoverKind { track, album, playlist, artist }

/// One remote cover: the plugin install, the item and the link the plugin
/// gave for it (null when the caller has none: a cached file can still be
/// found). Printing it shows neither ids nor the link.
///
/// [account] is the `sources.account` of the track row the ref comes from;
/// null for a card (it belongs to the live install). A ref whose account is
/// not the live install's is only read from the disk, never downloaded.
class RemoteCoverRef {
  const RemoteCoverRef({
    required this.installId,
    required this.kind,
    required this.itemId,
    this.url,
    this.account,
  });

  final String installId;
  final RemoteCoverKind kind;

  /// The plugin's own id of the item (a track's locator).
  final String itemId;
  final String? url;
  final String? account;

  @override
  bool operator ==(Object other) =>
      other is RemoteCoverRef &&
      installId == other.installId &&
      kind == other.kind &&
      itemId == other.itemId &&
      url == other.url &&
      account == other.account;

  @override
  int get hashCode => Object.hash(installId, kind, itemId, url, account);

  @override
  String toString() => 'RemoteCoverRef(${kind.name})';
}

/// The cover ref of a remote track row.
RemoteCoverRef remoteCoverOfTrack(RemoteTrackInfo remote) => RemoteCoverRef(
  installId: remote.installId,
  kind: RemoteCoverKind.track,
  itemId: remote.locator,
  url: remote.coverUrl,
  account: remote.account,
);

/// Opaque key of an item: sha256 over length-prefixed install id, kind and
/// item id, so no choice of ids makes two items collide. The same key names
/// the files on disk and tells providers which change event is theirs.
String remoteCoverItemKey(RemoteCoverRef ref) {
  final text =
      '${ref.installId.length}:${ref.installId}|${ref.kind.name}|'
      '${ref.itemId.length}:${ref.itemId}';
  return sha256.convert(utf8.encode(text)).toString();
}

/// What a load found.
sealed class RemoteCoverResult {
  const RemoteCoverResult();
}

/// The cover is on disk as two small JPEGs: 256 px and 1024 px.
final class RemoteCoverFiles extends RemoteCoverResult {
  const RemoteCoverFiles({
    required this.thumbPath,
    required this.fullPath,
    this.coverKey,
  });

  final String thumbPath;
  final String fullPath;

  /// Content key of the image (same scheme as local covers); null when the
  /// producer does not know it.
  final String? coverKey;

  @override
  bool operator ==(Object other) =>
      other is RemoteCoverFiles &&
      thumbPath == other.thumbPath &&
      fullPath == other.fullPath &&
      coverKey == other.coverKey;

  @override
  int get hashCode => Object.hash(thumbPath, fullPath, coverKey);

  @override
  String toString() => 'RemoteCoverFiles';
}

/// No cover now. A non-null [retryAt] says the miss may be temporary (the
/// network, a lock, a busy server): ask again then. Null: do not ask again
/// for this link.
final class RemoteCoverNone extends RemoteCoverResult {
  const RemoteCoverNone({this.retryAt});

  final DateTime? retryAt;

  @override
  String toString() => 'RemoteCoverNone';
}

/// Something changed on disk that a provider showing nothing may care about.
sealed class RemoteCoverChange {
  const RemoteCoverChange();
}

/// The cover of the item with this [itemKey] was just stored.
final class CoverStored extends RemoteCoverChange {
  const CoverStored(this.itemKey);

  final String itemKey;
}

/// The folder [group] was cleaned (its install left, or was left behind):
/// the covers no library row needs are gone. Also sent when nothing was
/// deleted, so a load that the removal cancelled asks again.
final class CoverPurged extends RemoteCoverChange {
  const CoverPurged(this.group);

  final String group;
}

/// One request for a cover. An unreleased load keeps its file safe from
/// eviction; releasing the last load of an unfinished fetch cancels it.
abstract interface class RemoteCoverLoad {
  /// Never throws; completes with none after a release that cancelled it.
  Future<RemoteCoverResult> get result;

  /// Idempotent.
  void release();
}

/// A load that is already answered (no cache, or a closed one).
class DoneRemoteCoverLoad implements RemoteCoverLoad {
  DoneRemoteCoverLoad([this._answer = const RemoteCoverNone()]);

  final RemoteCoverResult _answer;

  @override
  Future<RemoteCoverResult> get result async => _answer;

  @override
  void release() {}
}

/// Covers of tracks and cards that live on a plugin's server. Implemented by
/// the online module; app-lifetime.
abstract interface class RemoteCovers {
  /// [urgent] loads (Now Playing, the media session) go before the rows.
  RemoteCoverLoad load(RemoteCoverRef ref, {bool urgent = false});

  /// Broadcast.
  Stream<RemoteCoverChange> get changes;

  /// The current folder name of [installId]'s covers, or '' when the install
  /// is not live. Matches [CoverPurged.group].
  String groupOf(String installId);
}

/// Today's behaviour: remote covers are placeholders.
class NoRemoteCovers implements RemoteCovers {
  const NoRemoteCovers();

  @override
  RemoteCoverLoad load(RemoteCoverRef ref, {bool urgent = false}) =>
      DoneRemoteCoverLoad();

  @override
  Stream<RemoteCoverChange> get changes => const Stream.empty();

  @override
  String groupOf(String installId) => '';
}
