import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/failure/online_failure.dart';
import 'package:kanaru/src/online/state/browse/tab_state.dart' show TabFailed;
import 'package:kanaru_ui/kanaru_ui.dart';

import 'source/source_page_support.dart';

void main() {
  testWidgets('a failed tab pads for the dock once, not twice', (tester) async {
    await pumpTab(
      tester,
      readyPage(const TabFailed(OnlineFailure(OnlineFailureKind.server))),
      height: 800,
    );
    final before = tester.getRect(find.byType(KEmpty)).bottom;
    tester.view.padding = const FakeViewPadding(bottom: 120);
    addTearDown(tester.view.resetPadding);
    await tester.pumpAndSettle();
    // The wrapper's own bottom padding is the only one: the state ends
    // exactly one dock height higher.
    expect(tester.getRect(find.byType(KEmpty)).bottom, before - 120);
  });
}
