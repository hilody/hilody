import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/lyrics/domain/online/lyrics_source.dart';
import 'package:hilody/src/lyrics/state/online/lyrics_sources_provider.dart';
import 'package:hilody/src/playback/ui/playback_settings_link.dart';
import 'package:hilody/src/plugins/state/alerts_provider.dart';
import 'package:hilody/src/plugins/state/plugin_page_provider.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart'
    show pluginConfigStatusProvider;
import 'package:hilody/src/screens/settings/settings_routes.dart';
import 'package:hilody/src/screens/settings/ui/settings_scaffold.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../plugins/support/page_fixtures.dart';
import '../plugins/support/plugin_fixtures.dart';
import '../../plugins/domain/plugin_test_support.dart';
import 'library/library_host.dart';
import 'support/settings_host.dart';

class _Flag extends Notifier<bool> {
  @override
  bool build() => false;
  void set(bool value) => state = value;
}

/// Whether the lyrics sources finished loading, flipped by a test.
final _loaded = NotifierProvider<_Flag, bool>(_Flag.new);

const _short = Size(400, 500);
const _folders = '${SettingsPaths.library}?section=folders';
const _sound = '${SettingsPaths.playback}?section=sound';

/// Lets the settle delay and the scroll pass.
Future<void> _arrive(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(KMotion.focusSettle + const Duration(milliseconds: 50));
  await tester.pump(KMotion.slow + const Duration(milliseconds: 100));
}

double _scrolled(WidgetTester tester) => tester
    .state<ScrollableState>(find.byType(Scrollable).first)
    .position
    .pixels;

bool _pulsing(WidgetTester tester) => find
    .byType(SetupSectionPulse)
    .evaluate()
    .any(
      (e) =>
          (e as StatefulElement).state is SetupSectionPulseState &&
          (e.state as SetupSectionPulseState).isPulsing,
    );

void _jumpTop(WidgetTester tester) => tester
    .state<ScrollableState>(find.byType(Scrollable).first)
    .position
    .jumpTo(0);

/// Counts the notifications of the router while [body] runs (and pumps).
Future<int> _routerEvents(
  SettingsHarness h,
  Future<void> Function() body,
) async {
  var count = 0;
  void listener() => count++;
  h.router.routerDelegate.addListener(listener);
  try {
    await body();
  } finally {
    h.router.routerDelegate.removeListener(listener);
  }
  return count;
}

String _top(SettingsHarness h) =>
    h.router.routerDelegate.currentConfiguration.last.matchedLocation;

