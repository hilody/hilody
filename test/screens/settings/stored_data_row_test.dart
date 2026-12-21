import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/domain/stored_data.dart';
import 'package:hilody/src/screens/settings/ui/data/stored_data_row.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import 'support/settings_host.dart';

class _Data implements StoredData {
  @override
  String get id => 'test';
  bool failSize = false;
  bool failClear = false;
  int calls = 0;
  @override
  Future<int> sizeBytes() async {
    if (failSize) throw StateError('measurement failed');
    return calls == 0 ? 2048 : 0;
  }

  @override
  Future<void> clear() async {
    if (failClear) throw StateError('clear failed');
    calls++;
  }
}

Future<void> _open(WidgetTester tester, _Data data) async {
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
}

Future<void> _confirm(WidgetTester tester) async {
  await tester.tap(find.text('Clear'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Clear').last);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'failed remeasurement logs the error and shows unavailable size',
    (tester) async {
      final records = <LogRecord>[];
      final sub = Logger.root.onRecord.listen(records.add);
      addTearDown(sub.cancel);
      final data = _Data();
      await _open(tester, data);
      data.failSize = true;
      await _confirm(tester);
      expect(
        find.text('Size unavailable · Recreated on demand'),
        findsOneWidget,
      );
      expect(
        records.any(
          (r) => r.loggerName == 'settings.storage' && r.error is StateError,
        ),
        isTrue,
      );
    },
  );

  testWidgets('clear button names the storage category', (tester) async {
    await _open(tester, _Data());
    expect(find.bySemanticsLabel('Clear Cache'), findsOneWidget);
  });

  testWidgets('failed clear keeps the size and allows retry', (tester) async {
    final data = _Data()..failClear = true;
    await _open(tester, data);
    await _confirm(tester);
    expect(find.text('2.0 KB · Could not clear data'), findsOneWidget);
    final error = find.text('2.0 KB · Could not clear data');
    expect(
      tester.widget<Text>(error).style?.color,
      Theme.of(tester.element(error)).colorScheme.error,
    );
    data.failClear = false;
    await _confirm(tester);
    expect(data.calls, 1);
    expect(find.text('0 KB · Cleared'), findsOneWidget);
  });

  testWidgets(
    'cancel preserves the data, confirmation clears and remeasures it',
    (tester) async {
      final data = _Data();
      await _open(tester, data);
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
      await _confirm(tester);
      expect(data.calls, 1);
      expect(find.text('0 KB · Cleared'), findsOneWidget);
    },
  );
}
