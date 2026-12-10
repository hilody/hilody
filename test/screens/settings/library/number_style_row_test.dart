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

  testWidgets('each card draws its own style, and only "Too Late" plays', (
    tester,
  ) async {
    await openLibrary(tester);
    await tester.tap(find.text('Number style'));
    await tester.pumpAndSettle();
    const covers = {'On the cover': 3, 'Number column, no cover': 0};
    for (final MapEntry(key: name, value: coverCount) in covers.entries) {
      final card = _cardFinder(name);
      final rows = find.descendant(
        of: card,
        matching: find.byType(KMiniMediaRow),
      );
      expect(rows, findsNWidgets(3), reason: name);
      expect(
        [
          for (var i = 0; i < 3; i++)
            tester.widget<KMiniMediaRow>(rows.at(i)).current,
        ],
        [false, true, false],
        reason: '$name: which row plays',
      );
      expect(
        find.descendant(of: card, matching: find.byType(KCover)),
        findsNWidgets(coverCount),
        reason: '$name: covers',
      );
      final bars = find.descendant(
        of: card,
        matching: find.byType(KEqualizerIcon),
      );
      expect(bars, findsOneWidget, reason: name);
      expect(tester.widget<KEqualizerIcon>(bars).mark, KPlayMark.playing);
      final playing = tester.getRect(
        find.ancestor(
          of: find.descendant(of: card, matching: find.text('Too Late')),
          matching: find.byType(KMiniMediaRow),
        ),
      );
      expect(playing.contains(tester.getCenter(bars)), isTrue, reason: name);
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

        testWidgets('$shell, $language: preview rows 34 high, gap 3, '
            'as wide as the card inside', (tester) async {
          await openRow(tester, size, language);
          for (final card in find.byType(KSeekStyleCard).evaluate()) {
            final cardBox = card.renderObject! as RenderBox;
            final rows = find.descendant(
              of: find.byElementPredicate((e) => e == card),
              matching: find.byType(KMiniMediaRow),
            );
            expect(rows, findsNWidgets(3));
            final r = [for (var i = 0; i < 3; i++) tester.getRect(rows.at(i))];
            for (final row in r) {
              expect(row.height, 34);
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
        final shown = tester.getRect(find.byType(KMiniMediaRow).first);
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
      for (final row in find.byType(KMiniMediaRow).evaluate()) {
        expect((row.renderObject! as RenderBox).size.height, 34);
      }
    });
  });
}
