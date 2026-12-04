import 'package:flutter_test/flutter_test.dart';

import '../../../support/async_settle.dart';

/// Lets the Now Playing song menu load its data (database reads run in real
/// time) and finish opening: waits in real time until [until] (default: the
/// "Sleep timer" row) is on screen, then lets the open animation end. Fails
/// naming the row when the menu never shows. [mustShow] false is for tests
/// that expect no menu: the song is gone, so it waits for the "no longer in
/// your library" toast that takes the menu's place instead.
Future<void> menuLoads(
  WidgetTester tester, {
  Finder? until,
  bool mustShow = true,
}) async {
  final target = mustShow
      ? (until ?? find.text('Sleep timer'))
      : find.text('This is no longer in your library.');
  await tester.pump();
  await pumpUntil(
    tester,
    () => target.evaluate().isNotEmpty,
    what: 'the song menu row $target',
  );
  await tester.pump(const Duration(milliseconds: 400));
}
