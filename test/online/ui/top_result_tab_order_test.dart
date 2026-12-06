import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/l10n/gen/app_localizations.dart';
import 'package:kanaru/src/online/domain/contract/online_capabilities.dart';
import 'package:kanaru/src/online/state/search/online_play.dart';
import 'package:kanaru/src/online/ui/rows/online_top_result_buttons.dart';
import 'package:kanaru/src/online/ui/rows/online_top_result_card.dart';

import 'menus/menu_support.dart';
import 'online_ui_support.dart' show sourceId;
import 'results_test_support.dart';

AppLocalizations get _en => lookupAppLocalizations(const Locale('en'));

Future<void> _pump(WidgetTester tester, double width) =>
    MenuRig(capabilities: const OnlineCapabilities(album: true)).pump(
      tester,
      Center(
        child: OnlineTopResultCard(
          card: topSong,
          listKey: const SearchListKey((installId: sourceId, query: 'q')),
          onPlay: (_) {},
        ),
      ),
      width: width,
    );

bool _inButton(FocusNode n) =>
    n.context?.findAncestorWidgetOfExactType<OnlineTopResultButtonGroup>() !=
    null;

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

/// The label of the button that has focus (Phát, ♥ or ⋮).
String _focusedButton(WidgetTester tester) {
  final semantics = tester.getSemantics(
    find.byElementPredicate((e) => e == _focus.context),
  );
  return semantics.label;
}

void main() {
  // The card surface and its buttons are separate stops: Tab from the
  // surface reaches Phát, then ♥, then ⋮, in that order.
  for (final width in [412.0, 1280.0]) {
    testWidgets('Tab walks card, Phát, ♥, ⋮, $width wide', (tester) async {
      final semantics = tester.ensureSemantics();
      await _pump(tester, width);
      await _focusCard(tester);
      final seen = <String>[];
      for (var i = 0; i < 3; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        expect(_inButton(_focus), isTrue, reason: 'stop ${i + 1}');
        seen.add(_focusedButton(tester));
      }
      expect(seen, [
        _en.onlinePlay,
        _en.libraryFavoriteLabel,
        _en.libraryMenuMore,
      ]);
      semantics.dispose();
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
