import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/ui/results/ask_row.dart';
import 'package:hilody/src/online/ui/results/search_place_button.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../support/icon_button_finders.dart';
import '../settings/ai/ai_skills_host.dart' show loadAppFont;
import 'search_source_support.dart';
import 'search_test_support.dart';

Future<void> _open(SearchHost h, String place) async {
  await h.tester.tap(byIconButton('Nơi tìm: $place'));
  await h.tester.pumpAndSettle();
}

Finder _row(String name) => find.widgetWithText(SelectionRow, name);

void main() {
  setUpAll(loadAppFont);

  testWidgets('no source that can play: no button', (tester) async {
    final (h, _) = await pumpSourceSearch(tester, place: null);
    expect(byIconButton('Nơi tìm: Tất cả'), findsOneWidget);
    h.container.read(testPlaying.notifier).set(const {});
    await tester.pumpAndSettle();
    expect(find.byType(SearchPlaceButton), findsNothing);
    await h.type('song');
    expect(find.text('Song 1'), findsOneWidget);
    expect(find.byType(AskRow), findsNothing);
    await h.end();
  });

  testWidgets('"Tất cả" comes first and is what an unchosen place means', (
    tester,
  ) async {
    final (h, runner) = await pumpSourceSearch(tester, place: null);
    await h.type('song');
    expect(runner.calls, isEmpty);
    await _open(h, 'Tất cả');
    expect(tester.widget<SelectionRow>(_row('Tất cả')).selected, isTrue);
    expect(find.text('Thư viện và 2 nguồn nhạc'), findsOneWidget);
    expect(
      tester.getTopLeft(_row('Tất cả')).dy,
      lessThan(tester.getTopLeft(_row('Thư viện')).dy),
    );
    // Picked: the typed text is sent to every source.
    await tester.tap(_row('Tất cả'));
    await tester.pumpAndSettle();
    expect(runner.callsOf(youtube, 'search'), 1);
    expect(runner.callsOf(audius, 'search'), 1);
    await h.end();
  });

  testWidgets('a pick searches the typed text there, once', (tester) async {
    final (h, runner) = await pumpSourceSearch(tester, place: 'library');
    await h.type('song');
    expect(find.text('Song 1'), findsOneWidget);
    expect(runner.calls, isEmpty);

    await _open(h, 'Thư viện');
    expect(find.text('Tìm ở đâu'), findsOneWidget);
    expect(tester.widget<SelectionRow>(_row('Thư viện')).selected, isTrue);
    await tester.tap(_row('Audius'));
    await tester.pumpAndSettle();
    expect(find.text('Tìm ở đâu'), findsNothing);
    expect(runner.callsOf(audius, 'search'), 1);
    expect(runner.calls, hasLength(1));
    expect(find.text('Shivers 0'), findsOneWidget);

    await _open(h, 'Audius');
    await tester.tap(_row('YouTube'));
    await tester.pumpAndSettle();
    expect(runner.callsOf(youtube, 'search'), 1);
    expect(runner.calls, hasLength(2));
    await h.end();
  });

  testWidgets('the place is remembered; a removed source gives the library', (
    tester,
  ) async {
    final settings = await storedPlace('plugin:$audius');
    final (h, runner) = await pumpSourceSearch(tester, settings: settings);
    expect(byIconButton('Nơi tìm: Audius'), findsOneWidget);
    await h.type('song');
    expect(find.text('Song 1'), findsNothing);

    h.container.read(testPlaying.notifier).set(const {youtube: 'YouTube'});
    await tester.pumpAndSettle();
    expect(byIconButton('Nơi tìm: Thư viện'), findsOneWidget);
    expect(find.text('Song 1'), findsOneWidget);
    expect(runner.calls, isEmpty);
    expect(settings.read('search.place'), 'plugin:$audius');
    await h.end();
  });

  testWidgets('screen reader, 200 % text and a very long name', (tester) async {
    final semantics = tester.ensureSemantics();
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    const long = 'Kho nhạc trực tuyến có cái tên rất là dài của cộng đồng';
    final (h, _) = await pumpSourceSearch(tester, width: 360, place: 'library');
    h.container.read(testPlaying.notifier).set(const {youtube: long});
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel(RegExp('Nơi tìm: Thư viện')), findsOneWidget);
    await _open(h, 'Thư viện');
    await tester.tap(_row(long));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel(RegExp('Nơi tìm: $long')), findsOneWidget);
    await h.type('a very long query that the ask row must wrap onto lines');
    expect(tester.takeException(), isNull);
    semantics.dispose();
    await h.end();
  });
}
