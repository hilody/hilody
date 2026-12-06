import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/l10n/gen/app_localizations.dart';
import 'package:kanaru/src/online/state/search/online_play.dart';
import 'package:kanaru/src/online/ui/rows/online_top_result_card.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'results_test_support.dart';

Future<void> _pump(WidgetTester tester, double width) async {
  tester.view.physicalSize = Size(width, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: buildKanaruTheme(brightness: Brightness.light),
        locale: const Locale('vi'),
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Center(
            child: OnlineTopResultCard(
              card: topSong,
              listKey: const SearchListKey(searchKey),
              onPlay: (_) {},
            ),
          ),
        ),
      ),
    ),
  );
}

bool _inButton(FocusNode n) {
  final ctx = n.context;
  if (ctx == null) return false;
  if (ctx.widget is ButtonStyleButton) return true;
  var found = false;
  ctx.visitAncestorElements((e) {
    if (e.widget is ButtonStyleButton) found = true;
    return !found;
  });
  return found;
}

bool _inCard(FocusNode n) =>
    n.context?.findAncestorWidgetOfExactType<OnlineTopResultCard>() != null;

/// Puts focus on the card itself (its surface), as a click or a Tab onto it.
Future<void> _focusCard(WidgetTester tester) async {
  final surface = FocusManager.instance.rootScope.descendants.firstWhere(
    (n) => n.canRequestFocus && _inCard(n) && !_inButton(n),
  );
  surface.requestFocus();
  await tester.pumpAndSettle();
  expect(FocusManager.instance.primaryFocus, surface);
}

FocusNode get _focus => FocusManager.instance.primaryFocus!;

void main() {
  // The card surface and its button are separate stops: Tab from the surface
  // must reach [Phát], not skip past it.
  for (final width in [412.0, 1280.0]) {
    testWidgets('Tab moves from the card to Phát, $width wide', (tester) async {
      await _pump(tester, width);
      await _focusCard(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(_inButton(_focus), isTrue);
    });

    testWidgets('nextFocus from the card lands on Phát, $width wide', (
      tester,
    ) async {
      await _pump(tester, width);
      await _focusCard(tester);
      FocusScope.of(_focus.context!).nextFocus();
      await tester.pumpAndSettle();
      expect(_inButton(_focus), isTrue);
    });

    // The first Tab onto the card switches the focus ring on; the card must
    // keep the focus it just got (it used to fall back to the page).
    testWidgets('Tab from a fresh page: card, then Phát, $width wide', (
      tester,
    ) async {
      await _pump(tester, width);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(_inCard(_focus) && !_inButton(_focus), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(_inButton(_focus), isTrue);
    });
  }
}
