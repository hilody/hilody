import 'package:flutter_riverpod/flutter_riverpod.dart' show AsyncData;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/tables.dart' show PluginRow;
import 'package:hilody/src/lyrics/domain/online/lyrics_source.dart';
import 'package:hilody/src/lyrics/state/online/lyrics_sources_provider.dart';
import 'package:hilody/src/lyrics/state/online/source_problem.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart'
    show pluginConfigStatusProvider;
import 'package:hilody/src/screens/settings/settings_routes.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/icon_button_finders.dart';
import '../../../support/memory_settings_store.dart';
import '../../plugins/support/plugin_fixtures.dart';
import '../support/settings_host.dart';

const _mobile = Size(400, 3000);

PluginRow _row(int n, {String? name, String origin = 'repo'}) =>
    liveRow('id-$n', name: name ?? 'Source $n', origin: origin);

/// The installed plugins are the store's rows; [problems] is by install id.
List<Override> _state(Map<String, (SourceProblem?, DateTime?)> problems) => [
  pluginConfigStatusProvider.overrideWith((ref, id) => const AsyncData(null)),
  sourceProblemProvider.overrideWith((ref, id) => problems[id] ?? (null, null)),
];

Future<SettingsHarness> _open(
  WidgetTester tester,
  List<PluginRow> live, {
  Map<String, (SourceProblem?, DateTime?)> problems = const {},
  Size size = _mobile,
  double textScale = 1,
  String location = SettingsPaths.lyrics,
  bool reduceMotion = false,
}) => pumpPlugins(
  tester,
  StoreFixture(live: live),
  location: location,
  size: size,
  textScale: textScale,
  reduceMotion: reduceMotion,
  overrides: _state(problems),
);

/// Where the top page is, also after a push.
String _location(SettingsHarness h) =>
    h.router.routerDelegate.currentConfiguration.last.matchedLocation;

double _y(WidgetTester tester, String text) =>
    tester.getTopLeft(find.text(text)).dy;

