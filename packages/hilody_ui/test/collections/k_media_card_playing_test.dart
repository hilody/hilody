import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';

void main() {
  for (final brightness in Brightness.values) {
    for (final direction in TextDirection.values) {
      for (final kind in [KMediaCard, KMiniMediaRow, KGridCard]) {
        testWidgets(
          '$kind playback stripe, colours and state $brightness $direction',
          (tester) async {
            useWindow(tester, const Size(400, 800));
            final grid = kind == KGridCard;
            final mini = kind == KMiniMediaRow;
            final scheme = buildHilodyTheme(brightness: brightness).colorScheme;
            final title = find.text('Blinding Lights');
            final artist = find.text('The Weeknd');
            final cover = mini
                ? find.byType(KCover)
                : find.byKey(const Key('cover'));
            final frame = find
                .descendant(
                  of: find.byType(kind),
                  matching: find.byType(Material),
                )
                .first;
            final stripe = find.byWidgetPredicate(
              (w) =>
                  w is DecoratedBox &&
                  w.decoration is BoxDecoration &&
                  (w.decoration as BoxDecoration).borderRadius ==
                      const BorderRadiusDirectional.horizontal(
                        end: Radius.circular(4),
                      ),
            );
            Color? ink(Finder f) => tester.widget<Text>(f).style?.color;
            const art = SizedBox.expand(key: Key('cover'));
            Future<void> show({
              bool current = false,
              bool selected = false,
              bool dimmed = false,
            }) async {
              final Widget card = grid
                  ? KGridCard(
                      filled: true,
                      title: 'Blinding Lights',
                      subtitle: 'The Weeknd',
                      detail: '3:20',
                      current: current,
                      selected: selected,
                      dimmed: dimmed,
                      coverBuilder: (_, _) => art,
                    )
                  : mini
                  ? KMiniMediaRow(
                      title: 'Blinding Lights',
                      artist: 'The Weeknd',
                      time: '3:20',
                      number: 1,
                      current: current,
                      selected: selected,
                      dimmed: dimmed,
                      style: KRowNumberStyle.onCover,
                    )
                  : KMediaCard(
                      title: 'Blinding Lights',
                      line2: 'The Weeknd',
                      line3: '3:20',
                      leading: art,
                      current: current,
                      selected: selected,
                      dimmed: dimmed,
                    );
              await tester.pumpWidget(
                host(
                  Directionality(
                    textDirection: direction,
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: SizedBox(width: 280, child: card),
                    ),
                  ),
                  brightness: brightness,
                  reduceMotion: true,
                ),
              );
            }

            await show();
            final original = tester.element(cover);
            final positions = [
              title,
              artist,
              cover,
            ].map(tester.getRect).toList();
            Color? fill() => mini
                ? (tester
                              .widget<DecoratedBox>(
                                find
                                    .descendant(
                                      of: find.byType(kind),
                                      matching: find.byType(DecoratedBox),
                                    )
                                    .first,
                              )
                              .decoration
                          as BoxDecoration)
                      .color
                : tester.widget<Material>(frame).color;
            final normalFill = fill();
            expect(stripe, findsNothing);
            expect(ink(title), scheme.onSurface);
            for (final (selected, dimmed) in [
              (false, false),
              (true, false),
              (false, true),
            ]) {
              await show(current: true, selected: selected, dimmed: dimmed);
              expect(tester.element(cover), same(original));
              expect([title, artist, cover].map(tester.getRect), positions);
              expect(stripe, findsOneWidget);
              final mark = tester.getRect(stripe);
              final bounds = tester.getRect(mini ? find.byType(kind) : frame);
              expect(mark.width, 4);
              expect(
                mark.left,
                direction == TextDirection.ltr ? bounds.left : bounds.right - 4,
              );
              expect(mark.top, grid ? positions.first.top : bounds.top + 10);
              expect(
                mark.bottom,
                grid
                    ? tester.getRect(find.text('3:20')).bottom
                    : bounds.bottom - 10,
              );
              expect(
                (tester.widget<DecoratedBox>(stripe).decoration
                        as BoxDecoration)
                    .color,
                scheme.primary,
              );
              expect(
                ink(title),
                selected
                    ? KRowColors.onSelected(scheme, brightness)
                    : scheme.primary,
              );
              final soft = selected
                  ? KRowColors.onSelected(
                      scheme,
                      brightness,
                    ).withValues(alpha: KRowColors.containerSoftAlpha)
                  : dimmed
                  ? KRowColors.disabledSubtitle(scheme, brightness)
                  : scheme.onSurfaceVariant;
              expect(ink(artist), soft);
              expect(ink(find.text('3:20')), soft);
              expect(
                fill(),
                selected ? KRowColors.selected(scheme, brightness) : normalFill,
              );
            }
            await show();
            expect(stripe, findsNothing);
            expect(tester.element(cover), same(original));
            expect([title, artist, cover].map(tester.getRect), positions);
            expect(ink(title), scheme.onSurface);
          },
        );
      }
    }
  }
}
