import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/ui/online_page.dart';
import 'package:kanaru/src/online/ui/online_root/online_source_root.dart';

import 'online_ui_support.dart';

void main() {
  testWidgets('the Trực tuyến tab builds the source root, not a stub', (
    tester,
  ) async {
    await pumpOnline(
      tester,
      location: '/online',
      rootBody: (_) => const OnlinePage(),
    );
    expect(find.byType(OnlineSourceRoot), findsOneWidget);
    expect(find.text(stubText), findsNothing);
    // The one installed source is current: its name is the page title.
    expect(find.text('Audius'), findsWidgets);
  });
}
