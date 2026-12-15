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
typedef CloudTrackIdentity = ({String uid, bool gone});
