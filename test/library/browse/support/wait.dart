import 'package:flutter_test/flutter_test.dart' show pumpEventQueue;

import '../../../support/async_settle.dart';

/// Waits until the provider under test has finished a load after the write:
/// [loads] counts its finished queries (see `QueryCounter`) and [after] is
/// its value taken **before** the write. The emission, if any, is delivered
/// one event later.
Future<void> afterLoad(int Function() loads, {required int after}) async {
  await until(() => loads() > after, what: 'load of the provider under test');
  await pumpEventQueue();
}

/// For "nothing loads" assertions, where there is no load to count: waits
/// until [revisions], a sibling provider that reloads on the same writes, has
/// grown past [after] (its length **before** the write), then a short beat.
/// It proves time has passed, not that the other provider ran.
Future<void> afterSiblingReload(
  List<int> revisions, {
  required int after,
}) async {
  await until(() => revisions.length > after, what: 'sibling reload');
  // reuse-ok: test-real-sleep: toolkit: the short beat of this helper, a negative check follows in the caller
  await Future<void>.delayed(const Duration(milliseconds: 60));
}