void main() {
  group('library', () {
    testWidgets('go: opens, scrolls to the folders, pulses, keeps the query', (
      tester,
    ) async {
      final h = await openLibrary(tester, size: _short);
      h.settings.router.go(_folders);
      await tester.pump();
      expect(_scrolled(tester), 0);
      await _arrive(tester);
      expect(_scrolled(tester), greaterThan(0));
      expect(_pulsing(tester), isTrue);
      await tester.pumpAndSettle();
      expect(_pulsing(tester), isFalse);
      // Never stripped: the location still names the section.
      expect(
        h.settings.router.routerDelegate.currentConfiguration.uri.toString(),
        _folders,
      );
    });

    testWidgets('the reveal itself navigates nowhere', (tester) async {
      final h = await openLibrary(tester, size: _short);
      h.settings.router.go(_folders);
      await tester.pump();
      // The link has landed; the listener sees the whole reveal.
      final events = await _routerEvents(h.settings, () async {
        await _arrive(tester);
        await tester.pumpAndSettle();
      });
      expect(_scrolled(tester), greaterThan(0));
      expect(events, 0);
    });

    testWidgets('the router counter sees a navigation made in the window', (
      tester,
    ) async {
      final h = await openLibrary(tester, size: _short);
      final events = await _routerEvents(h.settings, () async {
        h.settings.router.go(_folders);
        await tester.pumpAndSettle();
      });
      expect(events, greaterThan(0));
    });

    testWidgets('push opens the page and reveals', (tester) async {
      final h = await openLibrary(tester, size: _short, location: '/');
      h.settings.router.push(_folders).ignore();
      await tester.pump();
      await _arrive(tester);
      expect(_scrolled(tester), greaterThan(0));
      expect(_pulsing(tester), isTrue);
      await tester.pumpAndSettle();
    });

    testWidgets('the same location never reveals twice; another location '
        'of the page without a section resets it', (tester) async {
      final h = await openLibrary(tester, size: _short);
      h.settings.router.go(_folders);
      await _arrive(tester);
      await tester.pumpAndSettle();
      expect(_scrolled(tester), greaterThan(0));

      // The same link again (rebuild, tab coming back): no second reveal.
      _jumpTop(tester);
      await tester.pump();
      h.settings.router.go(_folders);
      await _arrive(tester);
      await tester.pumpAndSettle();
      expect(_scrolled(tester), 0);
      expect(_pulsing(tester), isFalse);

      // A location without the section clears it: the link reveals again.
      h.settings.router.go(SettingsPaths.library);
      await tester.pumpAndSettle();
      h.settings.router.go(_folders);
      await _arrive(tester);
      expect(_scrolled(tester), greaterThan(0));
      expect(_pulsing(tester), isTrue);
      await tester.pumpAndSettle();
    });

    testWidgets('switching away during the settle gives no reveal', (
      tester,
    ) async {
      final h = await openLibrary(tester, size: _short);
      h.settings.router.go(_folders);
      await tester.pump();
      h.settings.router.go('/');
      await tester.pump();
      await tester.pump(KMotion.focusSettle + KMotion.slow);
      // A later plain visit neither scrolls nor pulses.
      h.settings.router.go(SettingsPaths.library);
      await tester.pumpAndSettle();
      expect(_scrolled(tester), 0);
      expect(_pulsing(tester), isFalse);
    });

    testWidgets('a reveal dropped because the page is not on top is shown '
        'when the page comes back with the same location', (tester) async {
      final h = await openLibrary(tester, size: _short);
      h.settings.router.go(_folders);
      await tester.pump();
      // Another page covers it during the settle: nothing is revealed.
      h.settings.router.push('/').ignore();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(KMotion.focusSettle + KMotion.slow);
      await tester.pumpAndSettle();
      h.settings.router.pop();
      await _arrive(tester);
      expect(_scrolled(tester), greaterThan(0));
      expect(_pulsing(tester), isTrue);
      await tester.pumpAndSettle();
    });

    testWidgets('Back during the settle gives no reveal', (tester) async {
      final h = await openLibrary(tester, size: _short, location: '/');
      h.settings.router.push(_folders).ignore();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final page = find.byType(Scrollable);
      expect(page, findsWidgets);
      h.settings.router.pop();
      await tester.pump();
      await tester.pump(KMotion.focusSettle + KMotion.slow);
      await tester.pumpAndSettle();
      expect(_top(h.settings), '/');
      // The page is gone; opening it plainly shows it at the top.
      h.settings.router.push(SettingsPaths.library).ignore();
      await tester.pumpAndSettle();
      expect(_scrolled(tester), 0);
      expect(_pulsing(tester), isFalse);
    });

    testWidgets('reduced motion scrolls and does not pulse', (tester) async {
      final h = await openLibrary(tester, size: _short, reduceMotion: true);
      h.settings.router.go(_folders);
      await _arrive(tester);
      expect(_scrolled(tester), greaterThan(0));
      expect(_pulsing(tester), isFalse);
    });
  });

  group('playback', () {
    testWidgets('?section=sound scrolls to the sound block and pulses it', (
      tester,
    ) async {
      final h = await pumpSettings(tester, location: _sound, size: _short);
      await tester.pump();
      expect(_scrolled(tester), 0);
      await _arrive(tester);
      expect(_scrolled(tester), greaterThan(0));
      expect(_pulsing(tester), isTrue);
      // The block is the one that holds the ReplayGain row.
      expect(
        find.descendant(
          of: find.byType(KRevealTarget),
          matching: find.text('ReplayGain'),
        ),
        findsOneWidget,
      );
      await tester.pumpAndSettle();
      expect(_pulsing(tester), isFalse);
      expect(
        h.router.routerDelegate.currentConfiguration.uri.toString(),
        _sound,
        reason: 'the location keeps naming the section',
      );
    });

    testWidgets('?section=silence scrolls to "pause at volume 0"', (
      tester,
    ) async {
      final h = await pumpSettings(
        tester,
        location: playbackSilenceSettingsLocation,
        size: _short,
      );
      await tester.pump();
      expect(_scrolled(tester), 0);
      await _arrive(tester);
      expect(_scrolled(tester), greaterThan(0));
      expect(_pulsing(tester), isTrue);
      await tester.pumpAndSettle();
      expect(
        h.router.routerDelegate.currentConfiguration.uri.toString(),
        playbackSilenceSettingsLocation,
      );
    });

    testWidgets('the plain page neither scrolls nor pulses', (tester) async {
      await pumpSettings(
        tester,
        location: SettingsPaths.playback,
        size: _short,
      );
      await _arrive(tester);
      expect(_scrolled(tester), 0);
      expect(_pulsing(tester), isFalse);
    });

    testWidgets('an unknown section changes nothing', (tester) async {
      await pumpSettings(
        tester,
        location: '${SettingsPaths.playback}?section=nope',
        size: _short,
      );
      await _arrive(tester);
      expect(_scrolled(tester), 0);
      expect(tester.takeException(), isNull);
    });
  });

  group('lyrics', () {
    LyricsSource src(int n) => LyricsSource(
      id: 'id-$n',
      name: 'Source $n',
      version: 3,
      origin: LyricsSourceOrigin.repo,
      enabled: true,
    );

    final rows = [
      for (var i = 1; i <= 5; i++) liveRow('id-$i', name: 'Source $i'),
    ];

    Future<SettingsHarness> open(
      WidgetTester tester, {
      required bool loaded,
      required String location,
    }) => pumpPlugins(
      tester,
      StoreFixture(live: rows),
      location: location,
      size: _short,
      overrides: [
        lyricsSourcesLoadedProvider.overrideWithValue(loaded),
        pluginConfigStatusProvider.overrideWith(
          (ref, id) => const AsyncData(null),
        ),
        lyricsSourcesProvider.overrideWithValue([
          for (var i = 1; i <= 5; i++) src(i),
        ]),
      ],
    );

    testWidgets('a source list that never loads reveals after the cap', (
      tester,
    ) async {
      await open(
        tester,
        loaded: false,
        location: '${SettingsPaths.lyrics}?section=translation',
      );
      await tester.pump();
      await tester.pump(KMotion.focusSettle + const Duration(seconds: 1));
      expect(_scrolled(tester), 0);
      await tester.pump(kRevealWait + KMotion.slow);
      await tester.pump(KMotion.slow);
      expect(_scrolled(tester), greaterThan(0));
      await tester.pumpAndSettle();
    });

    testWidgets('a list that loads just before the cap reveals once', (
      tester,
    ) async {
      await pumpPlugins(
        tester,
        StoreFixture(live: rows),
        location: '${SettingsPaths.lyrics}?section=translation',
        size: _short,
        overrides: [
          lyricsSourcesLoadedProvider.overrideWith((ref) => ref.watch(_loaded)),
          pluginConfigStatusProvider.overrideWith(
            (ref, id) => const AsyncData(null),
          ),
          lyricsSourcesProvider.overrideWithValue([
            for (var i = 1; i <= 5; i++) src(i),
          ]),
        ],
      );
      await tester.pump();
      await tester.pump(KMotion.focusSettle + const Duration(milliseconds: 50));
      // Almost at the cap.
      await tester.pump(kRevealWait - const Duration(milliseconds: 100));
      expect(_scrolled(tester), 0);
      ProviderScope.containerOf(
        tester.element(find.byType(Router<Object>).first),
      ).read(_loaded.notifier).set(true);
      // The scroll runs across the moment the cap would fire. A second
      // reveal would pulse (and take focus) before this scroll ends.
      final position = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position;
      var sawScroll = false;
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        if (position.activity is DrivenScrollActivity) {
          sawScroll = true;
          expect(_pulsing(tester), isFalse, reason: 'step $i');
        }
      }
      expect(sawScroll, isTrue);
      expect(_scrolled(tester), greaterThan(0));
      await tester.pumpAndSettle();
    });

    testWidgets('a loaded list reveals right after the settle', (tester) async {
      await open(
        tester,
        loaded: true,
        location: '${SettingsPaths.lyrics}?section=translation',
      );
      await _arrive(tester);
      expect(_scrolled(tester), greaterThan(0));
      await tester.pumpAndSettle();
    });
  });

  group('plugin page', () {
    final config = parseOk(
      withConfig({
        for (var i = 0; i < 6; i++)
          'k$i': {
            'title': 'Field $i',
            'mode': 'input',
            'format': 'text',
            'required': i == 0,
          },
      }),
    );
    const configLink = '$pagePath?section=config';

    PluginPageData data() => pageData(
      manifest: config,
      alerts: {PluginAlert.missingRequiredConfig},
      missingConfig: ['Field 0'],
    );

    Future<SettingsHarness> open(
      WidgetTester tester, {
      String location = pagePath,
      AsyncValue<PluginPageData?>? initial,
    }) => pumpPlugins(
      tester,
      StoreFixture(live: rows),
      location: location,
      size: _short,
      overrides: pageOverrides(initial ?? AsyncData(data())),
    );

    testWidgets('opened with ?section=config it reveals the settings', (
      tester,
    ) async {
      await open(tester, location: configLink);
      await _arrive(tester);
      expect(_scrolled(tester), greaterThan(0));
      expect(_pulsing(tester), isTrue);
      await tester.pumpAndSettle();
    });

    testWidgets('while the plugin loads it waits, then reveals once', (
      tester,
    ) async {
      await open(
        tester,
        location: configLink,
        initial: const AsyncLoading<PluginPageData?>(),
      );
      await tester.pump(KMotion.focusSettle + const Duration(seconds: 1));
      expect(_scrolled(tester), 0);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(Router<Object>).first),
      );
      container.read(pageHolder.notifier).set(AsyncData(data()));
      // Ready: the reveal runs after the frame that built the sections.
      await tester.pump();
      await tester.pump();
      await tester.pump(KMotion.slow + const Duration(milliseconds: 200));
      expect(_scrolled(tester), greaterThan(0));
      expect(_pulsing(tester), isTrue);
      await tester.pumpAndSettle();
    });

    for (final push in [false, true]) {
      testWidgets('the band "Open settings" reveals every tap '
          '(page opened with ${push ? 'push' : 'go'})', (tester) async {
        final h = await open(tester, location: push ? '/' : pagePath);
        if (push) {
          h.router.push(pagePath).ignore();
          await tester.pumpAndSettle();
        }
        for (var i = 0; i < 2; i++) {
          _jumpTop(tester);
          await tester.pump();
          expect(_scrolled(tester), 0);
          await tester.tap(find.text('Open settings'));
          await tester.pump();
          await tester.pump(KMotion.slow + const Duration(milliseconds: 100));
          expect(_scrolled(tester), greaterThan(0));
          expect(_pulsing(tester), isTrue);
          await tester.pumpAndSettle();
        }
      });
    }
  });

  group('without a router', () {
    testWidgets('a revealable scaffold reads no section and does not throw', (
      tester,
    ) async {
      tester.view.physicalSize = _short;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: SettingsScaffold(
              title: 'Plain',
              buildAll: true,
              revealable: true,
              children: [KRevealTarget(id: 'a', child: Text('Section'))],
            ),
          ),
        ),
      );
      await tester.pump(KMotion.focusSettle + kRevealWait);
      expect(find.text('Section'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  test('a revealable scaffold needs buildAll', () {
    expect(
      () => SettingsScaffold(title: 'x', revealable: true, children: const []),
      throwsAssertionError,
    );
  });
}
