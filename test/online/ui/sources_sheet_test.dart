import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/online/state/source/online_source_prefs_provider.dart';
import 'package:hilody/src/online/state/source/source_group_provider.dart';
import 'package:hilody/src/online/ui/sheet/online_sources_sheet.dart';
import 'package:hilody/src/online/ui/states/online_plugin_links.dart';
import 'package:hilody/src/plugins/domain/search/store_search.dart';
import 'package:hilody/src/online/ui/sheet/sources_sheet_empty.dart';
import 'package:hilody/src/online/ui/sheet/sources_sheet_header.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../support/icon_button_finders.dart';
import '../../support/hilody_ui_finders.dart';
import '../../screens/settings/ai/ai_skills_host.dart' show loadAppFont;
import 'sources_sheet_support.dart';

import 'package:hilody/src/online/ui/sheet/source_row.dart';

const freeLine = 'Bản Free dùng 2 nguồn nhạc. Pro không giới hạn.';

const audius = TestSource('id-audius', 'Audius');
const youtube = TestSource('id-youtube', 'YouTube');
const soundcloud = TestSource('id-soundcloud', 'SoundCloud');
const jamendo = TestSource('id-jamendo', 'Jamendo');

class _LateGroup extends Notifier<SourceGroup?> {
  @override
  SourceGroup? build() => null;

  void set(SourceGroup group) => state = group;
}

final _lateGroup = NotifierProvider<_LateGroup, SourceGroup?>(_LateGroup.new);

/// A prefs value: [used] ms by id, [pins] in order.
Map<String, Object?> prefs({
  Map<String, int> used = const {},
  List<String> pins = const [],
}) => {
  'online.sources': {'used': used, 'pins': pins},
};

int daysAgo(int n) =>
    sheetNow.subtract(Duration(days: n)).millisecondsSinceEpoch;

/// YouTube in a group of its own, called "Nhóm".
final _group = sourceGroupProvider.overrideWithValue((
  label: (_) => 'Nhóm',
  installs: {youtube.id: null},
));

List<String> _chips(WidgetTester tester) => [
  for (final c in tester.widgetList<KChip>(find.byType(KChip)))
    '${(c.label as Text).data}${c.selected ? ' *' : ''}',
];

String _title(WidgetTester tester) => tester
    .widget<RichText>(
      find
          .descendant(
            of: find.byType(SourcesSheetHeader),
            matching: find.byType(RichText),
          )
          .first,
    )
    .text
    .toPlainText();

class _RefusingPrefs extends OnlineSourcePrefsNotifier {
  @override
  bool pick({String? from, required String to, required DateTime now}) => false;
}

bool get _isBerlin =>
    DateTime(2026, 1, 1).timeZoneOffset == const Duration(hours: 1) &&
    DateTime(2026, 7, 1).timeZoneOffset == const Duration(hours: 2);

