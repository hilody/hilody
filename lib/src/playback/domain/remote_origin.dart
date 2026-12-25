/// The identity used for playback failures and per-source pauses.
sealed class RemoteOrigin {
  const RemoteOrigin();
}

final class PluginOrigin extends RemoteOrigin {
  const PluginOrigin(this.installId);
  final String installId;

  @override
  bool operator ==(Object other) =>
      other is PluginOrigin && other.installId == installId;

  @override
  int get hashCode => Object.hash(PluginOrigin, installId);

  @override
  String toString() => installId;
}

final class CloudOrigin extends RemoteOrigin {
  const CloudOrigin(this.sourceUid, {this.kind});
  final String sourceUid;

  /// `sources.kind`. Null only in a failure of an account that is gone or not
  /// read yet; an origin that can play always has it.
  final String? kind;

  @override
  bool operator ==(Object other) =>
      other is CloudOrigin && other.sourceUid == sourceUid;

  @override
  int get hashCode => Object.hash(CloudOrigin, sourceUid);
}
