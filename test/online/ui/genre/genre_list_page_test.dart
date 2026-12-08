import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/failure/online_failure.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/browse/browse_fixtures.dart' show failed;
import '../online_ui_support.dart';
import 'genre_support.dart';

Future<GenreEnv> _open(
  WidgetTester tester, {
  double width = 412,
  double textScale = 1,
  Brightness brightness = Brightness.light,
  bool answer = true,
}) async {
  final env = await pumpGenre(
    tester,
    location: genresLocation,
    width: width,
    textScale: textScale,
    brightness: brightness,
  );
  if (answer) {
    env.client.genreLists.single.answer(genresOk(sampleGenres().groups));
    await tester.pumpAndSettle();
  }
  return env;
}

double _top(WidgetTester tester, String label) =>
    tester.getTopLeft(find.text(label)).dy;

void main() {
  testWidgets('groups come in the plugin order, the untitled ones untitled', (
    tester,
  ) async {
    await _open(tester);
    expect(find.text('Thể loại'), findsOneWidget); // header
    expect(find.text('Mood'), findsOneWidget);
    // Untitled group first (Pop, Rock), then Mood, then an untitled one.
    expect(_top(tester, 'Rock'), lessThan(_top(tester, 'Mood')));
    expect(_top(tester, 'Mood'), lessThan(_top(tester, 'Chill')));
    expect(_top(tester, 'Workout'), lessThan(_top(tester, 'Jazz')));
    // Only the titled group has a heading.
    expect(find.byType(KColorTile), findsNWidgets(7));
    // The colour follows the name, like the library genre of that name.
    final pop = find.widgetWithText(KColorTile, 'Pop');
    expect(tester.widget<KColorTile>(pop).seed, 'Pop');
    expect(tester.widget<KColorTile>(pop).subtitle, isNull);
  });

  testWidgets('mobile shows two columns, 412 x 800', (tester) async {
    await _open(tester);
    final pop = tester.getTopLeft(find.text('Pop'));
    final rock = tester.getTopLeft(find.text('Rock'));
    expect(pop.dy, rock.dy);
    expect(rock.dx, greaterThan(pop.dx));
    final chill = tester.getTopLeft(find.text('Chill'));
    final focus = tester.getTopLeft(find.text('Focus'));
    final work = tester.getTopLeft(find.text('Workout'));
    expect(chill.dy, focus.dy);
    expect(work.dy, greaterThan(chill.dy));
  });

  testWidgets('desktop adds columns with the width, 1280 x 800', (
    tester,
  ) async {
    await _open(tester, width: 1280);
    final chill = tester.getTopLeft(find.text('Chill'));
    final focus = tester.getTopLeft(find.text('Focus'));
    final work = tester.getTopLeft(find.text('Workout'));
    final sleep = tester.getTopLeft(find.text('Sleep'));
    // Four tiles fit one row, where three did at the old 720 column.
    expect(chill.dy, focus.dy);
    expect(focus.dy, work.dy);
    expect(work.dy, sleep.dy);
    // The grid spans the window between the gutters, not a readable column.
    final tiles = find.byType(KColorTile);
    var left = double.infinity;
    var right = 0.0;
    for (final e in tiles.evaluate()) {
      final r = tester.getRect(find.byWidget(e.widget));
      if (r.left < left) left = r.left;
      if (r.right > right) right = r.right;
    }
    expect(left, 24);
    expect(right, lessThanOrEqualTo(1280 - 24));
    expect(right, greaterThan(KLayout.readable));
  });

  testWidgets('a tile tap opens the genre with the tapped genre as extra', (
    tester,
  ) async {
    final env = await _open(tester);
    await tester.tap(find.text('Chill'));
    await tester.pumpAndSettle();
    expect(env.h.locationWithQuery, genreLocation('chill'));
    // The pushed page knows the title from `extra` before it loads.
    expect(find.text('Chill'), findsWidgets);
    expect(env.client.pages.single.script!.input, 'chill');
  });

  testWidgets('loading shows grey tiles and a grey group title', (
    tester,
  ) async {
    await _open(tester, answer: false);
    expect(find.byType(KColorTile), findsNWidgets(6));
    expect(find.text('Thể loại'), findsOneWidget);
    expect(find.bySemanticsLabel('Đang tải'), findsOneWidget);
  });

  testWidgets('a failure leaves only the back button in the header', (
    tester,
  ) async {
    final env = await _open(tester, answer: false);
    env.client.genreLists.single.answer(failed(OnlineFailureKind.busy));
    await tester.pumpAndSettle();
    // The header holds no title; the view names the page.
    expect(find.text('Thể loại'), findsNothing);
    expect(find.textContaining('Thể loại'), findsOneWidget);
    expect(find.text('Thử lại'), findsOneWidget);
    expect(find.byType(KColorTile), findsNothing);
  });

  testWidgets('retry runs the list again', (tester) async {
    final env = await _open(tester, answer: false);
    env.client.genreLists.single.answer(failed(OnlineFailureKind.busy));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Thử lại'));
    await tester.pump();
    expect(env.client.genreLists, hasLength(2));
  });

  testWidgets('a missing setting shows the config strip and runs nothing', (
    tester,
  ) async {
    final env = await pumpGenre(
      tester,
      location: genresLocation,
      overrides: [
        testConfigStatus.overrideWith(
          () => TestConfigStatus(configStatus(missing: ['API key'])),
        ),
      ],
    );
    expect(env.client.calls, isEmpty);
    expect(find.textContaining('API key'), findsWidgets);
    expect(find.byType(KColorTile), findsNothing);
  });

  for (final dark in [false, true]) {
    testWidgets(
      '200 % text grows the tile, one line, ${dark ? 'dark' : 'light'}',
      (tester) async {
        await _open(
          tester,
          textScale: 2,
          brightness: dark ? Brightness.dark : Brightness.light,
        );
        final tile = tester.getSize(find.byType(KColorTile).first);
        expect(tile.height, greaterThan(KColorTile.minHeight));
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('a tile is named by its label, a group title is a header', (
    tester,
  ) async {
    await _open(tester);
    final handle = tester.ensureSemantics();
    expect(find.bySemanticsLabel('Pop'), findsOneWidget);
    expect(
      tester.getSemantics(find.text('Mood')),
      isSemantics(label: 'Mood', isHeader: true),
    );
    handle.dispose();
  });
}