void main() {
  for (final width in [400.0, 1400.0]) {
    testWidgets('plain close button at $width', (tester) async {
      final env = await pumpSheet(
        tester,
        sources: [audius],
        preferred: audius.id,
        width: width,
      );
      await env.open(tester);
      final close = find.ancestor(
        of: find.byIcon(KIcons.close),
        matching: find.byType(KIconButton),
      );
      final button = tester.widget<KIconButton>(close);
      expect(button.shape, KIconButtonShape.standard);
      expect(button.autofocus, isFalse);
      await tester.tap(close);
      await tester.pumpAndSettle();
      expect(find.byType(SourcesSheetHeader), findsNothing);
    });
  }
  testWidgets('a tap that lands while Back closes the sheet pops nothing '
      'else', (tester) async {
    final env = await pumpSheet(
      tester,
      sources: [audius, youtube],
      preferred: audius.id,
    );
    await env.open(tester);
    final row = tester.widget<SourceRow>(
      find.widgetWithText(SourceRow, 'YouTube'),
    );
    await tester.binding.handlePopRoute();
    await tester.pump();
    row.onPick();
    row.onSettings();
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('open sheet'), findsOneWidget);
    expect(env.location, '/');
    expect(env.results, [SourcesSheetResult.closed]);
    expect(env.current, audius.id);
  });

  final brokenTitle = lookupAppLocalizations(const Locale('vi'))
      .pluginsPageBrokenTitle;

  group('states', () {
    testWidgets('a view-only source says so and takes no Free slot', (
      tester,
    ) async {
      const charts = TestSource(
        'id-charts',
        'Charts',
        scripts: ['music.search'],
      );
      final env = await pumpSheet(
        tester,
        sources: [charts, audius, youtube],
        preferred: audius.id,
      );
      await env.open(tester);
      expect(find.textContaining('Chỉ xem · '), findsOneWidget);
      expect(find.text('Pro'), findsNothing);
      expect(
        find.text(
          'Bản Free dùng 2 nguồn nhạc, không tính nguồn chỉ xem. '
          'Pro không giới hạn.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('the view-only source in use keeps the state first', (
      tester,
    ) async {
      const charts = TestSource(
        'id-charts',
        'Charts',
        scripts: ['music.search'],
      );
      final env = await pumpSheet(
        tester,
        sources: [charts],
        preferred: charts.id,
      );
      await env.open(tester);
      expect(find.text('Đang dùng · chỉ xem'), findsOneWidget);
    });

    testWidgets('view only leads when it was used before', (tester) async {
      const charts = TestSource(
        'id-charts',
        'Charts',
        scripts: ['music.search'],
      );
      final env = await pumpSheet(
        tester,
        sources: [audius, charts],
        preferred: audius.id,
        store: {
          'online.sources': {
            'used': {charts.id: sheetNow.millisecondsSinceEpoch},
            'pins': <String>[],
          },
        },
      );
      await env.open(tester);
      expect(find.text('Chỉ xem · Dùng hôm nay'), findsOneWidget);
    });

    testWidgets('a row shows the site of its plugin, a problem hides it', (
      tester,
    ) async {
      const page = 'https://www.example.com/music';
      const inUse = TestSource('id-a', 'A', webPage: page);
      const used = TestSource('id-b', 'B', webPage: 'https://m.b.com/');
      const fresh = TestSource('id-c', 'C', webPage: 'https://music.c.com/');
      const viewOnly = TestSource(
        'id-e',
        'E',
        scripts: ['music.search'],
        webPage: 'https://e.com/',
      );
      const broken = TestSource(
        'id-f',
        'F',
        missingField: 'Cookie',
        webPage: 'https://f.com/',
      );
      final env = await pumpSheet(
        tester,
        sources: [inUse, used, fresh, viewOnly, broken],
        preferred: inUse.id,
        unlocked: true,
        store: prefs(used: {used.id: daysAgo(1)}),
      );
      await env.open(tester);
      expect(find.text('Đang dùng · example.com'), findsOneWidget);
      expect(find.text('b.com · Dùng hôm qua'), findsOneWidget);
      expect(find.text('music.c.com'), findsOneWidget);
      expect(find.text('Chỉ xem · e.com'), findsOneWidget);
      expect(find.textContaining('f.com'), findsNothing);
    });

    testWidgets('a view-only source in use and a locked one show the site', (
      tester,
    ) async {
      const viewOnly = TestSource(
        'id-e',
        'E',
        scripts: ['music.search'],
        webPage: 'https://e.com/',
      );
      const locked = TestSource('id-l', 'L', webPage: 'https://l.com/');
      final env = await pumpSheet(
        tester,
        sources: [viewOnly, audius, youtube, locked],
        preferred: viewOnly.id,
        store: prefs(used: {audius.id: daysAgo(1), youtube.id: daysAgo(1)}),
      );
      await env.open(tester);
      expect(find.text('Đang dùng · chỉ xem · e.com'), findsOneWidget);
      expect(
        find.descendant(
          of: find.widgetWithText(SourceRow, 'L'),
          matching: find.text('Pro'),
        ),
        findsOneWidget,
      );
      expect(find.text('l.com'), findsOneWidget);
    });

    testWidgets('Free with one source: in use, footer, no pin, N = 1', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final env = await pumpSheet(
        tester,
        sources: [audius],
        preferred: audius.id,
      );
      await env.open(tester);
      expect(bySemanticsSelected('Audius'), findsOneWidget);
      expect(find.text('Đang dùng'), findsOneWidget);
      expect(find.text(freeLine), findsOneWidget);
      expect(byIconButton('Ghim lên đầu'), findsNothing);
      expect(find.textContaining('· 1'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('Pro with four sources: current, pinned, rest; pin reorders', (
      tester,
    ) async {
      final env = await pumpSheet(
        tester,
        sources: [audius, youtube, soundcloud, jamendo],
        unlocked: true,
        preferred: audius.id,
        store: prefs(used: {youtube.id: daysAgo(1)}, pins: [soundcloud.id]),
      );
      await env.open(tester);
      const names = ['Audius', 'YouTube', 'SoundCloud', 'Jamendo'];
      expect(rowOrder(tester, names), [
        'Audius',
        'SoundCloud',
        'YouTube',
        'Jamendo',
      ]);
      expect(find.text(freeLine), findsNothing);
      expect(find.text('Dùng hôm qua'), findsOneWidget);
      expect(byIconButton('Bỏ ghim'), findsOneWidget);

      await tester.tap(byIconButton('Ghim lên đầu').at(1));
      await tester.pumpAndSettle();
      // YouTube was used and is now pinned too: it leads the pinned group.
      expect(rowOrder(tester, names), [
        'Audius',
        'YouTube',
        'SoundCloud',
        'Jamendo',
      ]);
      expect(byIconButton('Bỏ ghim'), findsNWidgets(2));
      expect(find.byType(SourcesSheetHeader), findsOneWidget);
      expect(env.results, isEmpty);
    });

    testWidgets(
      'lapsed Pro: other sources locked, tap shows a toast inside the sheet',
      (tester) async {
        final env = await pumpSheet(
          tester,
          sources: [audius, youtube, soundcloud, jamendo],
          preferred: youtube.id,
        );
        await env.open(tester);
        expect(find.text('Pro'), findsNWidgets(2));
        expect(byIconButton('Ghim lên đầu'), findsNothing);
        expect(find.text(freeLine), findsOneWidget);

        await tester.tap(find.text('SoundCloud'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text(freeLine), findsNWidgets(2));
        final snack = find.byType(SnackBar);
        final host = find.ancestor(of: snack, matching: find.byType(Scaffold));
        expect(
          find.descendant(of: host, matching: find.byType(SourcesSheetHeader)),
          findsWidgets,
        );
        expect(env.results, isEmpty);
        expect(env.current, youtube.id);
      },
    );

    testWidgets('the settings button of a locked row opens its plugin page', (
      tester,
    ) async {
      final env = await pumpSheet(
        tester,
        sources: [audius, youtube, soundcloud],
        preferred: youtube.id,
      );
      await env.open(tester);
      // Holders are YouTube (recent) and Audius (oldest): SoundCloud is locked.
      expect(find.text('Pro'), findsOneWidget);
      expect(
        find.descendant(
          of: find.ancestor(
            of: find.text('SoundCloud'),
            matching: find.byType(SelectionRow),
          ),
          matching: find.text('Pro'),
        ),
        findsOneWidget,
      );
      await tester.tap(byIconButton('Cài đặt SoundCloud'));
      await tester.pumpAndSettle();
      expect(
        env.locationWithQuery,
        '/settings/plugins/p/id-soundcloud?section=config',
      );
      expect(env.results, [SourcesSheetResult.navigated]);
    });

    testWidgets('a source that needs setting up says which field', (
      tester,
    ) async {
      final env = await pumpSheet(
        tester,
        sources: [
          audius,
          const TestSource('id-zing', 'ZingMP3', missingField: 'Cookie phiên'),
        ],
        unlocked: true,
        preferred: audius.id,
      );
      await env.open(tester);
      expect(find.text('Cần cấu hình: Cookie phiên'), findsOneWidget);
    });

    testWidgets('a locked source shows no setup error', (tester) async {
      final env = await pumpSheet(
        tester,
        sources: [
          audius,
          youtube,
          const TestSource('id-zing', 'ZingMP3', missingField: 'Cookie phiên'),
        ],
        preferred: audius.id,
      );
      await env.open(tester);
      expect(find.text('Cần cấu hình: Cookie phiên'), findsNothing);
    });

    testWidgets('empty: sentence and a button that opens the store', (
      tester,
    ) async {
      final env = await pumpSheet(tester, sources: const []);
      await env.open(tester);
      expect(find.text('Chưa có nguồn nhạc nào.'), findsOneWidget);
      expect(find.text(freeLine), findsNothing);
      expect(find.textContaining('· 0'), findsOneWidget);
      await tester.tap(find.text('Thêm nguồn nhạc'));
      await tester.pumpAndSettle();
      expect(env.location, '/settings/plugins');
      expect(env.results, [SourcesSheetResult.navigated]);
    });

    testWidgets(
      'cloud chip: Subsonic and WebDAV tappable, three Pro rows dim',
      (tester) async {
        final env = await pumpSheet(
          tester,
          sources: [audius],
          preferred: audius.id,
        );
        await env.open(tester);
        await tester.tap(find.text('Đám mây'));
        await tester.pumpAndSettle();
        expect(
          rowOrder(tester, [
            'Subsonic / Navidrome',
            'WebDAV',
            'Google Drive',
            'Dropbox',
            'OneDrive',
          ]),
          [
            'Subsonic / Navidrome',
            'WebDAV',
            'Google Drive',
            'Dropbox',
            'OneDrive',
          ],
        );
        expect(find.text('Pro'), findsNWidgets(3));
        expect(find.text('Navidrome, Gonic, Airsonic…'), findsOneWidget);
        expect(find.text('Nextcloud, Synology, rclone…'), findsOneWidget);
        expect(find.textContaining('· 5'), findsOneWidget);
        expect(find.text(freeLine), findsNothing);
        await tester.tap(find.text('Dropbox'));
        await tester.pumpAndSettle();
        expect(env.results, isEmpty);
        expect(find.byType(SnackBar), findsNothing);

        await env.setUnlocked(tester, true);
        expect(find.text('Pro'), findsNothing);
      },
    );
  });

  testWidgets('chips: the chosen one is tinted, no outline on either', (
    tester,
  ) async {
    final env = await pumpSheet(
      tester,
      sources: [audius],
      preferred: audius.id,
    );
    await env.open(tester);
    final chips = tester.widgetList<KChip>(find.byType(KChip)).toList();
    expect(chips.map((c) => c.selected), [true, false]);
    expect(chips.any((c) => c.outlined), isFalse);
  });

  group('filter', () {
    final many = [
      audius,
      youtube,
      soundcloud,
      jamendo,
      const TestSource('id-nhac', 'Nhạc Của Tui'),
      const TestSource('id-radio', 'Radio Browser'),
    ];

    testWidgets(
      'shown from six sources, folds diacritics, says when nothing matches',
      (tester) async {
        final env = await pumpSheet(
          tester,
          sources: many,
          unlocked: true,
          preferred: audius.id,
        );
        await env.open(tester);
        expect(find.byType(KFilterField), findsOneWidget);
        await tester.enterText(find.byType(TextField), 'nhac');
        await tester.pumpAndSettle();
        expect(find.text('Nhạc Của Tui'), findsOneWidget);
        expect(find.text('Audius'), findsNothing);
        await tester.enterText(find.byType(TextField), 'zzz');
        await tester.pumpAndSettle();
        expect(find.text('Không có nguồn nào khớp “zzz”.'), findsOneWidget);
        expect(find.text(freeLine), findsNothing);
        await tester.tap(find.text('Đám mây'));
        await tester.pumpAndSettle();
        expect(find.text('Không có mục nào khớp “zzz”.'), findsOneWidget);
      },
    );

    testWidgets('at the foot, above the system bar and the keyboard', (
      tester,
    ) async {
      final env = await pumpSheet(
        tester,
        sources: many,
        unlocked: true,
        preferred: audius.id,
      );
      tester.view.padding = const FakeViewPadding(bottom: 48);
      tester.view.viewPadding = const FakeViewPadding(bottom: 48);
      await env.open(tester);
      final field = find.byType(KFilterField);
      expect(
        tester.getRect(field).top,
        greaterThan(tester.getRect(find.text('Radio Browser')).bottom),
      );
      expect(tester.getRect(field).bottom, 800 - 48 - KSpace.x4);

      // Android drops the padding under an open keyboard.
      tester.view.padding = FakeViewPadding.zero;
      tester.view.viewInsets = const FakeViewPadding(bottom: 320);
      await tester.pumpAndSettle();
      expect(tester.getRect(field).bottom, 800 - 320 - KSpace.x4);
    });

    for (final scale in [1.0, 2.0]) {
      testWidgets('a low window with the keyboard up keeps the field and a '
          'row, text $scale', (tester) async {
        final env = await pumpSheet(
          tester,
          sources: many,
          unlocked: true,
          preferred: audius.id,
          width: 800,
          height: 360,
          textScale: scale,
        );
        await env.open(tester);
        await tester.showKeyboard(find.byType(TextField));
        tester.view.viewInsets = const FakeViewPadding(bottom: 160);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final field = tester.getRect(find.byType(KFilterField));
        expect(field.bottom, lessThanOrEqualTo(200));
        // The list keeps room, and the field keeps the focus.
        final list = find
            .ancestor(
              of: find.text('Audius'),
              matching: find.byType(SingleChildScrollView),
            )
            .first;
        expect(tester.getSize(list).height, greaterThanOrEqualTo(48));
        expect(tester.testTextInput.hasAnyClients, isTrue);
      });
    }

    testWidgets('absent under six sources', (tester) async {
      final env = await pumpSheet(
        tester,
        sources: many.take(5).toList(),
        unlocked: true,
        preferred: audius.id,
      );
      await env.open(tester);
      expect(find.byType(KFilterField), findsNothing);
    });

    testWidgets(
      'filter field stays visible while populated even when rows drop below six',
      (tester) async {
        final env = await pumpSheet(
          tester,
          sources: many,
          unlocked: true,
          preferred: audius.id,
        );
        await env.open(tester);
        expect(find.byType(KFilterField), findsOneWidget);
        await tester.enterText(find.byType(TextField), 'zzz');
        await tester.pumpAndSettle();
        expect(find.text('Không có nguồn nào khớp “zzz”.'), findsOneWidget);

        // Live removal drops the source count below six while the query is set.
        await env.setSources(tester, many.take(5).toList());
        await tester.pumpAndSettle();
        expect(find.byType(KFilterField), findsOneWidget);
        expect(find.text('Không có nguồn nào khớp “zzz”.'), findsOneWidget);

        // Clearing the query removes the filter and hides the field again.
        await tester.enterText(find.byType(TextField), '');
        await tester.pumpAndSettle();
        expect(find.byType(KFilterField), findsNothing);
        expect(find.text('Audius'), findsOneWidget);
      },
    );
  });

  group('taps', () {
    testWidgets('an unlocked row becomes current and closes the sheet', (
      tester,
    ) async {
      final env = await pumpSheet(
        tester,
        sources: [audius, youtube],
        unlocked: true,
        preferred: audius.id,
      );
      await env.open(tester);
      await tester.tap(find.text('YouTube'));
      await tester.pumpAndSettle();
      expect(env.current, youtube.id);
      expect(env.results, [SourcesSheetResult.closed]);
      expect(find.byType(SourcesSheetHeader), findsNothing);
      expect((prefsOf(env)! as Map)['used'], {
        audius.id: sheetNow.millisecondsSinceEpoch,
        youtube.id: sheetNow.millisecondsSinceEpoch,
      });
    });

    testWidgets('a double tap picks once and pops once', (tester) async {
      final env = await pumpSheet(
        tester,
        sources: [audius, youtube],
        unlocked: true,
        preferred: audius.id,
      );
      await env.open(tester);
      await tester.tap(find.text('YouTube'));
      await tester.tap(find.text('YouTube'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(env.results, [SourcesSheetResult.closed]);
      expect(find.text('open sheet'), findsOneWidget);
    });

    testWidgets('the current row only closes', (tester) async {
      final env = await pumpSheet(
        tester,
        sources: [audius, youtube],
        unlocked: true,
        preferred: audius.id,
      );
      await env.open(tester);
      await tester.tap(find.text('Audius'));
      await tester.pumpAndSettle();
      expect(env.results, [SourcesSheetResult.closed]);
      expect(env.current, audius.id);
      expect((prefsOf(env)! as Map)['used'], isEmpty);
    });

    testWidgets('a refused pick keeps the sheet open and the source', (
      tester,
    ) async {
      final env = await pumpSheet(
        tester,
        sources: [audius, youtube],
        unlocked: true,
        preferred: audius.id,
        overrides: [onlineSourcePrefsProvider.overrideWith(_RefusingPrefs.new)],
      );
      await env.open(tester);
      await tester.tap(find.text('YouTube'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(SnackBar), findsOneWidget);
      expect(env.results, isEmpty);
      expect(env.current, audius.id);
      expect(find.byType(SourcesSheetHeader), findsOneWidget);
    });

    testWidgets(
      'the plugin store button closes the sheet and opens the store',
      (tester) async {
        final env = await pumpSheet(
          tester,
          sources: [audius],
          preferred: audius.id,
        );
        await env.open(tester);
        await tester.tap(byIconButton('Mở kho plugin'));
        await tester.pumpAndSettle();
        expect(env.location, '/settings/plugins');
        expect(env.results, [SourcesSheetResult.navigated]);
      },
    );

    testWidgets('the close button closes', (tester) async {
      final env = await pumpSheet(
        tester,
        sources: [audius],
        preferred: audius.id,
      );
      await env.open(tester);
      await tester.tap(byIconButton('Đóng'));
      await tester.pumpAndSettle();
      expect(env.results, [SourcesSheetResult.closed]);
    });

    testWidgets(
      'a broken package is listed with an error line and can be picked',
      (tester) async {
        final env = await pumpSheet(
          tester,
          sources: [
            audius,
            const TestSource('id-bad', 'Old Plugin', broken: true),
          ],
          unlocked: true,
          preferred: audius.id,
        );
        await env.open(tester);
        expect(find.text(brokenTitle), findsOneWidget);
        await tester.tap(find.text('Old Plugin'));
        await tester.pumpAndSettle();
        expect(env.current, 'id-bad');
      },
    );
  });

  group('live changes', () {
    testWidgets('a removed install disappears and N follows', (tester) async {
      final env = await pumpSheet(
        tester,
        sources: [audius, youtube, soundcloud],
        unlocked: true,
        preferred: audius.id,
      );
      await env.open(tester);
      expect(find.textContaining('· 3'), findsOneWidget);
      await env.setSources(tester, [audius, soundcloud]);
      expect(find.text('YouTube'), findsNothing);
      expect(find.textContaining('· 2'), findsOneWidget);
    });

    testWidgets('a license change locks and unlocks rows', (tester) async {
      final env = await pumpSheet(
        tester,
        sources: [audius, youtube, soundcloud],
        unlocked: true,
        preferred: audius.id,
      );
      await env.open(tester);
      expect(find.text('Pro'), findsNothing);
      expect(byIconButton('Ghim lên đầu'), findsNWidgets(3));
      await env.setUnlocked(tester, false);
      expect(find.text('Pro'), findsOneWidget);
      expect(byIconButton('Ghim lên đầu'), findsNothing);
      expect(find.text(freeLine), findsOneWidget);
      await env.setUnlocked(tester, true);
      expect(find.text('Pro'), findsNothing);
    });
  });

  group('layout', () {
    final fifty = [
      for (var i = 0; i < 50; i++) TestSource('id-$i', 'Source $i'),
    ];

    testWidgets('fifty rows scroll to the last one', (tester) async {
      final env = await pumpSheet(
        tester,
        sources: fifty,
        unlocked: true,
        preferred: 'id-0',
      );
      await env.open(tester);
      await tester.scrollUntilVisible(
        find.text('Source 49'),
        300,
        scrollable: find
            .ancestor(
              of: find.text('Source 0'),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(find.text('Source 49'), findsOneWidget);
      // The last row ends above the field, not under it.
      await tester.drag(find.text('Source 49'), const Offset(0, -600));
      await tester.pumpAndSettle();
      expect(
        tester.getRect(find.text('Source 49')).bottom,
        lessThan(tester.getRect(find.byType(KFilterField)).top),
      );
      expect(tester.takeException(), isNull);
    });

    for (final dark in [false, true]) {
      testWidgets(
        'a long name at 200 % text does not overflow (${dark ? 'dark' : 'light'}, reduced motion)',
        (tester) async {
          final env = await pumpSheet(
            tester,
            sources: [
              audius,
              const TestSource(
                'id-long',
                'Nhạc Của Tui — Tuyển tập nhạc trẻ Việt Nam hay nhất mọi thời đại',
                missingField: 'Cookie phiên đăng nhập của tài khoản',
              ),
            ],
            unlocked: true,
            preferred: audius.id,
            textScale: 2,
            brightness: dark ? Brightness.dark : Brightness.light,
            disableAnimations: true,
          );
          await env.open(tester);
          expect(tester.takeException(), isNull);
          await tester.tap(find.text('Đám mây'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.text('Subsonic / Navidrome'), findsOneWidget);
          expect(find.text('OneDrive'), findsOneWidget);
        },
      );
    }
  });

  test('used yesterday is one day, also across a clock change', () {
    final l10n = lookupAppLocalizations(const Locale('vi'));
    expect(
      usedLine(l10n, DateTime(2026, 3, 29, 12), DateTime(2026, 3, 30, 12)),
      l10n.onlineSourcesUsedYesterday,
    );
  }, skip: _isBerlin ? false : 'needs TZ=Europe/Berlin');

  testWidgets('the store location is one the store reads as streaming', (
    tester,
  ) async {
    final kind = Uri.parse(onlineStreamingStoreLocation)
        .queryParameters['kind'];
    expect(storeSearchForKind(kind), '#streaming ');
    expect(Uri.parse(onlineStreamingStoreLocation).path, '/settings/plugins');
  });

  testWidgets('a list that is not loaded shows no count and no rows', (
    tester,
  ) async {
    final env = await pumpSheet(
      tester,
      sources: [audius],
      preferred: audius.id,
      loading: true,
    );
    await env.open(tester);
    expect(find.byType(SourcesSheetHeader), findsOneWidget);
    expect(find.textContaining('·'), findsNothing);
    expect(find.text('Audius'), findsNothing);
    expect(find.text(freeLine), findsNothing);
  });

  testWidgets(
    'Esc in the filter field clears the text, a second Esc closes the sheet',
    (tester) async {
      final env = await pumpSheet(
        tester,
        sources: [for (var i = 0; i < 6; i++) TestSource('id-$i', 'Source $i')],
        unlocked: true,
        preferred: 'id-0',
      );
      await env.open(tester);
      await tester.enterText(find.byType(TextField), 'so');
      await tester.pump();
      // First Esc clears the typed text; the sheet stays.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump(const Duration(milliseconds: 500));
      expect(env.results, isEmpty);
      expect(find.text('so'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      expect(env.results, [SourcesSheetResult.closed]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('the Free footer is hidden while the filter matches nothing', (
    tester,
  ) async {
    final env = await pumpSheet(
      tester,
      sources: [for (var i = 0; i < 6; i++) TestSource('id-$i', 'Source $i')],
      preferred: 'id-0',
    );
    await env.open(tester);
    expect(find.text(freeLine), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pump();
    expect(find.text('Source 0'), findsNothing);
    expect(find.text(freeLine), findsNothing);
  });

  testWidgets('Esc closes the sheet', (tester) async {
    final env = await pumpSheet(
      tester,
      sources: [audius],
      preferred: audius.id,
    );
    await env.open(tester);
    await key(tester, LogicalKeyboardKey.escape);
    expect(env.results, [SourcesSheetResult.closed]);
  });

  group('source group', () {
    String count(int n) {
      final l10n = lookupAppLocalizations(const Locale('vi'));
      return '${l10n.onlineSourcesTitle} ${l10n.onlineSourcesCount(n)}';
    }

    testWidgets('a row of the group shows the address the group gives', (
      tester,
    ) async {
      const own = TestSource('id-own', 'Own', webPage: 'https://own.com/');
      final env = await pumpSheet(
        tester,
        sources: [own],
        preferred: own.id,
        overrides: [
          sourceGroupProvider.overrideWithValue((
            label: (_) => 'Nhóm',
            installs: {own.id: 'nas.local'},
          )),
        ],
      );
      await env.open(tester);
      expect(find.text('Đang dùng · nas.local'), findsOneWidget);
    });

    testWidgets('no source of the group listed: two chips, as before', (
      tester,
    ) async {
      final env = await pumpSheet(
        tester,
        sources: [audius],
        preferred: audius.id,
        overrides: [_group],
      );
      await env.open(tester);
      expect(_chips(tester), ['Nguồn nhạc *', 'Đám mây']);
      expect(_title(tester), count(1));
    });

    for (final width in [400.0, 1400.0]) {
      testWidgets('its sources leave "Nguồn nhạc" for their own chip, each '
          'counted apart, at $width', (tester) async {
        final env = await pumpSheet(
          tester,
          sources: [audius, youtube, jamendo],
          preferred: audius.id,
          unlocked: true,
          width: width,
          overrides: [_group],
        );
        await env.open(tester);
        expect(_chips(tester), ['Nguồn nhạc *', 'Đám mây', 'Nhóm']);
        expect(find.text('YouTube'), findsNothing);
        expect(find.text('Audius'), findsOneWidget);
        expect(_title(tester), count(2));
        await tester.tap(find.widgetWithText(KChip, 'Nhóm'));
        await tester.pumpAndSettle();
        expect(find.text('YouTube'), findsOneWidget);
        expect(find.text('Audius'), findsNothing);
        expect(_title(tester), count(1));
      });
    }

    testWidgets('opens on the group of the source in use; removing its last '
        'source goes back to "Nguồn nhạc"', (tester) async {
      final env = await pumpSheet(
        tester,
        sources: [audius, youtube],
        preferred: youtube.id,
        overrides: [_group],
      );
      await env.open(tester);
      expect(_chips(tester), ['Nguồn nhạc', 'Đám mây', 'Nhóm *']);
      expect(find.text(freeLine), findsOneWidget);
      await env.setSources(tester, [audius]);
      await tester.pumpAndSettle();
      expect(_chips(tester), ['Nguồn nhạc *', 'Đám mây']);
      expect(find.text('Audius'), findsOneWidget);
    });

    testWidgets('every source in the group: "Nguồn nhạc" is the empty page', (
      tester,
    ) async {
      final env = await pumpSheet(
        tester,
        sources: [youtube],
        preferred: youtube.id,
        overrides: [_group],
      );
      await env.open(tester);
      await tester.tap(find.widgetWithText(KChip, 'Nguồn nhạc'));
      await tester.pumpAndSettle();
      expect(find.byType(SourcesSheetEmpty), findsOneWidget);
    });

    for (final tapped in [false, true]) {
      testWidgets('a group that arrives late is the chip opened, unless a chip '
          'was tapped: $tapped', (tester) async {
        final env = await pumpSheet(
          tester,
          sources: [audius, youtube],
          preferred: youtube.id,
          overrides: [
            sourceGroupProvider.overrideWith((ref) => ref.watch(_lateGroup)),
          ],
        );
        await env.open(tester);
        if (tapped) {
          await tester.tap(find.widgetWithText(KChip, 'Nguồn nhạc'));
          await tester.pumpAndSettle();
        }
        env.container.read(_lateGroup.notifier).set((
          label: (_) => 'Nhóm',
          installs: {youtube.id: null},
        ));
        await tester.pumpAndSettle();
        expect(
          _chips(tester),
          tapped
              ? ['Nguồn nhạc *', 'Đám mây', 'Nhóm']
              : ['Nguồn nhạc', 'Đám mây', 'Nhóm *'],
        );
      });
    }

    testWidgets('a cloud source in use still opens "Đám mây"', (tester) async {
      final env = await pumpSheet(
        tester,
        sources: [audius, youtube],
        preferred: youtube.id,
        store: {'online.cloudKind': 'subsonic'},
        overrides: [_group],
      );
      await env.open(tester);
      expect(_chips(tester), ['Nguồn nhạc', 'Đám mây *', 'Nhóm']);
    });

    testWidgets('the group keeps the pin order and filters its own rows', (
      tester,
    ) async {
      final env = await pumpSheet(
        tester,
        sources: [
          audius,
          youtube,
          soundcloud,
          jamendo,
          const TestSource('id-radio', 'Radio Browser'),
          const TestSource('id-zing', 'ZingMP3'),
        ],
        preferred: audius.id,
        unlocked: true,
        store: prefs(pins: [youtube.id]),
        overrides: [
          sourceGroupProvider.overrideWithValue((
            label: (_) => 'Nhóm',
            installs: {youtube.id: null, soundcloud.id: null},
          )),
        ],
      );
      await env.open(tester);
      await tester.tap(find.widgetWithText(KChip, 'Nhóm'));
      await tester.pumpAndSettle();
      expect(rowOrder(tester, ['YouTube', 'SoundCloud']), [
        'YouTube',
        'SoundCloud',
      ]);
      await tester.enterText(find.byType(KFilterField), 'sound');
      await tester.pumpAndSettle();
      expect(find.widgetWithText(SourceRow, 'SoundCloud'), findsOneWidget);
      expect(find.widgetWithText(SourceRow, 'YouTube'), findsNothing);
    });

    testWidgets('three chips fit 360 at 200 % text', (tester) async {
      final env = await pumpSheet(
        tester,
        sources: [audius, youtube],
        preferred: youtube.id,
        width: 360,
        textScale: 2,
        overrides: [_group],
      );
      await env.open(tester);
      expect(find.byType(KChip), findsNWidgets(3));
      expect(tester.takeException(), isNull);
    });
  });

  // Last in the file: the font stays loaded, and the other tests measure with
  // the wide test font.
  group('real font', () {
    setUpAll(loadAppFont);

    testWidgets('the row in use shows its whole site on a narrow phone', (
      tester,
    ) async {
      const ytm = TestSource(
        'id-ytm',
        'YouTube Music',
        webPage: 'https://music.youtube.com/',
      );
      final env = await pumpSheet(
        tester,
        sources: [ytm, audius],
        preferred: ytm.id,
        width: 360,
        unlocked: true,
      );
      await env.open(tester);
      final line = tester.renderObject<RenderParagraph>(
        find.text('Đang dùng · music.youtube.com'),
      );
      expect(line.didExceedMaxLines, isFalse);
    });

    for (final inUse in [false, true]) {
      testWidgets('view only still shows on a narrow phone at 200 % text, '
          'in use: $inUse', (tester) async {
        const charts = TestSource(
          'id-charts',
          'Charts',
          scripts: ['music.search', 'music.home', 'music.genre', 'music.link'],
        );
        final env = await pumpSheet(
          tester,
          sources: [audius, charts],
          preferred: inUse ? charts.id : audius.id,
          width: 360,
          textScale: 2,
        );
        await env.open(tester);
        final text = inUse ? 'Đang dùng · chỉ xem' : 'Chỉ xem';
        final line = tester.renderObject<RenderParagraph>(
          find.textContaining(text),
        );
        // Its last letter: a cut line has no box for it.
        final boxes = line.getBoxesForSelection(
          TextSelection(baseOffset: text.length - 1, extentOffset: text.length),
        );
        expect(boxes, isNotEmpty);
        expect(boxes.last.right, lessThanOrEqualTo(line.size.width));
        expect(boxes.last.top, lessThan(line.size.height));
      });
    }
  });

  testWidgets('a cloud kind is pinned from its row, with Pro only', (
    tester,
  ) async {
    final env = await pumpSheet(
      tester,
      sources: [audius],
      preferred: audius.id,
      store: prefs(pins: [audius.id]),
    );
    await env.open(tester);
    await tester.tap(find.widgetWithText(KChip, 'Đám mây'));
    await tester.pumpAndSettle();
    final row = find.byKey(const ValueKey('cloud-kind-subsonic'));
    Finder pin(IconData icon) =>
        find.descendant(of: row, matching: find.byIcon(icon));
    expect(pin(KIcons.pin), findsNothing);
    await env.setUnlocked(tester, true);
    await tester.pumpAndSettle();
    await tester.tap(pin(KIcons.pin));
    await tester.pumpAndSettle();
    expect((prefsOf(env)! as Map)['pins'], [audius.id, 'cloud:subsonic']);
    await tester.tap(pin(KIcons.pinFilled));
    await tester.pumpAndSettle();
    expect((prefsOf(env)! as Map)['pins'], [audius.id]);
  });
}
