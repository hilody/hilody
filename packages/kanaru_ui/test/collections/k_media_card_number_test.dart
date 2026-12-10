import 'dart:ui' show Tristate;

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/finders.dart';
import '../support/host.dart';

const _cover = Key('cover');

Widget _row({
  int? position = 3,
  bool ranked = false,
  int? positionMax,
  bool current = false,
  bool paused = false,
  bool selected = false,
  bool selecting = false,
  bool missing = false,
  bool broken = false,
  bool dimmed = false,
  bool loading = false,
  bool coverMark = true,
  KRowNumberStyle style = KRowNumberStyle.onCover,
}) => KRowNumberStyleScope(
  style: style,
  child: Align(
    alignment: Alignment.topCenter,
    child: KMediaCard(
      title: 'Blinding Lights',
      line2: 'The Weeknd',
      position: position,
      ranked: ranked,
      positionMax: positionMax,
      current: current,
      playMark: paused ? KPlayMark.paused : KPlayMark.playing,
      selected: selected,
      selecting: selecting,
      missing: missing,
      broken: broken,
      dimmed: dimmed,
      loading: loading,
      coverMark: coverMark,
      leading: const SizedBox.square(key: _cover, dimension: 56),
      style: KMediaCardStyle.flat,
      trailing: const Icon(KIcons.moreVert),
    ),
  ),
);

// One shared instance, so a rebuild can only come from the scope.
final _sharedCards = <int?, Widget>{};
Widget _bareCard(int? position) => _sharedCards.putIfAbsent(
  position,
  () => KMediaCard(
    title: 'Blinding Lights',
    position: position,
    leading: const SizedBox.square(dimension: 56),
    style: KMediaCardStyle.flat,
  ),
);

Finder get _badge => find.byKey(KMediaCard.numberBadgeKey);
Finder get _column => find.byKey(KMediaCard.numberColumnKey);

double _height(WidgetTester tester) =>
    tester.getSize(find.byType(KMediaCard)).height;

