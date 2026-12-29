import 'package:flutter_test/flutter_test.dart';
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
    expect(byIconButton('Nơi tìm: Thư viện'), findsOneWidget);
    h.container.read(testPlaying.notifier).set(const {});
    await tester.pumpAndSettle();
    expect(byIconButton('Nơi tìm: Thư viện'), findsNothing);
    await h.end();
  });

  testWidgets('a pick searches the typed text there, once', (tester) async {
    final (h, runner) = await pumpSourceSearch(tester, place: null);
    await h.type('song');
    expect(find.text('Song 1'), findsOneWidget);
    expect(runner.calls, isEmpty);

    await _open(h, 'Thư viện');
    expect(find.text('Tìm ở đâu'), findsOneWidget);
    expect(
      find.text('Tất cả'),
      findsOneWidget,
      reason: 'only the library chip',
    );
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
    final (h, _) = await pumpSourceSearch(tester, width: 360, place: null);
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
