import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/state/source/source_group_provider.dart';
import 'package:hilody/src/online/ui/results/ask_row.dart';
import 'package:hilody/src/online/ui/results/search_place_button.dart';
import 'package:hilody_source_api/testing.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/cloud_account_search_support.dart';
import '../../support/icon_button_finders.dart';
import '../settings/ai/ai_skills_host.dart' show loadAppFont;
import 'search_source_support.dart';
import 'search_test_support.dart';

Future<void> _open(SearchHost h, String place) async {
  await h.tester.tap(byIconButton('Nơi tìm: $place'));
  await h.tester.pumpAndSettle();
}

Finder _row(String name) => find.widgetWithText(SelectionRow, name);

/// YouTube in a group of its own, called "Nhóm".
final _group = sourceGroupProvider.overrideWithValue((
  label: (_) => 'Nhóm',
  installs: {youtube: '@nhom'},
));

bool _selected(WidgetTester tester, String chip) =>
    tester.widget<KChip>(find.widgetWithText(KChip, chip)).selected;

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
    expect(runner.callsOf(youtube, 'music.search'), 1);
    expect(runner.callsOf(audius, 'music.search'), 1);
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
    expect(runner.callsOf(audius, 'music.search'), 1);
    expect(runner.calls, hasLength(1));
    expect(find.text('Shivers 0'), findsOneWidget);

    await _open(h, 'Audius');
    await tester.tap(_row('YouTube'));
    await tester.pumpAndSettle();
    expect(runner.callsOf(youtube, 'music.search'), 1);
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

  testWidgets('with Pro the sheet lists cloud accounts, marks pins and '
      'filters both kinds without accents', (tester) async {
    final settings = await storedPlace('all');
    await settings.write('online.sources', {
      'used': <String, int>{},
      'pins': [audius, 'cloud:subsonic'],
    });
    final (h, runner) = await pumpSourceSearch(
      tester,
      settings: settings,
      overrides: [
        cloudSearchUnlockedOverride(ValueNotifier(true)),
        ...cloudSearchOverrides(
          withRegistry: false,
          accounts: () => Stream.value([
            cloudAccount('Ổ mạng', 'webdav'),
            cloudAccount('Nhà tôi'),
          ]),
          adapter: (_) => FakeCloudBrowse(),
        ),
      ],
    );
    await h.type('song');
    await _open(h, 'Tất cả');
    expect(find.text('Thư viện, nguồn nhạc và đám mây'), findsOneWidget);
    double top(String name) => tester.getTopLeft(_row(name)).dy;
    Finder pinned(String name) => find.descendant(
      of: _row(name),
      matching: find.byIcon(KIcons.pinFilled),
    );
    expect(pinned('Audius'), findsOneWidget);
    expect(pinned('YouTube'), findsNothing);
    // YouTube is tried first; the pin still puts Audius on top.
    expect(top('Audius'), lessThan(top('YouTube')));
    expect(_row('Nhà tôi'), findsNothing);
    await tester.tap(find.widgetWithText(KChip, 'Đám mây'));
    await tester.pumpAndSettle();
    expect(_row('YouTube'), findsNothing);
    expect(pinned('Nhà tôi'), findsOneWidget);
    expect(top('Nhà tôi'), lessThan(top('Ổ mạng')));
    expect(
      find.descendant(of: _row('Nhà tôi'), matching: find.text('Subsonic')),
      findsOneWidget,
    );

    final filter = find.descendant(
      of: find.byType(KFilterField),
      matching: find.byType(TextField),
    );
    await tester.enterText(filter, 'nha toi');
    await tester.pumpAndSettle();
    expect(find.text('Kết quả'), findsOneWidget);
    expect(find.widgetWithText(KChip, 'Đám mây'), findsNothing);
    expect(_row('Nhà tôi'), findsOneWidget);
    expect(_row('Audius'), findsNothing);
    expect(_row('Tất cả'), findsOneWidget);
    expect(_row('Thư viện'), findsOneWidget);
    // The kind on its second line counts too.
    await tester.enterText(filter, 'sub');
    await tester.pumpAndSettle();
    expect(_row('Nhà tôi'), findsOneWidget);
    expect(_row('Audius'), findsNothing);
    await tester.enterText(filter, 'aud');
    await tester.pumpAndSettle();
    expect(_row('Audius'), findsOneWidget);
    await tester.enterText(filter, 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('Không có nguồn nào khớp “zzz”.'), findsOneWidget);
    expect(_row('Thư viện'), findsOneWidget);
    expect(runner.calls, isEmpty);
    await h.end();
  });

  testWidgets('without Pro the sheet has no field, no buttons and no cloud', (
    tester,
  ) async {
    final (h, _) = await pumpSourceSearch(
      tester,
      place: null,
      overrides: [
        cloudSearchUnlockedOverride(ValueNotifier(false)),
        ...cloudSearchOverrides(
          withRegistry: false,
          accounts: () => Stream.value([cloudAccount('Nhà tôi')]),
          adapter: (_) => FakeCloudBrowse(),
        ),
      ],
    );
    await _open(h, 'Tất cả');
    expect(find.text('Thư viện và 2 nguồn nhạc'), findsOneWidget);
    // The heading, and the line of YouTube, which names no site.
    expect(find.text('Nguồn nhạc'), findsNWidgets(2));
    expect(find.widgetWithText(KChip, 'Đám mây'), findsNothing);
    expect(find.byType(KFilterField), findsNothing);
    expect(_row('Nhà tôi'), findsNothing);
    await h.end();
  });

  testWidgets('with Pro and no cloud account the sheet has the sources and the '
      'field, no buttons', (tester) async {
    final (h, _) = await pumpSourceSearch(
      tester,
      place: null,
      overrides: [
        cloudSearchUnlockedOverride(ValueNotifier(true)),
        ...cloudSearchOverrides(
          withRegistry: false,
          accounts: () => Stream.value(const []),
          adapter: (_) => FakeCloudBrowse(),
        ),
      ],
    );
    await _open(h, 'Tất cả');
    // The heading, and the line of YouTube, which names no site.
    expect(find.text('Nguồn nhạc'), findsNWidgets(2));
    expect(find.widgetWithText(KChip, 'Đám mây'), findsNothing);
    expect(_row('YouTube'), findsOneWidget);
    expect(find.byType(KFilterField), findsOneWidget);
    await h.end();
  });

  for (final width in [400.0, 1400.0]) {
    testWidgets('a group has its chip, without Pro or cloud too, and opens '
        'on the chosen place, at $width', (tester) async {
      final (h, _) = await pumpSourceSearch(
        tester,
        width: width,
        place: 'plugin:$youtube',
        overrides: [_group],
      );
      await _open(h, 'YouTube');
      expect(_selected(tester, 'Nhóm'), isTrue);
      expect(find.widgetWithText(KChip, 'Đám mây'), findsNothing);
      expect(_row('YouTube'), findsOneWidget);
      expect(_row('Audius'), findsNothing);
      await tester.tap(find.widgetWithText(KChip, 'Nguồn nhạc'));
      await tester.pumpAndSettle();
      expect(_row('Audius'), findsOneWidget);
      expect(_row('YouTube'), findsNothing);
      // The last source of the group is gone: no buttons left.
      await tester.tap(find.widgetWithText(KChip, 'Nhóm'));
      h.container.read(testPlaying.notifier).set(const {audius: 'Audius'});
      await tester.pumpAndSettle();
      expect(find.widgetWithText(KChip, 'Nhóm'), findsNothing);
      expect(find.widgetWithText(KChip, 'Nguồn nhạc'), findsNothing);
      expect(_row('Audius'), findsOneWidget);
      await h.end();
    });
  }

  for (final grouped in [false, true]) {
    testWidgets(
      'a source says where what is typed goes, in a group: $grouped',
      (tester) async {
        final (h, _) = await pumpSourceSearch(
          tester,
          place: 'plugin:$youtube',
          overrides: [if (grouped) _group],
        );
        await _open(h, 'YouTube');
        String line(String name) => tester
            .widgetList<Text>(
              find.descendant(of: _row(name), matching: find.byType(Text)),
            )
            .last
            .data!;
        // It names no site.
        expect(line('YouTube'), grouped ? '@nhom' : 'Nguồn nhạc');
        if (grouped) {
          await tester.tap(find.widgetWithText(KChip, 'Nguồn nhạc'));
          await tester.pumpAndSettle();
        }
        expect(line('Audius'), 'audius.co');
        await h.end();
      },
    );
  }

  testWidgets('a chosen cloud account still opens "Đám mây" beside a group', (
    tester,
  ) async {
    final account = cloudAccount('Nhà tôi');
    final (h, _) = await pumpSourceSearch(
      tester,
      place: 'cloud:${account.uid}',
      overrides: [
        _group,
        cloudSearchUnlockedOverride(ValueNotifier(true)),
        ...cloudSearchOverrides(
          withRegistry: false,
          accounts: () => Stream.value([account]),
          adapter: (_) => FakeCloudBrowse(),
        ),
      ],
    );
    await _open(h, 'Nhà tôi');
    expect(_selected(tester, 'Đám mây'), isTrue);
    expect(_row('YouTube'), findsNothing);
    await h.end();
  });

  testWidgets('filtering by name lists the group and the rest together; three '
      'chips fit 360 at 200 % text', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final (h, _) = await pumpSourceSearch(
      tester,
      width: 360,
      place: null,
      overrides: [
        _group,
        cloudSearchUnlockedOverride(ValueNotifier(true)),
        ...cloudSearchOverrides(
          withRegistry: false,
          accounts: () => Stream.value([cloudAccount('Nhà tôi')]),
          adapter: (_) => FakeCloudBrowse(),
        ),
      ],
    );
    await _open(h, 'Tất cả');
    for (final chip in ['Nguồn nhạc', 'Đám mây', 'Nhóm']) {
      expect(find.widgetWithText(KChip, chip), findsOneWidget);
    }
    expect(_selected(tester, 'Nguồn nhạc'), isTrue);
    expect(tester.takeException(), isNull);
    await tester.enterText(
      find.descendant(
        of: find.byType(KFilterField),
        matching: find.byType(TextField),
      ),
      'u',
    );
    await tester.pumpAndSettle();
    expect(_row('YouTube'), findsOneWidget);
    expect(_row('Audius'), findsOneWidget);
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
