import 'package:flutter_test/flutter_test.dart';

import '../../../support/async_settle.dart';

/// Lets the Now Playing song menu load its data (database reads run in real
/// time) and finish opening: waits in real time until [until] (default: the
/// "Sleep timer" row) is on screen, then lets the open animation end. Fails
/// naming the row when the menu never shows.
Future<void> menuLoads(WidgetTester tester, {Finder? until}) async {
  final target = until ?? find.text('Sleep timer');
  await tester.pump();
  await pumpUntil(
    tester,
    () => target.evaluate().isNotEmpty,
    what: 'the song menu row $target',
  );
  await tester.pump(const Duration(milliseconds: 400));
}
