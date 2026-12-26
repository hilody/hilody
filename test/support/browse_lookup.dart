import 'dart:async';

import 'package:hilody/src/library/state/cloud/browse/cloud_browse_lookup.dart';
import 'package:hilody_source_api/hilody_source_api.dart';

/// A browse lookup that lends what [find] answers, for tests that override the
/// lookup.
CloudBrowseLookup browseLookup(
  FutureOr<Object?> Function(String uid, CancelToken cancel) find,
) =>
    <T>(uid, cancel, body) async => body(await find(uid, cancel));
