import 'package:flutter_test/flutter_test.dart';

import '../../../support/async_settle.dart';

/// Lets the Now Playing song menu load its data (database reads run in real
/// time) and finish opening: waits in real time until [until] (default: the
/// "Sleep timer" row) is on screen, then lets the open animation end. Fails
/// naming the row when the menu never shows. [mustShow] false is for tests
/// that expect no menu: it waits up to 2 s and returns whether or not it came.
Future<void> menuLoads(
  WidgetTester tester, {
  Finder? until,
  bool mustShow = true,
}) async {
  final target = until ?? find.text('Sleep timer');
  await tester.pump();
  try {
    await pumpUntil(
      tester,
      () => target.evaluate().isNotEmpty,
      timeout: mustShow
          ? const Duration(seconds: 10)
          : const Duration(seconds: 2),
      what: 'the song menu row $target',
    );
  } on TestFailure {
    if (mustShow) rethrow;
  }
  await tester.pump(const Duration(milliseconds: 400));
}
