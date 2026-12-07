import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/screens/settings/state/display_settings.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import 'library_host.dart';

const _caption = 'Applies to album and playlist pages and charts.';

/// The card named [name] in the picker.
Finder _cardFinder(String name) =>
    find.ancestor(of: find.text(name), matching: find.byType(KSeekStyleCard));

void main() {
  KRowNumberStyle style(LibraryHarness h) =>
      h.settings.container.read(numberStyleProvider);

  testWidgets('the row follows Language source and shows the style', (
    tester,
  ) async {
    final h = await openLibrary(tester);
    final language = tester.getTopLeft(find.text('Language source')).dy;
    final number = tester.getTopLeft(find.text('Number style')).dy;
    final merge = tester
        .getTopLeft(find.text('Merge folders with a single subfolder'))
        .dy;
    expect(number, greaterThan(language));
    expect(number, lessThan(merge));
    expect(find.text('On the cover'), findsOneWidget);

    await h.settings.container
        .read(numberStyleProvider.notifier)
        .set(KRowNumberStyle.column);
    await tester.pump();
    expect(find.text('Number column, no cover'), findsOneWidget);
    expect(find.text('On the cover'), findsNothing);
  });

  testWidgets('picker: caption, both cards, choose sets the style and closes', (
    tester,
  ) async {
    final h = await openLibrary(tester);
    await tester.tap(find.text('Number style'));
    await tester.pumpAndSettle();
    expect(find.text(_caption), findsOneWidget);
    expect(_cardFinder('On the cover'), findsOneWidget);
    expect(_cardFinder('Number column, no cover'), findsOneWidget);
    // Plain choice: no cog on a card.
    expect(find.byIcon(KIcons.customise), findsNothing);

    await tester.tap(find.text('Number column, no cover'));
    await tester.pumpAndSettle();
    expect(style(h), KRowNumberStyle.column);
    expect(h.settings.store.read('library.number_style'), 'column');
    expect(find.text(_caption), findsNothing);
    expect(find.text('Number column, no cover'), findsOneWidget);
  });

  testWidgets('the chosen card is announced as selected, the other is not', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final h = await openLibrary(tester);
    await h.settings.container
        .read(numberStyleProvider.notifier)
        .set(KRowNumberStyle.column);
    await tester.pump();
    await tester.tap(find.text('Number style'));
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(_cardFinder('Number column, no cover')),
      isSemantics(
        isSelected: true,
        isInMutuallyExclusiveGroup: true,
        isFocusable: true,
        hasSelectedState: true,
      ),
    );
    // Both cards are in the list; only the chosen one is selected.
    expect(
      tester.getSemantics(find.bySemanticsLabel(RegExp('On the cover')).last),
      isNot(isSemantics(isSelected: true)),
    );
    semantics.dispose();
  });

  testWidgets('Esc keeps the value and writes nothing', (tester) async {
    final h = await openLibrary(tester);
    await tester.tap(find.text('Number style'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text(_caption), findsNothing);
    expect(style(h), KRowNumberStyle.onCover);
    expect(h.settings.store.read('library.number_style'), isNull);
  });

  testWidgets('choosing the style already set writes nothing', (tester) async {
    final h = await openLibrary(tester);
    await tester.tap(find.text('Number style'));
    await tester.pumpAndSettle();
    await tester.tap(_cardFinder('On the cover'));
    await tester.pumpAndSettle();
    expect(find.text(_caption), findsNothing);
    expect(h.settings.store.read('library.number_style'), isNull);
  });

  testWidgets('desktop panel: same picker, Esc closes it', (tester) async {
    final h = await openLibrary(tester, size: const Size(1400, 2600));
    await tester.tap(find.text('Number style'));
    await tester.pumpAndSettle();
    expect(find.text(_caption), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text(_caption), findsNothing);
    expect(style(h), KRowNumberStyle.onCover);
  });

  testWidgets('both previews show playing bars on row 2 while nothing plays', (
    tester,
  ) async {
    await openLibrary(tester);
    await tester.tap(find.text('Number style'));
    await tester.pumpAndSettle();
    for (final name in ['On the cover', 'Number column, no cover']) {
      final card = _cardFinder(name);
      final bars = find.descendant(
        of: card,
        matching: find.byType(KEqualizerIcon),
      );
      expect(bars, findsOneWidget, reason: name);
      expect(tester.widget<KEqualizerIcon>(bars).playing, isTrue);
      // Row 2: between the first and the third title of that card.
      Finder title(String t) =>
          find.descendant(of: card, matching: find.text(t));
      final y = tester.getCenter(bars).dy;
      expect(y, greaterThan(tester.getCenter(title('Alone Again')).dy));
      expect(y, lessThan(tester.getCenter(title('Hardest to Love')).dy));
    }
  });
}