void main() {
  group('on the cover', () {
    testWidgets('a badge sits on the bottom-end corner of the cover', (
      tester,
    ) async {
      await tester.pumpWidget(host(_row()));
      expect(_badge, findsOneWidget);
      expect(find.byKey(_cover), findsOneWidget);
      final badge = tester.getRect(_badge);
      final cover = tester.getRect(find.byKey(_cover));
      expect(badge.right, closeTo(cover.right - KSpace.x1, 0.5));
      expect(badge.bottom, closeTo(cover.bottom - KSpace.x1, 0.5));
    });

    testWidgets('no badge when selected, without a number or while loading', (
      tester,
    ) async {
      await tester.pumpWidget(host(_row(selected: true)));
      expect(_badge, findsNothing);
      await tester.pumpWidget(host(_row(position: 0)));
      expect(_badge, findsNothing);
      await tester.pumpWidget(host(_row(position: null)));
      expect(_badge, findsNothing);
      await tester.pumpWidget(host(_row(loading: true)));
      expect(_badge, findsNothing);
    });

    testWidgets('unselected rows keep the badge while selecting', (
      tester,
    ) async {
      await tester.pumpWidget(host(_row(selecting: true)));
      expect(_badge, findsOneWidget);
    });

    testWidgets('a missing track loses its number, a missing rank keeps it', (
      tester,
    ) async {
      await tester.pumpWidget(host(_row(missing: true)));
      expect(_badge, findsNothing);
      await tester.pumpWidget(host(_row(missing: true, ranked: true)));
      expect(_badge, findsOneWidget);
    });

    testWidgets('a broken track keeps its number', (tester) async {
      await tester.pumpWidget(host(_row(broken: true)));
      expect(_badge, findsOneWidget);
    });

    testWidgets('only the top ranks of a ranked list are emphasised', (
      tester,
    ) async {
      bool top() =>
          tester.widget<KCoverNumberBadge>(find.byType(KCoverNumberBadge)).top;
      await tester.pumpWidget(host(_row(position: 2, ranked: true)));
      expect(top(), isTrue);
      await tester.pumpWidget(host(_row(position: 4, ranked: true)));
      expect(top(), isFalse);
      await tester.pumpWidget(host(_row(position: 2)));
      expect(top(), isFalse);
    });

    testWidgets('the badge paints above the cover content', (tester) async {
      await tester.pumpWidget(host(_row(current: true)));
      final stack = find.ancestor(of: _badge, matching: find.byType(Stack));
      final children = tester.widget<Stack>(stack.first).children;
      expect(children.last.key, KMediaCard.numberBadgeKey);
    });

    testWidgets('the number is read once, before the title', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(host(_row()));
      final label = tester.getSemantics(find.text('Blinding Lights')).label;
      expect(RegExp('3').allMatches(label), hasLength(1));
      handle.dispose();
    });
  });

  group('in a column', () {
    const column = KRowNumberStyle.column;

    testWidgets('the cover is not mounted, the number takes its place', (
      tester,
    ) async {
      await tester.pumpWidget(host(_row(style: column)));
      expect(find.byKey(_cover), findsNothing);
      expect(_badge, findsNothing);
      expect(find.text('3'), findsOneWidget);
    });

    testWidgets('the column is 40 dp wide, 8 dp before the text', (
      tester,
    ) async {
      await tester.pumpWidget(host(_row(style: column)));
      final box = tester.getRect(_column);
      final title = tester.getRect(find.text('Blinding Lights'));
      expect(box.width, KMediaCard.numberWidth);
      expect(title.left, closeTo(box.right + 8, 0.5));
      expect(
        tester.getRect(find.text('3')).center.dx,
        closeTo(box.center.dx, 0.5),
      );
    });

    testWidgets('every row of a list has the width of its widest number', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(_row(style: column, position: 1, positionMax: 1000), textScale: 2),
      );
      final wide = tester.getSize(_column).width;
      expect(wide, greaterThan(KMediaCard.numberWidth));
      await tester.pumpWidget(
        host(
          _row(style: column, position: 999, positionMax: 1000),
          textScale: 2,
        ),
      );
      expect(tester.getSize(_column).width, wide);
      expect(tester.takeException(), isNull);
      expect(
        tester.getRect(find.text('999')).width,
        lessThanOrEqualTo(wide - 2 * KSpace.x1 + 0.5),
      );
    });

    testWidgets('the column stays 40 dp for a short list at normal text', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(_row(style: column, position: 5, positionMax: 9)),
      );
      expect(tester.getSize(_column).width, KMediaCard.numberWidth);
    });

    testWidgets('the number of a top rank is bold and primary', (tester) async {
      await tester.pumpWidget(
        host(_row(style: column, position: 2, ranked: true)),
      );
      final scheme = buildKanaruTheme(brightness: Brightness.light).colorScheme;
      var style = tester.widget<Text>(find.text('2')).style!;
      expect(style.fontWeight, FontWeight.w700);
      expect(style.color, scheme.primary);
      await tester.pumpWidget(
        host(_row(style: column, position: 2, ranked: false)),
      );
      style = tester.widget<Text>(find.text('2')).style!;
      expect(style.fontWeight, isNot(FontWeight.w700));
      expect(style.fontFeatures, contains(const FontFeature.tabularFigures()));
    });

    testWidgets('a row without a number is an empty column of the same width', (
      tester,
    ) async {
      await tester.pumpWidget(host(_row(style: column, position: 0)));
      expect(tester.getSize(_column).width, KMediaCard.numberWidth);
      expect(find.text('0'), findsNothing);
      expect(find.byType(KCheckMark), findsNothing);
      expect(find.byType(KEqualizerIcon), findsNothing);
      final title = tester.getRect(find.text('Blinding Lights'));
      expect(title.left, closeTo(tester.getRect(_column).right + 8, 0.5));
    });

    testWidgets('bars while playing, the play glyph while paused', (
      tester,
    ) async {
      await tester.pumpWidget(host(_row(style: column, current: true)));
      expect(find.text('3'), findsNothing);
      expect(
        tester.widget<KEqualizerIcon>(find.byType(KEqualizerIcon)).mark,
        KPlayMark.playing,
      );
      await tester.pumpWidget(
        host(_row(style: column, current: true, paused: true)),
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<KEqualizerIcon>(find.byType(KEqualizerIcon)).mark,
        KPlayMark.paused,
      );
    });

    testWidgets('the mark beats the bars; the bars return when it ends', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(_row(style: column, current: true, selecting: true)),
      );
      await tester.pumpAndSettle();
      expect(byCheckState(KCheckState.off), findsOneWidget);
      expect(find.byType(KEqualizerIcon), findsNothing);
      await tester.pumpWidget(
        host(
          _row(style: column, current: true, selecting: true, selected: true),
        ),
      );
      await tester.pumpAndSettle();
      expect(byCheckState(KCheckState.on), findsOneWidget);
      expect(find.byType(KEqualizerIcon), findsNothing);
      await tester.pumpWidget(host(_row(style: column, current: true)));
      // The bars loop forever: step past the fade instead of settling.
      await tester.pump(KMotion.fast);
      await tester.pump(KMotion.fast);
      expect(find.byType(KCheckMark), findsNothing);
      expect(find.byType(KEqualizerIcon), findsOneWidget);
    });

    testWidgets('selecting swaps the number for the mark without moving the '
        'text', (tester) async {
      await tester.pumpWidget(host(_row(style: column)));
      final before = tester.getRect(find.text('Blinding Lights'));
      await tester.pumpWidget(host(_row(style: column, selecting: true)));
      await tester.pump(KMotion.fast ~/ 2);
      expect(tester.getRect(find.text('Blinding Lights')), before);
      await tester.pumpAndSettle();
      expect(find.text('3'), findsNothing);
      expect(byCheckState(KCheckState.off), findsOneWidget);
      await tester.pumpWidget(host(_row(style: column)));
      await tester.pumpAndSettle();
      expect(find.text('3'), findsOneWidget);
      expect(find.byType(KCheckMark), findsNothing);
      expect(tester.getRect(find.text('Blinding Lights')), before);
    });

    testWidgets('animations off: the swap is instant', (tester) async {
      await tester.pumpWidget(
        host(_row(style: column, selecting: true), reduceMotion: true),
      );
      await tester.pumpWidget(host(_row(style: column), reduceMotion: true));
      await tester.pump();
      expect(find.byType(KCheckMark), findsNothing);
      expect(find.text('3'), findsOneWidget);
    });

    testWidgets('"3." is read once before the title, never "0."', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(host(_row(style: column)));
      var label = tester.getSemantics(find.text('Blinding Lights')).label;
      expect(label, startsWith('3.'));
      expect(RegExp('3').allMatches(label), hasLength(1));
      // Also while the mark covers the number.
      await tester.pumpWidget(host(_row(style: column, selecting: true)));
      await tester.pumpAndSettle();
      label = tester.getSemantics(find.text('Blinding Lights')).label;
      expect(label, startsWith('3.'));
      await tester.pumpWidget(host(_row(style: column, position: 0)));
      label = tester.getSemantics(find.text('Blinding Lights')).label;
      expect(label, isNot(contains('0.')));
      handle.dispose();
    });

    for (final paused in [false, true]) {
      testWidgets('a current row is still read as its number, '
          '${paused ? 'paused' : 'playing'}', (tester) async {
        final handle = tester.ensureSemantics();
        await tester.pumpWidget(
          host(_row(style: column, current: true, paused: paused)),
        );
        final label = tester.getSemantics(find.text('Blinding Lights')).label;
        expect(label, startsWith('3.'));
        expect(RegExp('3').allMatches(label), hasLength(1));
        handle.dispose();
      });
    }

    testWidgets('selection is announced by the card', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(host(_row(style: column, selected: true)));
      await tester.pumpAndSettle();
      final data = tester
          .getSemantics(find.text('Blinding Lights'))
          .getSemanticsData();
      expect(data.flagsCollection.isSelected, Tristate.isTrue);
      expect(data.label, startsWith('3.'));
      handle.dispose();
    });

    for (final dimmedOrMissing in ['dimmed', 'missing']) {
      testWidgets('the mark of a $dimmedOrMissing, selected row stays opaque', (
        tester,
      ) async {
        await tester.pumpWidget(
          host(
            _row(
              style: column,
              selecting: true,
              selected: true,
              dimmed: dimmedOrMissing == 'dimmed',
              missing: dimmedOrMissing == 'missing',
            ),
          ),
        );
        await tester.pumpAndSettle();
        final mark = byCheckState(KCheckState.on);
        expect(mark, findsOneWidget);
        var lowest = 1.0;
        for (final e
            in find
                .ancestor(
                  of: mark,
                  matching: find.byWidgetPredicate(
                    (w) => w is Opacity || w is AnimatedOpacity,
                  ),
                )
                .evaluate()) {
          final w = e.widget;
          final v = w is Opacity ? w.opacity : (w as AnimatedOpacity).opacity;
          if (v < lowest) lowest = v;
        }
        expect(lowest, 1);
        // On the column's spot.
        expect(
          tester.getCenter(mark).dx,
          closeTo(tester.getCenter(_column).dx, 0.5),
        );
      });
    }
  });

  group('both styles', () {
    for (final scale in [1.0, 2.0]) {
      testWidgets('the row is as tall as extentOf says (text $scale)', (
        tester,
      ) async {
        await tester.pumpWidget(host(_row(), textScale: scale));
        final cover = _height(tester);
        await tester.pumpWidget(
          host(_row(style: KRowNumberStyle.column), textScale: scale),
        );
        final column = _height(tester);
        final scaler = TextScaler.linear(scale);
        expect(cover, closeTo(KMediaCard.extentOf(scaler), 0.5));
        expect(column, cover);
      });
    }

    testWidgets('a list without numbers keeps the cover in both styles', (
      tester,
    ) async {
      for (final style in KRowNumberStyle.values) {
        await tester.pumpWidget(host(_row(position: null, style: style)));
        expect(find.byKey(_cover), findsOneWidget);
        expect(_badge, findsNothing);
        expect(_column, findsNothing);
      }
    });

    testWidgets('a loading row keeps its cover block without a number', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          KRowNumberStyleScope(
            style: KRowNumberStyle.column,
            child: KMediaCard(title: '', loading: true),
          ),
        ),
      );
      expect(find.byType(KCover), findsOneWidget);
      final plain = _height(tester);
      // A numbered loading row: empty column, no cover block, same height.
      await tester.pumpWidget(
        host(
          KRowNumberStyleScope(
            style: KRowNumberStyle.column,
            child: KMediaCard(title: '', loading: true, position: 0),
          ),
        ),
      );
      expect(find.byType(KCover), findsNothing);
      expect(_height(tester), plain);
    });

    testWidgets('a numbered loading row in cover style has its cover block', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(KMediaCard(title: '', loading: true, position: 0)),
      );
      expect(find.byType(KCover), findsOneWidget);
    });

    testWidgets('a row without a number does not rebuild when the style '
        'changes', (tester) async {
      var rebuilds = 0;
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        if (element.widget is KMediaCard) rebuilds++;
      };
      addTearDown(() => debugOnRebuildDirtyWidget = null);

      Widget scoped(KRowNumberStyle style, int? position) =>
          host(KRowNumberStyleScope(style: style, child: _bareCard(position)));
      await tester.pumpWidget(scoped(KRowNumberStyle.onCover, null));
      rebuilds = 0;
      await tester.pumpWidget(scoped(KRowNumberStyle.column, null));
      expect(rebuilds, 0);
      // A numbered row does.
      await tester.pumpWidget(scoped(KRowNumberStyle.onCover, 3));
      rebuilds = 0;
      await tester.pumpWidget(scoped(KRowNumberStyle.column, 3));
      expect(rebuilds, greaterThan(0));
    });

    testWidgets('the number follows the style when it changes', (tester) async {
      await tester.pumpWidget(host(_row()));
      expect(_badge, findsOneWidget);
      await tester.pumpWidget(host(_row(style: KRowNumberStyle.column)));
      expect(_badge, findsNothing);
      expect(_column, findsOneWidget);
    });

    testWidgets('right to left: the column sits at the start (right)', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          Directionality(
            textDirection: TextDirection.rtl,
            child: _row(style: KRowNumberStyle.column),
          ),
        ),
      );
      final column = tester.getRect(_column);
      final title = tester.getRect(find.text('Blinding Lights'));
      expect(column.center.dx, greaterThan(title.center.dx));
    });
  });

  group('skeleton list', () {
    Widget list(KRowNumberStyle style, {required bool numbered}) => host(
      KRowNumberStyleScope(
        style: style,
        child: SizedBox(
          height: 400,
          child: KMediaCardSkeletonList(rowCount: 3, numbered: numbered),
        ),
      ),
    );

    testWidgets('numbered: empty columns in the column style', (tester) async {
      await tester.pumpWidget(list(KRowNumberStyle.column, numbered: true));
      expect(_column, findsNWidgets(3));
      expect(find.byType(KCover), findsNothing);
    });

    testWidgets('numbered: cover blocks in the cover style', (tester) async {
      await tester.pumpWidget(list(KRowNumberStyle.onCover, numbered: true));
      expect(find.byType(KCover), findsNWidgets(3));
      expect(_column, findsNothing);
    });

    testWidgets('not numbered: cover blocks in both styles', (tester) async {
      await tester.pumpWidget(list(KRowNumberStyle.column, numbered: false));
      expect(find.byType(KCover), findsNWidgets(3));
    });
  });
}
