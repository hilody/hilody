import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/domain/stored_data.dart';
import 'package:hilody/src/screens/settings/ui/data/stored_data_row.dart';
import 'package:material_ui/material_ui.dart';

import 'support/settings_host.dart';

class _Data implements StoredData {
  @override
  String get id => 'test';
  int calls = 0;
  @override
  Future<int> sizeBytes() async => calls == 0 ? 2048 : 0;
  @override
  Future<void> clear() async {
    calls++;
  }
}

void main() {
  testWidgets(
    'cancel preserves the data, confirmation clears and remeasures it',
    (tester) async {
      final data = _Data();
      await pumpSettings(
        tester,
        location: '/',
        home: Scaffold(
          body: StoredDataRow(
            data: data,
            title: 'Cache',
            description: 'Recreated on demand',
            confirmTitle: 'Clear cache?',
            confirmMessage: 'Kept copies remain.',
          ),
        ),
      );
      expect(find.text('2.0 KB · Recreated on demand'), findsOneWidget);
      await tester.tap(find.text('Clear'));
      await tester.pumpAndSettle();
      expect(find.text('Clear cache?'), findsOneWidget);
      expect(data.calls, 0);
      await tester.tap(
        find.textContaining(RegExp('cancel', caseSensitive: false)),
      );
      await tester.pumpAndSettle();
      expect(data.calls, 0);
      expect(find.text('2.0 KB · Recreated on demand'), findsOneWidget);
      await tester.tap(find.text('Clear'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clear').last);
      await tester.pumpAndSettle();
      expect(data.calls, 1);
      expect(find.text('0 KB · Cleared'), findsOneWidget);
    },
  );
}
