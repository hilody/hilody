import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/finders.dart';
import 'k_folder_picker_support.dart';

void main() {
  testWidgets('a sync source shows no loading text', (t) async {
    await pumpBody(t, SyncSource());
    await t.tap(find.text('Music'));
    await t.pump();
    expect(find.text('Loading folders…'), findsNothing);
    expect(find.text('Pop'), findsOneWidget);
  });

  testWidgets('async: old rows dim, spinner after the delay, primary off', (
    t,
  ) async {
    final handle = t.ensureSemantics();
    final source = AsyncSource();
    await pumpBody(t, source);
    source.answer(0);
    await t.pump();
    await t.pump();
    await t.tap(find.text('Music'));
    await t.pump();
    expect(find.text('Loading folders…'), findsNothing);
    expect(find.text('Hi-Res'), findsOneWidget);
    await t.pump(const Duration(milliseconds: 350));
    expect(find.text('Loading folders…'), findsOneWidget);
    expect(byEnabledState('Use All folders', enabled: false), findsOneWidget);
    source.answer(1);
    await t.pump();
    await t.pump();
    expect(find.text('Loading folders…'), findsNothing);
    expect(find.text('Pop'), findsOneWidget);
    expect(byEnabledState('Use Music', enabled: true), findsOneWidget);
    handle.dispose();
  });

  testWidgets('a newer request cancels the older and drops its result', (
    t,
  ) async {
    final source = AsyncSource();
    final reload = ChangeNotifier();
    addTearDown(reload.dispose);
    await pumpBody(t, source, reload: reload);
    source.answer(0);
    await t.pump();
    await t.pump();
    await t.tap(find.text('Music')); // request 1: music
    await t.pump();
    reload.notifyListeners(); // request 2: back to the current level
    await t.pump();
    expect(source.requests[1].$3(), isTrue);
    expect(source.requests[2].$3(), isFalse);
    source.answer(2);
    await t.pump();
    await t.pump();
    source.answer(1); // stale
    await t.pump();
    await t.pump();
    expect(find.text('Hi-Res'), findsOneWidget);
    expect(find.text('Pop'), findsNothing);
  });

  testWidgets('a result arriving after dispose is ignored', (t) async {
    final source = AsyncSource();
    await pumpBody(t, source);
    await t.pumpWidget(const SizedBox());
    expect(source.requests.first.$3(), isTrue);
    source.answer(0);
    await t.pump();
    await t.pump();
  });

  testWidgets('failed load shows retry, retry loads the same id', (t) async {
    var calls = 0;
    final source = FnSource((id) async {
      calls++;
      if (calls == 1) throw StateError('boom');
      return tree[id ?? 'all']!;
    });
    await pumpBody(t, source);
    await t.pump();
    expect(find.text('Could not load folders'), findsOneWidget);
    expect(find.text('The device did not answer.'), findsOneWidget);
    await t.tap(find.text('Try again'));
    await t.pump();
    await t.pump();
    expect(find.text('Could not load folders'), findsNothing);
    expect(find.text('Music'), findsOneWidget);
  });

  testWidgets('retry is the shared error button', (t) async {
    await pumpBody(t, FnSource((_) => throw StateError('boom')));
    expect(find.widgetWithText(KErrorAction, 'Try again'), findsOneWidget);
  });

  testWidgets('a source that throws at once is a failure, not an empty list', (
    t,
  ) async {
    await pumpBody(t, FnSource((_) => throw StateError('boom')));
    expect(find.text('Could not load folders'), findsOneWidget);
    expect(find.text('No sub-folders.'), findsNothing);
  });

  testWidgets('reload asks again; openAt wins when given', (t) async {
    var entries = [folder('a', 'First')];
    final reload = ChangeNotifier();
    addTearDown(reload.dispose);
    await pumpBody(
      t,
      FnSource((_) => KFolderLevel(id: 'x', title: 'X', entries: entries)),
      reload: reload,
    );
    expect(find.text('First'), findsOneWidget);
    entries = [folder('b', 'Second')];
    reload.notifyListeners();
    await t.pump();
    expect(find.text('Second'), findsOneWidget);
    expect(find.text('First'), findsNothing);
  });

  testWidgets('notice replaces the rows and switches the primary off', (
    t,
  ) async {
    final handle = t.ensureSemantics();
    await pumpBody(
      t,
      SyncSource(),
      openAt: 'music',
      notice: const Text('Android sees no music'),
    );
    expect(find.text('Android sees no music'), findsOneWidget);
    expect(find.text('Pop'), findsNothing);
    expect(byEnabledState('Use Music', enabled: false), findsOneWidget);
    handle.dispose();
  });

  testWidgets('a short notice sizes the body to its content', (t) async {
    await pumpBody(
      t,
      SyncSource(),
      openAt: 'music',
      notice: const Text('Android sees no music'),
    );
    expect(t.getSize(find.byType(KFolderPickerBody)).height, lessThan(400));
  });

  testWidgets('a failed load sizes the body to its content', (t) async {
    await pumpBody(t, FnSource((_) => throw StateError('boom')));
    expect(find.text('Could not load folders'), findsOneWidget);
    expect(t.getSize(find.byType(KFolderPickerBody)).height, lessThan(400));
  });
}
