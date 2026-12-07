import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';

Widget _mini({
  KRowNumberStyle style = KRowNumberStyle.onCover,
  bool current = false,
  int number = 2,
  String title = 'Too Late',
}) => KMiniMediaRow(
  title: title,
  artist: 'The Weeknd',
  time: '3:59',
  number: number,
  current: current,
  style: style,
);

Widget _wide(Widget child, {double width = 300}) => Align(
  alignment: Alignment.topLeft,
  child: SizedBox(width: width, child: child),
);

Finder get _miniFinder => find.byType(KMiniMediaRow);

/// Fill and gradient the root box of the mini row draws.
BoxDecoration _miniDecoration(WidgetTester tester) =>
    tester
            .widget<DecoratedBox>(
              find
                  .descendant(
                    of: _miniFinder,
                    matching: find.byType(DecoratedBox),
                  )
                  .first,
            )
            .decoration
        as BoxDecoration;

TextStyle _style(WidgetTester tester, Finder of, String text) => tester
    .widget<Text>(find.descendant(of: of, matching: find.text(text)))
    .style!;

void main() {
  group('size and layout', () {
    for (final style in KRowNumberStyle.values) {
      testWidgets('${style.name}: 34 high, text block and time centred', (
        tester,
      ) async {
        useWindow(tester, const Size(400, 400));
        await tester.pumpWidget(host(_wide(_mini(style: style))));
        final row = tester.getRect(_miniFinder);
        expect(row.height, 34);
        final title = tester.getRect(find.text('Too Late'));
        final artist = tester.getRect(find.text('The Weeknd'));
        final block = title.expandToInclude(artist);
        expect(block.center.dy, closeTo(row.center.dy, 0.6));
        expect(
          tester.getRect(find.text('3:59')).center.dy,
          closeTo(row.center.dy, 0.6),
        );
      });
    }

    testWidgets(
      'cover style: 26 cover, 6 to the text, badge at the end corner',
      (tester) async {
        useWindow(tester, const Size(400, 400));
        await tester.pumpWidget(host(_wide(_mini())));
        final row = tester.getRect(_miniFinder);
        final cover = tester.getRect(find.byType(KCover));
        expect(cover.size, const Size.square(26));
        expect(cover.left - row.left, 4);
        expect(tester.getRect(find.text('Too Late')).left - cover.right, 6);
        final badge = tester.getRect(find.text('2'));
        expect(find.byType(KEqualizerIcon), findsNothing);
        expect(badge.right, lessThan(cover.right));
        expect(badge.bottom, lessThan(cover.bottom));
        expect(cover.bottom - badge.bottom, lessThan(4));
      },
    );

    testWidgets('column style: no cover, number in a 20 wide column', (
      tester,
    ) async {
      useWindow(tester, const Size(400, 400));
      await tester.pumpWidget(
        host(_wide(_mini(style: KRowNumberStyle.column))),
      );
      expect(find.byType(KCover), findsNothing);
      final row = tester.getRect(_miniFinder);
      final number = tester.getRect(find.text('2'));
      expect(number.center.dx, closeTo(row.left + 4 + 10, 0.6));
      expect(tester.getRect(find.text('Too Late')).left - (row.left + 24), 4);
    });

    testWidgets(
      'current: bars on the cover veil; in the column, bars not number',
      (tester) async {
        useWindow(tester, const Size(400, 400));
        await tester.pumpWidget(host(_wide(_mini(current: true))));
        expect(
          tester.getSize(find.byType(KEqualizerIcon)),
          const Size.square(10),
        );
        expect(find.text('2'), findsOneWidget, reason: 'badge stays');
        await tester.pumpWidget(
          host(_wide(_mini(current: true, style: KRowNumberStyle.column))),
        );
        expect(
          tester.getSize(find.byType(KEqualizerIcon)),
          const Size.square(10),
        );
        expect(find.text('2'), findsNothing);
      },
    );

    testWidgets('style comes from the scope when not given', (tester) async {
      useWindow(tester, const Size(400, 400));
      await tester.pumpWidget(
        host(
          KRowNumberStyleScope(
            style: KRowNumberStyle.column,
            child: _wide(
              const KMiniMediaRow(
                title: 'Too Late',
                artist: 'The Weeknd',
                time: '3:59',
                number: 2,
              ),
            ),
          ),
        ),
      );
      expect(find.byType(KCover), findsNothing);
    });

    for (final direction in TextDirection.values) {
      testWidgets('${direction.name}: lead at the start, time at the end', (
        tester,
      ) async {
        useWindow(tester, const Size(400, 400));
        await tester.pumpWidget(
          host(Directionality(textDirection: direction, child: _wide(_mini()))),
        );
        final row = tester.getRect(_miniFinder);
        final cover = tester.getRect(find.byType(KCover));
        final time = tester.getRect(find.text('3:59'));
        final badge = tester.getRect(find.text('2'));
        if (direction == TextDirection.ltr) {
          expect(cover.left - row.left, 4);
          expect(row.right - time.right, 6);
          expect(badge.center.dx, greaterThan(cover.center.dx));
        } else {
          expect(row.right - cover.right, 4);
          expect(time.left - row.left, 6);
          expect(badge.center.dx, lessThan(cover.center.dx));
        }
      });
    }

    testWidgets(
      'a narrow width does not overflow; the title ends in an ellipsis',
      (tester) async {
        useWindow(tester, const Size(400, 400));
        await tester.pumpWidget(
          host(
            _wide(
              _mini(title: 'A very long song title that cannot fit'),
              width: 130,
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        final paragraph = tester.renderObject<RenderParagraph>(
          find.textContaining('A very long'),
        );
        expect(paragraph.didExceedMaxLines, isTrue);
        expect(
          tester.widget<Text>(find.textContaining('A very long')).overflow,
          TextOverflow.ellipsis,
        );
      },
    );
  });

  group('text', () {
    testWidgets(
      'sizes, weights, letter spacing from the theme, and 200 % changes nothing',
      (tester) async {
        useWindow(tester, const Size(400, 400));
        await tester.pumpWidget(host(_wide(_mini())));
        final bodySpacing = Theme.of(tester.element(_miniFinder))
            .textTheme
            .bodyMedium!
            .letterSpacing;
        expect(bodySpacing, 0.25);
        final at1 = {
          for (final t in ['Too Late', 'The Weeknd', '3:59', '2'])
            t: tester.getSize(find.text(t)),
        };
        final title = _style(tester, _miniFinder, 'Too Late');
        expect((title.fontSize, title.fontWeight), (10, FontWeight.w700));
        expect(title.height! * title.fontSize!, closeTo(13, 0.01));
        final artist = _style(tester, _miniFinder, 'The Weeknd');
        expect((artist.fontSize, artist.fontWeight), (9, FontWeight.w400));
        expect(artist.height! * artist.fontSize!, closeTo(12, 0.01));
        final time = _style(tester, _miniFinder, '3:59');
        expect((time.fontSize, time.fontWeight), (8, FontWeight.w500));
        expect(time.height! * time.fontSize!, closeTo(12, 0.01));
        final badge = _style(tester, _miniFinder, '2');
        expect((badge.fontSize, badge.fontWeight), (8, FontWeight.w600));
        for (final s in [title, artist, time, badge]) {
          expect(s.letterSpacing, bodySpacing);
        }
        expect(time.fontFeatures, contains(const FontFeature.tabularFigures()));

        await tester.pumpWidget(host(_wide(_mini()), textScale: 2));
        expect(tester.getRect(_miniFinder).height, 34);
        for (final e in at1.entries) {
          expect(tester.getSize(find.text(e.key)), e.value, reason: e.key);
        }
      },
    );
  });

  group('colours match a real KMediaCard', () {
    for (final brightness in Brightness.values) {
      for (final current in [false, true]) {
        testWidgets('${brightness.name}, current: $current', (tester) async {
          useWindow(tester, const Size(500, 400));
          await tester.pumpWidget(
            host(
              _wide(
                Column(
                  children: [
                    _mini(current: current),
                    KMediaCard(
                      title: 'Real title',
                      line2: 'Real artist',
                      current: current,
                      style: KMediaCardStyle.card,
                    ),
                  ],
                ),
              ),
              brightness: brightness,
            ),
          );
          final card = find.byType(KMediaCard);
          final deco = _miniDecoration(tester);
          final material = tester.widget<Material>(
            find.descendant(of: card, matching: find.byType(Material)).first,
          );
          if (current) {
            final ink = tester.widget<Ink>(
              find.descendant(of: card, matching: find.byType(Ink)).first,
            );
            final gradient = (ink.decoration! as BoxDecoration).gradient;
            expect(deco.gradient, gradient);
            expect(deco.color, isNull);
          } else {
            expect(deco.color, material.color);
            expect(deco.gradient, isNull);
          }
          final realTitle = _style(tester, card, 'Real title');
          final realSoft = _style(tester, card, 'Real artist');
          expect(
            _style(tester, _miniFinder, 'Too Late').color,
            realTitle.color,
          );
          expect(
            _style(tester, _miniFinder, 'The Weeknd').color,
            realSoft.color,
          );
          expect(_style(tester, _miniFinder, '3:59').color, realSoft.color);
        });
      }
    }
  });
}
