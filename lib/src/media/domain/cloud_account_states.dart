enum CloudAvailability {
  available,
  needsLogin,
  unreachable,
  offline,
  removed,
  gone,
}

typedef CloudAccountState = ({
  String uid,
  String kind,
  String name,
  CloudAvailability availability,
});

extension CloudAccountStateCopy on CloudAccountState {
  CloudAccountState copyWith({CloudAvailability? availability}) => (
    uid: uid,
    kind: kind,
    name: name,
    availability: availability ?? this.availability,
  );
}

typedef CloudTrackIdentity = ({String uid, bool gone});
