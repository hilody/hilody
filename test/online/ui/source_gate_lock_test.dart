import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../screens/plugins/support/page_fixtures.dart';
import 'online_ui_support.dart';

/// Free, three sources, the other two were used last: [sourceId] is locked.
Future<OnlineHarness> _pumpLocked(
  WidgetTester tester, {
  bool activityKnown = true,
}) => pumpOnline(
  tester,
  store: {
    'plugins.streamingSlot': ['id-other', 'id-other2'],
  },
  unlocked: false,
  installed: Stream.value([
    audiusInstalled(),
    pageRow(name: 'Other', kind: 'streaming').copyWith(installId: 'id-other'),
    pageRow(
      name: 'Other 2',
      kind: 'streaming',
    ).copyWith(installId: 'id-other2'),
  ]),
  activity: activityKnown ? null : const Stream.empty(),
);

void main() {
  testWidgets('a page of a locked source leaves to the online root', (
    tester,
  ) async {
    final h = await _pumpLocked(tester);
    expect(h.location, '/online');
    expect(find.text(stubText), findsOneWidget);
    expect(find.byType(EditableText), findsNothing);
  });

  testWidgets('a source that is not known to be locked stays', (tester) async {
    final h = await _pumpLocked(tester, activityKnown: false);
    expect(h.location, '/online/search/$sourceId');
    expect(find.byType(EditableText), findsOneWidget);
  });

  testWidgets('an unlocked source stays', (tester) async {
    final h = await pumpOnline(tester);
    expect(h.location, '/online/search/$sourceId');
    expect(find.byType(EditableText), findsOneWidget);
  });
}
