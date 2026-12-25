import '../../extension/domain/cloud_source_block.dart';

enum CloudAvailability {
  available,
  needsLogin,
  unreachable,
  offline,
  removed,
  gone,

  /// This build cannot use the source now; `block` in [CloudAccountState] says
  /// why.
  unusable,
}

typedef CloudAccountState = ({
  String uid,
  String kind,
  String name,
  CloudAvailability availability,

  /// Why this build cannot use the source, also when the account is removed;
  /// null when it can.
  CloudSourceBlock? block,

  /// Whether the server can be asked again for a song that was gone.
  bool refreshesSongs,
});

extension CloudAccountStateCopy on CloudAccountState {
  CloudAccountState copyWith({CloudAvailability? availability}) => (
    uid: uid,
    kind: kind,
    name: name,
    availability: availability ?? this.availability,
    block: block,
    refreshesSongs: refreshesSongs,
  );
}

typedef CloudTrackIdentity = ({String uid, bool gone});
