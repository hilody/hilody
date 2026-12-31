import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/domain/stored_data.dart';
import 'package:hilody/src/screens/settings/ui/data/stored_data_row.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import 'support/settings_host.dart';

class _Data implements StoredData {
  @override
  String get id => 'test';
  bool failSize = false;
  bool failClear = false;
  int calls = 0;

  /// What a clear leaves behind.
  int left = 0;

  /// Holds the measurement back until it is completed.
  Completer<int>? pending;
  Completer<void>? pendingClear;
  @override
  Future<int> sizeBytes() async {
    if (pending case final gate?) return gate.future;
    if (failSize) throw StateError('measurement failed');
    return calls == 0 ? 2048 : left;
  }

  @override
  Future<void> clear() async {
    if (failClear) throw StateError('clear failed');
    await pendingClear?.future;
    calls++;
  }
}

const _failure = 'Not everything was cleared. Try again.';

Future<void> _open(
  WidgetTester tester,
  _Data data, {
  ValueNotifier<bool>? locked,
  bool destructive = false,
}) async {
  final lock = locked ?? ValueNotifier(false);
  await pumpSettings(
    tester,
    location: '/',
    home: Scaffold(
      body: ValueListenableBuilder(
        valueListenable: lock,
        builder: (_, locked, _) => StoredDataRow(
          data: data,
          title: 'Clear cache',
          description: 'Recreated on demand',
          confirmTitle: 'Clear cache?',
          confirmMessage: 'Kept copies remain.',
          locked: locked,
          destructive: destructive,
          keptDescription: 'In use, kept',
        ),
      ),
    ),
  );
}

/// The row's trash; its tooltip is the row's title.
final _trash = find.byWidgetPredicate(
  (w) => w is KIconButton && w.tooltip == 'Clear cache',
);

Future<void> _confirm(WidgetTester tester) async {
  await tester.tap(_trash);
  await tester.pumpAndSettle();
  await tester.tap(find.text('Clear'));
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

  testWidgets('the trash is named by the row title, which is not doubled', (
    tester,
  ) async {
    await _open(tester, _Data());
    expect(find.bySemanticsLabel('Clear cache'), findsWidgets);
    expect(find.bySemanticsLabel('Clear Clear cache'), findsNothing);
    final row = tester.widget<SetupRowFrame>(find.byType(SetupRowFrame));
    expect(row.leading, isNull);
    expect(tester.widget<KIconButton>(_trash).icon, KIcons.delete);
  });

  testWidgets('nothing stored: the trash is off', (tester) async {
    await _open(tester, _Data()..calls = 1);
    expect(tester.widget<KIconButton>(_trash).onPressed, isNull);
  });

  testWidgets('while the size is read the trash is off', (tester) async {
    final data = _Data()..pending = Completer<int>();
    await _open(tester, data);
    expect(find.text('Calculating… · Recreated on demand'), findsOneWidget);
    expect(tester.widget<KIconButton>(_trash).onPressed, isNull);
    data.pending!.complete(2048);
    await tester.pumpAndSettle();
    expect(tester.widget<KIconButton>(_trash).onPressed, isNotNull);
  });

  testWidgets('an unreadable size leaves the trash on', (tester) async {
    await _open(tester, _Data()..failSize = true);
    expect(tester.widget<KIconButton>(_trash).onPressed, isNotNull);
  });

  testWidgets('a lock that starts while the question is open wins', (
    tester,
  ) async {
    final data = _Data();
    final locked = ValueNotifier(false);
    await _open(tester, data, locked: locked);
    await tester.tap(_trash);
    await tester.pumpAndSettle();
    locked.value = true;
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    expect(data.calls, 0);
    expect(tester.widget<KIconButton>(_trash).onPressed, isNull);
  });

  testWidgets('the size is measured again when the lock ends', (tester) async {
    final data = _Data();
    final locked = ValueNotifier(true);
    await _open(tester, data, locked: locked);
    expect(find.text('2 KB · Recreated on demand'), findsOneWidget);
    data.calls = 1; // what held the lock changed the size
    locked.value = false;
    await tester.pumpAndSettle();
    expect(find.text('0 KB · Recreated on demand'), findsOneWidget);
  });

  testWidgets('a destructive row confirms with the destructive button', (
    tester,
  ) async {
    await _open(tester, _Data(), destructive: true);
    await tester.tap(_trash);
    await tester.pumpAndSettle();
    expect(find.byType(KDestructiveButton), findsOneWidget);
  });

  testWidgets('clearing shows a spinner instead of the trash', (tester) async {
    final gate = Completer<void>();
    await _open(tester, _Data()..pendingClear = gate);
    await tester.tap(_trash);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Clearing…'), findsOneWidget);
    expect(find.byType(KSpinner), findsOneWidget);
    expect(_trash, findsNothing);
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('0 KB · Cleared'), findsOneWidget);
  });

  testWidgets('a clear that keeps what is in use says so', (tester) async {
    await _open(tester, _Data()..left = 1024);
    expect(find.text('2 KB · Recreated on demand'), findsOneWidget);
    await _confirm(tester);
    expect(find.text('1 KB · In use, kept'), findsOneWidget);
  });

  testWidgets('failed clear keeps the size and allows retry', (tester) async {
    final data = _Data()..failClear = true;
    await _open(tester, data);
    await _confirm(tester);
    expect(find.text(_failure), findsOneWidget);
    final error = find.text(_failure);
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
      expect(find.text('2 KB · Recreated on demand'), findsOneWidget);
      await tester.tap(_trash);
      await tester.pumpAndSettle();
      expect(find.text('Clear cache?'), findsOneWidget);
      expect(data.calls, 0);
      await tester.tap(
        find.textContaining(RegExp('cancel', caseSensitive: false)),
      );
      await tester.pumpAndSettle();
      expect(data.calls, 0);
      expect(find.text('2 KB · Recreated on demand'), findsOneWidget);
      await _confirm(tester);
      expect(data.calls, 1);
      expect(find.text('0 KB · Cleared'), findsOneWidget);
    },
  );
}
