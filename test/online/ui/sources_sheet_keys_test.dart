import 'package:flutter/services.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hilody/src/online/ui/sheet/online_sources_sheet.dart';

import '../../support/icon_button_finders.dart';
import 'sources_sheet_support.dart';

const _audius = TestSource('id-audius', 'Audius');
const _youtube = TestSource('id-youtube', 'YouTube');
const _soundcloud = TestSource('id-soundcloud', 'SoundCloud');

/// Title of the sheet row that holds the keyboard focus; null elsewhere.
String? _focusedRow() {
  final row = FocusManager.instance.primaryFocus?.context
      ?.findAncestorWidgetOfExactType<SelectionRow>();
  final title = row?.title;
  return title is Text ? title.data : null;
}

/// True while the action [tooltip] is out of sight and out of the Tab order.
bool _hidden(String tooltip) => find
    .ancestor(of: byIconButton(tooltip), matching: find.byType(ExcludeFocus))
    .evaluate()
    .map((e) => e.widget as ExcludeFocus)
    .any((exclude) => exclude.excluding);

Future<SheetEnv> _open(WidgetTester tester, {double width = 1400}) async {
  final env = await pumpSheet(
    tester,
    sources: [_audius, _youtube, _soundcloud],
    unlocked: true,
    preferred: _audius.id,
    width: width,
  );
  await env.open(tester);
  return env;
}

void main() {
  testWidgets('arrows move between rows only, never onto the row buttons', (
    tester,
  ) async {
    await _open(tester);
    // The sheet has the focus first; Down reaches the current row.
    await key(tester, LogicalKeyboardKey.arrowDown);
    expect(_focusedRow(), 'Audius');
    await key(tester, LogicalKeyboardKey.arrowDown);
    expect(_focusedRow(), 'YouTube');
    await key(tester, LogicalKeyboardKey.arrowDown);
    expect(_focusedRow(), 'SoundCloud');
    await key(tester, LogicalKeyboardKey.arrowUp);
    expect(_focusedRow(), 'YouTube');
  });

  testWidgets('Enter on a row makes it current and closes the sheet', (
    tester,
  ) async {
    final env = await _open(tester);
    await key(tester, LogicalKeyboardKey.arrowDown);
    await key(tester, LogicalKeyboardKey.arrowDown);
    await key(tester, LogicalKeyboardKey.arrowDown);
    await key(tester, LogicalKeyboardKey.enter);
    expect(env.current, _soundcloud.id);
    expect(env.results, [SourcesSheetResult.closed]);
  });

  testWidgets('Esc closes the sheet and reports it closed', (tester) async {
    final env = await _open(tester);
    await key(tester, LogicalKeyboardKey.escape);
    expect(env.results, [SourcesSheetResult.closed]);
  });

  testWidgets(
    'desktop: the settings button shows on the current row, on hover and on focus',
    (tester) async {
      await _open(tester);
      expect(_hidden('Cài đặt Audius'), isFalse);
      expect(_hidden('Cài đặt YouTube'), isTrue);

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(10, 400));
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getCenter(find.text('YouTube')));
      await tester.pump();
      expect(_hidden('Cài đặt YouTube'), isFalse);
      await mouse.moveTo(const Offset(10, 400));
      await tester.pump();
      expect(_hidden('Cài đặt YouTube'), isTrue);

      await key(tester, LogicalKeyboardKey.arrowDown);
      await key(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusedRow(), 'YouTube');
      expect(_hidden('Cài đặt YouTube'), isFalse);
    },
  );

  testWidgets('mobile: only the source in use keeps the settings button', (
    tester,
  ) async {
    await _open(tester, width: 412);
    expect(_hidden('Cài đặt Audius'), isFalse);
    expect(byIconButton('Cài đặt YouTube'), findsNothing);
    expect(byIconButton('Cài đặt SoundCloud'), findsNothing);
  });

  testWidgets('a dismiss asked from inside the sheet reaches the route', (
    tester,
  ) async {
    final env = await _open(tester);
    Actions.maybeInvoke(
      tester.element(find.text('YouTube')),
      const DismissIntent(),
    );
    await tester.pumpAndSettle();
    expect(env.results, [SourcesSheetResult.closed]);
  });

  testWidgets('Tab from the filter field does not go back into the list', (
    tester,
  ) async {
    // More rows than the window holds: the hidden ones lie below the field.
    final env = await pumpSheet(
      tester,
      sources: [for (var i = 0; i < 20; i++) TestSource('id-$i', 'Source $i')],
      unlocked: true,
      preferred: 'id-0',
      width: 1400,
    );
    await env.open(tester);
    await tester.tap(find.byType(TextField));
    await tester.pump();
    await key(tester, LogicalKeyboardKey.tab);
    expect(_focusedRow(), isNull);
  });
}
