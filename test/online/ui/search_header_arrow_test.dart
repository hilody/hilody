import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/l10n/gen/app_localizations.dart';
import 'package:kanaru/src/online/ui/search/online_search_header.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<List<LogicalKeyboardKey>> press(
    WidgetTester tester, {
    required bool hasRow,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 800);
    addTearDown(tester.view.reset);
    final seen = <LogicalKeyboardKey>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: buildKanaruTheme(brightness: Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Focus(
            onKeyEvent: (_, e) {
              if (e is KeyDownEvent) seen.add(e.logicalKey);
              return KeyEventResult.ignored;
            },
            child: OnlineSearchHeader(
              controller: TextEditingController(),
              focusNode: FocusNode(),
              placeholder: 'Search',
              onBack: () {},
              onSubmitted: (_) {},
              onChanged: (_) {},
              onEscapeWhenEmpty: () {},
              onArrowDown: () => hasRow,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    return seen;
  }

  testWidgets('↓ with a row under the field is taken by the page', (
    tester,
  ) async {
    expect(await press(tester, hasRow: true), isEmpty);
  });

  testWidgets('↓ with no row is left to the field and its ancestors', (
    tester,
  ) async {
    expect(await press(tester, hasRow: false), [LogicalKeyboardKey.arrowDown]);
  });
}
