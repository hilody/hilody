import 'dart:io';

import 'package:flutter/material.dart' hide MaterialApp;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/screens/settings/ui/library/number_style_preview.dart';
import 'package:kanaru/src/screens/settings/ui/library/number_style_row.dart';
import 'package:kanaru/src/screens/settings/state/display_settings.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp;

import '../support/settings_host.dart';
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

  group('look of the cards (real font)', () {
    setUpAll(() async {
      // The test font is far wider than the bundled one: load the real face.
      final loader = FontLoader('Nunito');
      for (final f in ['Regular', 'Medium', 'Bold']) {
        final bytes = File('assets/fonts/Nunito-$f.ttf').readAsBytesSync();
        loader.addFont(Future.value(ByteData.sublistView(bytes)));
      }
      await loader.load();
    });

    const shells = [
      ('mobile', Size(412, 915), 412.0 - 32),
      ('desktop', Size(1400, 900), 344.0 - 24),
    ];
    const languages = [
      ('vi', ['Trên bìa', 'Cột số, không bìa']),
      ('en', ['On the cover', 'Number column, no cover']),
    ];

    Future<void> openRow(
      WidgetTester tester,
      Size size,
      String language, {
      double textScale = 1,
    }) async {
      await pumpSettings(
        tester,
        size: size,
        locale: Locale(language),
        textScale: textScale,
        scaffold: true,
        home: const Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: 400, child: NumberStyleRow()),
        ),
        location: '/',
      );
      await tester.tap(find.byType(NumberStyleRow));
      await tester.pumpAndSettle();
    }

    for (final (shell, size, cardWidth) in shells) {
      for (final (language, names) in languages) {
        testWidgets('$shell, $language: one column, names on one line', (
          tester,
        ) async {
          await openRow(tester, size, language);
          final cards = find.byType(KSeekStyleCard);
          expect(cards, findsNWidgets(2));
          final a = tester.getRect(cards.first);
          final b = tester.getRect(cards.last);
          expect(a.width, closeTo(cardWidth, 0.5));
          expect(b.width, a.width);
          expect(b.top, greaterThan(a.bottom), reason: 'one per row');
          for (final name in names) {
            final paragraph = tester.renderObject<RenderParagraph>(
              find.descendant(of: cards, matching: find.text(name)),
            );
            final lines = paragraph
                .getBoxesForSelection(
                  TextSelection(baseOffset: 0, extentOffset: name.length),
                )
                .length;
            expect(lines, 1, reason: '$name on one line');
          }
        });

        testWidgets('$shell, $language: preview rows ~34 high, gap 3, '
            'as wide as the card inside', (tester) async {
          await openRow(tester, size, language);
          for (final card in find.byType(KSeekStyleCard).evaluate()) {
            final cardBox = card.renderObject! as RenderBox;
            final rows = find.descendant(
              of: find.byElementPredicate((e) => e == card),
              matching: find.byType(KMediaCard),
            );
            expect(rows, findsNWidgets(3));
            // The rows are scaled: measure them on screen, not as laid out.
            // A row's widget ends with its own 4 dp list gap, scaled too.
            Rect onScreen(Finder f) {
              final box = tester.renderObject<RenderBox>(f);
              final shown = MatrixUtils.transformRect(
                box.getTransformTo(null),
                Offset.zero & box.size,
              );
              final scale = shown.width / box.size.width;
              return Rect.fromLTWH(
                shown.left,
                shown.top,
                shown.width,
                shown.height - KMediaCard.gap * scale,
              );
            }

            final r = [for (var i = 0; i < 3; i++) onScreen(rows.at(i))];
            for (final row in r) {
              expect(row.height, closeTo(34, 0.6));
            }
            expect(r[1].top - r[0].bottom, closeTo(3, 0.6));
            expect(r[2].top - r[1].bottom, closeTo(3, 0.6));
            // Inside the card: its 2 px border and 8 px padding each side.
            expect(r[0].width, closeTo(cardBox.size.width - 20, 0.6));
            // ... and they start and end at those inside edges.
            final cardRect = tester.getRect(
              find.byElementPredicate((e) => e == card),
            );
            expect(r[0].left, closeTo(cardRect.left + 10, 0.6));
            expect(r[0].right, closeTo(cardRect.right - 10, 0.6));
            expect(r[0].top, closeTo(cardRect.top + 10, 0.6));
          }
        });
      }
    }

    for (final direction in TextDirection.values) {
      testWidgets('the preview rows fill their space edge to edge, '
          '${direction.name}', (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(600, 400);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          Directionality(
            textDirection: direction,
            child: MaterialApp(
              theme: buildKanaruTheme(brightness: Brightness.light),
              home: Directionality(
                textDirection: direction,
                child: const Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: 300,
                    child: NumberStylePreview(style: KRowNumberStyle.column),
                  ),
                ),
              ),
            ),
          ),
        );
        final box = tester.renderObject<RenderBox>(
          find.byType(KMediaCard).first,
        );
        final shown = MatrixUtils.transformRect(
          box.getTransformTo(null),
          Offset.zero & box.size,
        );
        expect(shown.left, closeTo(0, 0.6));
        expect(shown.right, closeTo(300, 0.6));
        expect(shown.top, closeTo(0, 0.6));
      });
    }

    testWidgets('200 % text: cards grow, the rows stay 34 high', (
      tester,
    ) async {
      await openRow(tester, const Size(412, 915), 'vi');
      final h100 = tester.getSize(find.byType(KSeekStyleCard).first).height;
      await tester.pumpWidget(const SizedBox());
      await openRow(tester, const Size(412, 915), 'vi', textScale: 2);
      final h200 = tester.getSize(find.byType(KSeekStyleCard).first).height;
      expect(h200, greaterThan(h100));
      final row = tester.renderObject<RenderBox>(find.byType(KMediaCard).first);
      final shown = MatrixUtils.transformRect(
        row.getTransformTo(null),
        Offset.zero & row.size,
      );
      final scale = shown.width / row.size.width;
      expect(shown.height - KMediaCard.gap * scale, closeTo(34, 0.6));
    });
  });
}
