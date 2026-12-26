import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody/src/online/state/browse/source_page_state.dart';
import 'package:hilody/src/online/state/browse/tab_state.dart' show TabFailed;
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'source/source_page_support.dart';
import 'source/source_shell_support.dart' show pumpSource;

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

  testWidgets('a failed source page pads for the dock once', (tester) async {
    for (final kind in [
      OnlineFailureKind.network,
      OnlineFailureKind.server,
      OnlineFailureKind.busy,
    ]) {
      await pumpSource(tester, SourcePageFailed(OnlineFailure(kind)));
      final before = tester.getRect(find.byType(KEmpty)).bottom;
      tester.view.padding = const FakeViewPadding(bottom: 120);
      await tester.pumpAndSettle();
      expect(
        tester.getRect(find.byType(KEmpty)).bottom,
        before - 120,
        reason: kind.name,
      );
      tester.view.resetPadding();
      await tester.pumpWidget(const SizedBox());
    }
  });
}
