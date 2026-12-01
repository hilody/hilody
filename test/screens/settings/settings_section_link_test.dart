import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/l10n/gen/app_localizations.dart';
import 'package:kanaru/src/lyrics/domain/online/lyrics_source.dart';
import 'package:kanaru/src/lyrics/domain/online/source_prefs.dart';
import 'package:kanaru/src/lyrics/state/lyrics_settings.dart';
import 'package:kanaru/src/lyrics/state/online/lyrics_sources_provider.dart';
import 'package:kanaru/src/plugins/state/alerts_provider.dart';
import 'package:kanaru/src/plugins/state/plugin_page_provider.dart';
import 'package:kanaru/src/screens/settings/settings_routes.dart';
import 'package:kanaru/src/screens/settings/ui/settings_scaffold.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../plugins/support/page_fixtures.dart';
import '../plugins/support/plugin_fixtures.dart';
import '../../plugins/domain/plugin_test_support.dart';
import 'library/library_host.dart';
import 'support/settings_host.dart';

const _short = Size(400, 500);
const _folders = '${SettingsPaths.library}?section=folders';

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

bool _pulsing(WidgetTester tester) => tester
    .state<SetupSectionPulseState>(find.byType(SetupSectionPulse).first)
    .isPulsing;

void _jumpTop(WidgetTester tester) => tester
    .state<ScrollableState>(find.byType(Scrollable).first)
    .position
    .jumpTo(0);

/// Counts the notifications of the router: a reveal must navigate nowhere.
int _routerEvents(SettingsHarness h, void Function() body) {
  var count = 0;
  void listener() => count++;
  h.router.routerDelegate.addListener(listener);
  body();
  h.router.routerDelegate.removeListener(listener);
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
      final events = _routerEvents(h.settings, () {});
      await _arrive(tester);
      await tester.pumpAndSettle();
      expect(events, 0);
      expect(_scrolled(tester), greaterThan(0));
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

  group('lyrics', () {
    LyricsSource src(int n) => LyricsSource(
      id: 'id-$n',
      name: 'Source $n',
      version: 3,
      origin: LyricsSourceOrigin.repo,
      enabled: true,
    );

    Future<SettingsHarness> open(
      WidgetTester tester, {
      required bool loaded,
      required String location,
    }) => pumpPlugins(
      tester,
      StoreFixture(),
      location: location,
      size: _short,
      overrides: [
        lyricsSourcesLoadedProvider.overrideWithValue(loaded),
        lyricsSourcesProvider.overrideWith(
          (ref) => applySourcePrefs(ref.watch(lyricsOnlineSourcesProvider), [
            for (var i = 1; i <= 6; i++) src(i),
          ]),
        ),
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
      StoreFixture(),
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