void main() {
  testWidgets('no lyrics plugin: a note and the Add row', (tester) async {
    final h = await _open(tester, const []);
    expect(find.text('Online sources'), findsOneWidget);
    expect(find.text('No lyrics source installed.'), findsOneWidget);
    expect(
      find.textContaining('No lyrics source installed · add one below'),
      findsOneWidget,
    );
    expect(find.textContaining('0 sources'), findsNothing);
    await tester.tap(find.text('Add an online lyrics source'));
    await tester.pumpAndSettle();
    expect(_location(h), '/settings/plugins');
  });

  testWidgets('while the plugins load there is no row and no empty note', (
    tester,
  ) async {
    await pumpPlugins(
      tester,
      StoreFixture(live: [_row(1)]),
      location: SettingsPaths.lyrics,
      size: _mobile,
      overrides: [
        ..._state(const {}),
        lyricsSourcesLoadedProvider.overrideWithValue(false),
      ],
    );
    expect(find.text('Reading installed plugins…'), findsOneWidget);
    expect(find.text('Source 1'), findsNothing);
    expect(find.text('No lyrics source installed.'), findsNothing);
    expect(find.textContaining('add one below'), findsNothing);
  });

  testWidgets('every installed source is listed, with no switch or handle', (
    tester,
  ) async {
    await _open(tester, [
      _row(1, name: 'LRCLIB'),
      _row(2, name: 'Filed', origin: 'file'),
      _row(3, name: 'Linked', origin: 'link'),
      liveRow('st-1', name: 'Tube', kind: 'streaming'),
    ]);
    expect(find.text('3 sources'), findsOneWidget);
    expect(find.text('Plugin · v3'), findsOneWidget);
    expect(find.text('Installed from a file · v3'), findsOneWidget);
    expect(find.text('Installed from a link · v3'), findsOneWidget);
    expect(find.text('Tube'), findsNothing);
    expect(find.byType(ReorderableToggleList<String>), findsNothing);
    // By name.
    expect(_y(tester, 'Filed'), lessThan(_y(tester, 'Linked')));
    expect(_y(tester, 'Linked'), lessThan(_y(tester, 'LRCLIB')));
  });

  testWidgets('a tap on a row opens the page of that plugin', (tester) async {
    final h = await _open(tester, [
      _row(1, name: 'Alpha'),
      _row(2, name: 'Beta'),
    ]);
    await tester.tap(find.text('Beta'));
    await tester.pump();
    expect(_location(h), '/settings/plugins/p/id-2');
  });

  testWidgets('a source an old setting switched off is used again', (
    tester,
  ) async {
    final store = MemorySettingsStore();
    await store.write('lyrics.online_sources', [
      {'id': 'id-2', 'on': true},
      {'id': 'id-1', 'on': false},
    ]);
    final fixture = StoreFixture(
      live: [
        _row(1, name: 'Alpha', origin: 'file'),
        _row(2, name: 'Beta'),
      ],
    );
    addTearDown(fixture.close);
    final h = await pumpSettings(
      tester,
      location: SettingsPaths.lyrics,
      size: _mobile,
      scaffold: true,
      quietPlugins: false,
      store: store,
      overrides: [...fixture.overrides, ..._state(const {})],
    );
    final sources = h.container.read(lyricsSourcesProvider);
    expect(
      [for (final s in sources) (s.id, s.enabled)],
      [('id-1', true), ('id-2', true)],
    );
    expect(find.text('2 sources'), findsOneWidget);
  });

  testWidgets('problems come first, in the error colour, and are counted', (
    tester,
  ) async {
    await _open(
      tester,
      [
        _row(1, name: 'Alpha'),
        _row(2, name: 'Keyed'),
        _row(3, name: 'Slow'),
        _row(4, name: 'Bad'),
      ],
      problems: {
        'id-2': (SourceProblem.needsConfig, null),
        'id-3': (SourceProblem.paused, DateTime(2026, 11, 23, 21, 5)),
        'id-4': (SourceProblem.broken, null),
      },
    );
    expect(find.text('4 sources · 3 need attention'), findsOneWidget);
    expect(find.text('Needs setup'), findsOneWidget);
    expect(find.text('Paused until 21:05'), findsOneWidget);
    expect(find.text('Broken package'), findsOneWidget);
    expect(_y(tester, 'Slow'), lessThan(_y(tester, 'Alpha')));
    final scheme = Theme.of(tester.element(find.text('Keyed'))).colorScheme;
    final line = tester.widget<Text>(find.text('Paused until 21:05'));
    expect(line.style?.color, scheme.error);
  });

  /// The numbers of the sources in sight, of [count] installed.
  List<int> shown(int count) => [
    for (var i = 1; i <= count; i++)
      if (find.text('Source $i').evaluate().isNotEmpty) i,
  ];

  testWidgets('a long list shows three, problems first, until it is opened', (
    tester,
  ) async {
    await _open(
      tester,
      [for (var i = 1; i <= 7; i++) _row(i)],
      problems: {'id-6': (SourceProblem.broken, null)},
    );
    expect(shown(7), [1, 2, 6]);
    expect(_y(tester, 'Source 6'), lessThan(_y(tester, 'Source 1')));
    await tester.tap(find.text('Show all 7 sources'));
    await tester.pumpAndSettle();
    expect(shown(7), [1, 2, 3, 4, 5, 6, 7]);
    await tester.tap(find.text('Show less'));
    await tester.pumpAndSettle();
    expect(shown(7), [1, 2, 6]);
  });

  testWidgets('a long list without problems shows its first three', (
    tester,
  ) async {
    await _open(tester, [for (var i = 1; i <= 6; i++) _row(i)]);
    expect(shown(6), [1, 2, 3]);
    expect(find.text('Show all 6 sources'), findsOneWidget);
  });

  testWidgets('a long list hides no problem', (tester) async {
    await _open(
      tester,
      [for (var i = 1; i <= 6; i++) _row(i)],
      problems: {
        for (var i = 3; i <= 6; i++) 'id-$i': (SourceProblem.broken, null),
      },
    );
    expect(shown(6), [3, 4, 5, 6]);
  });

  testWidgets('the fold row is a button of its own, open or closed', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _open(tester, [for (var i = 1; i <= 7; i++) _row(i)]);
    expect(
      tester.getSemantics(find.text('Show all 7 sources')),
      isSemantics(
        label: 'Show all 7 sources',
        hasExpandedState: true,
        isExpanded: false,
        hasTapAction: true,
      ),
    );
    await tester.tap(find.text('Show all 7 sources'));
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(find.text('Show less')),
      isSemantics(
        label: 'Show less',
        hasExpandedState: true,
        isExpanded: true,
        hasTapAction: true,
      ),
    );
    handle.dispose();
  });

  testWidgets('five sources are not folded', (tester) async {
    await _open(tester, [for (var i = 1; i <= 5; i++) _row(i)]);
    expect(find.text('Source 5'), findsOneWidget);
    expect(find.textContaining('Show all'), findsNothing);
  });

  testWidgets('a broken song info plugin is listed and says so', (
    tester,
  ) async {
    // Its manifest does not parse, so "Tìm thông tin" does not ask it.
    await pumpPlugins(
      tester,
      StoreFixture(
        live: [liveRow('m-1', name: 'Info', kind: 'metadata')],
      ),
      location: SettingsPaths.library,
      size: _mobile,
      overrides: _state(const {'m-1': (SourceProblem.broken, null)}),
    );
    expect(find.text('Info'), findsOneWidget);
    expect(find.text('Broken package'), findsOneWidget);
    expect(find.textContaining('No installed plugin'), findsNothing);
  });

  testWidgets('long names at 200 % text do not overflow', (tester) async {
    await _open(
      tester,
      [
        _row(
          1,
          name: 'Một nguồn lời có cái tên rất dài để thử xuống dòng ở cỡ lớn',
        ),
        _row(2, name: 'Another extraordinarily long lyrics source name'),
      ],
      problems: {'id-1': (SourceProblem.needsConfig, null)},
      textScale: 2,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the auto search switch writes lyrics.auto_search and says '
      'what off means', (tester) async {
    final h = await _open(tester, [_row(1)]);
    expect(
      find.textContaining('With this off, Hilody no longer sends song titles'),
      findsOneWidget,
    );
    expect(find.textContaining('add one below'), findsNothing);
    final row = find.ancestor(
      of: find.text('Find lyrics for songs without any'),
      matching: find.byType(KSwitchRow),
    );
    final sw = find.descendant(of: row, matching: find.byType(KSwitch));
    expect(
      tester.getSemantics(sw),
      isSemantics(hasToggledState: true, isToggled: true, hasTapAction: true),
    );
    await tester.tap(sw);
    await tester.pumpAndSettle();
    expect(h.store.read('lyrics.auto_search'), false);
  });

  testWidgets('ⓘ on the section title says how a source is removed', (
    tester,
  ) async {
    await _open(tester, [_row(1)]);
    await tester.tap(byIconButton('About Online sources'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('uninstall it on its plugin page'),
      findsOneWidget,
    );
  });

  group('deep link', () {
    const small = Size(400, 600);
    Future<void> settle(WidgetTester tester) async {
      await tester.pump(KMotion.focusSettle);
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    /// The section is built lazily: it exists only once the page scrolled.
    bool pulsing(WidgetTester tester) {
      final pulse = find.byType(SetupSectionPulse);
      return pulse.evaluate().isNotEmpty &&
          tester.state<SetupSectionPulseState>(pulse).isPulsing;
    }

    double offset(WidgetTester tester) => tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position
        .pixels;

    testWidgets('?section=sources scrolls to the section and pulses it', (
      tester,
    ) async {
      await _open(
        tester,
        [for (var i = 1; i <= 5; i++) _row(i)],
        size: small,
        location: '/settings/lyrics?section=sources',
      );
      expect(offset(tester), 0);
      var pulsed = false;
      await tester.pump(KMotion.focusSettle);
      for (var i = 0; i < 60 && !pulsed; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        pulsed = pulsing(tester);
      }
      expect(pulsed, isTrue);
      expect(offset(tester), greaterThan(0));
      expect(tester.getTopLeft(find.text('Online sources')).dy, lessThan(600));
      await tester.pumpAndSettle();
    });

    testWidgets('with animations off it scrolls but does not pulse', (
      tester,
    ) async {
      await _open(
        tester,
        [for (var i = 1; i <= 5; i++) _row(i)],
        size: small,
        location: '/settings/lyrics?section=sources',
        reduceMotion: true,
      );
      await settle(tester);
      expect(find.byType(SetupSectionPulse), findsOneWidget);
      expect(pulsing(tester), isFalse);
      expect(offset(tester), greaterThan(0));
    });

    testWidgets('a later ?section=sources on the same page scrolls again', (
      tester,
    ) async {
      final h = await _open(tester, [
        for (var i = 1; i <= 5; i++) _row(i),
      ], size: small);
      expect(offset(tester), 0);
      h.router.go('/settings/lyrics?section=sources');
      await settle(tester);
      expect(offset(tester), greaterThan(0));
      await tester.pumpAndSettle();
      h.router.go('/settings/lyrics');
      await tester.pumpAndSettle();
      tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position
          .jumpTo(0);
      await tester.pump();
      h.router.go('/settings/lyrics?section=sources');
      await settle(tester);
      expect(offset(tester), greaterThan(0));
    });

    testWidgets('without the param the page stays at the top', (tester) async {
      await _open(tester, [for (var i = 1; i <= 5; i++) _row(i)], size: small);
      await settle(tester);
      expect(offset(tester), 0);
    });
  });

  testWidgets('semantics tree builds without errors', (tester) async {
    final handle = tester.ensureSemantics();
    await _open(
      tester,
      [_row(1), _row(2)],
      problems: {'id-2': (SourceProblem.broken, null)},
    );
    expect(tester.takeException(), isNull);
    handle.dispose();
  });
}
