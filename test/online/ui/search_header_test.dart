import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/online/ui/online_root/recent_search_list.dart';
import 'package:hilody/src/online/ui/search/online_locations.dart';
import 'package:hilody/src/online/ui/search/online_search_header.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'online_ui_support.dart';

void main() {
  Finder field() => find.byType(EditableText);
  EditableText editable(WidgetTester t) => t.widget<EditableText>(field());

  testWidgets('mobile: field text starts at the mockup x of 63', (
    tester,
  ) async {
    await pumpOnline(tester, width: 412);
    await tester.enterText(field(), 'x');
    await tester.pump();
    final left = tester.getTopLeft(find.byType(EditableText)).dx;
    expect(left, closeTo(63, 1));
    // Back glyph: the default 24 px (as other mobile headers), 24 from the
    // screen edge.
    final glyph = tester.getRect(find.byIcon(KIcons.back));
    expect(glyph.left, closeTo(24, 0.5));
    expect(glyph.width, 24);
  });

  testWidgets('mobile: rows start 8 px under the header divider', (
    tester,
  ) async {
    await pumpOnline(tester, width: 412);
    final divider = tester.getBottomLeft(find.byType(OnlineSearchHeader)).dy;
    final first = tester.getTopLeft(find.byType(RecentSearchList)).dy;
    expect(first, divider + 8);
  });

  for (final (name, width) in [('mobile', 412.0), ('desktop', 1280.0)]) {
    group(name, () {
      testWidgets('back, field with label and hint; × only with text', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        await pumpOnline(tester, width: width);
        expect(iconButton(KIcons.back), findsOneWidget);
        expect(find.bySemanticsLabel(RegExp('Tìm trực tuyến')), findsOneWidget);
        expect(find.text('Tìm trên Audius'), findsOneWidget);
        semantics.dispose();
        expect(iconButton(KIcons.close), findsNothing);

        await tester.enterText(field(), 'Blinding Lights');
        await tester.pump();
        expect(iconButton(KIcons.close), findsOneWidget);

        await tester.tap(iconButton(KIcons.close));
        await tester.pump();
        expect(editable(tester).controller.text, '');
        expect(iconButton(KIcons.close), findsNothing);
        expect(editable(tester).focusNode.hasFocus, isTrue);
      });

      testWidgets('Back leaves the page', (tester) async {
        final h = await pumpOnline(tester, width: width);
        await tester.tap(iconButton(KIcons.back));
        await tester.pumpAndSettle();
        expect(h.location, '/online');
      });

      testWidgets('Enter submits: recorded, results open', (tester) async {
        final h = await pumpOnline(tester, width: width);
        await tester.enterText(field(), '  Shape of You ');
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await tester.pumpAndSettle();
        expect(h.location, '/online/search/$sourceId/results');
        expect(h.history, ['Shape of You']);
        expect(h.suggest.submits, 1);
      });

      testWidgets('Enter on blank text does nothing', (tester) async {
        final h = await pumpOnline(tester, width: width);
        await tester.enterText(field(), '   ');
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await tester.pumpAndSettle();
        expect(h.location, '/online/search/$sourceId');
        expect(h.history, isEmpty);
      });
    });
  }

  for (final width in [412.0, 1280.0]) {
    testWidgets('a trailing button ends the row, after × ($width)', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final text = TextEditingController(text: 'x');
      final focus = FocusNode();
      addTearDown(text.dispose);
      addTearDown(focus.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildHilodyTheme(brightness: Brightness.light),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: OnlineSearchHeader(
              controller: text,
              focusNode: focus,
              placeholder: '',
              onBack: null,
              onSubmitted: (_) {},
              onChanged: (_) {},
              onEscapeWhenEmpty: (_) {},
              onArrowDown: () => false,
              trailing: const Icon(KIcons.online),
            ),
          ),
        ),
      );
      final end = tester.getCenter(find.byIcon(KIcons.online));
      final clear = tester.getCenter(find.byIcon(KIcons.close));
      expect(end.dx, greaterThan(clear.dx));
      expect(end.dy, closeTo(clear.dy, 1));
    });
  }

  testWidgets('Esc clears the text, then goes back (desktop)', (tester) async {
    final h = await pumpOnline(tester, width: 1280);
    await tester.enterText(field(), 'Blinding Lights');
    await tester.pump();
    await key(tester, LogicalKeyboardKey.escape);
    expect(editable(tester).controller.text, '');
    expect(h.location, '/online/search/$sourceId');
    await key(tester, LogicalKeyboardKey.escape);
    expect(h.location, '/online');
  });

  testWidgets('holding Esc clears the text and stays on the page', (
    tester,
  ) async {
    final h = await pumpOnline(tester, width: 1280);
    await tester.enterText(field(), 'Blinding Lights');
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(editable(tester).controller.text, '');
    expect(h.location, '/online/search/$sourceId');
  });

  testWidgets('Esc while composing keeps the text', (tester) async {
    await pumpOnline(tester, width: 1280);
    await tester.showKeyboard(field());
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'xin',
        selection: TextSelection.collapsed(offset: 3),
        composing: TextRange(start: 0, end: 3),
      ),
    );
    await tester.pump();
    await key(tester, LogicalKeyboardKey.escape);
    expect(editable(tester).controller.text, 'xin');
  });

  testWidgets('text is limited to 2000 characters', (tester) async {
    await pumpOnline(tester);
    await tester.enterText(field(), 'a' * 2000);
    await tester.enterText(field(), 'a' * 2001);
    expect(editable(tester).controller.text.length, 2000);
  });

  testWidgets('desktop focus selects the text of a query', (tester) async {
    await pumpOnline(
      tester,
      width: 1280,
      location: OnlineLocations.input(sourceId, q: 'Levitating'),
    );
    final sel = editable(tester).controller.selection;
    expect((sel.start, sel.end), (0, 'Levitating'.length));
  });
}
