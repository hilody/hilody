import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kanaru/src/library/ui/library_settings_links.dart';
import 'package:kanaru/src/router/state/router_provider.dart';
import 'package:kanaru/src/screens/settings/state/appearance_settings.dart';
import 'package:kanaru/src/screens/settings/ui/settings_scaffold.dart';
import 'package:kanaru/src/shell/state/nav_history.dart';
import 'package:kanaru/src/shell/ui/desktop_top_bar.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/app_harness.dart';

/// The settings page opened at a section, inside the real tab shell: the
/// Settings branch stays mounted behind the other tabs.
GoRouter _router(ProviderContainer c) => c.read(routerProvider);

String _top(ProviderContainer c) =>
    _router(c).routerDelegate.currentConfiguration.last.matchedLocation;

/// The scroll position and the pulses of the Settings page, taken while it
/// is on screen: it keeps living, offstage, behind another tab, where the
/// finders cannot reach it.
class _Page {
  _Page._(this.position, this.pulses);

  factory _Page.capture(WidgetTester tester) => _Page._(
    tester
        .state<ScrollableState>(
          find
              .descendant(
                of: find.byType(SettingsScaffold),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position,
    tester.stateList<SetupSectionPulseState>(find.byType(SetupSectionPulse)),
  );

  final ScrollPosition position;
  final Iterable<SetupSectionPulseState> pulses;

  double get scrolled => position.pixels;
  bool get pulsing => pulses.any((p) => p.isPulsing);
  void jumpTop() => position.jumpTo(0);
}

/// Lets the settle delay and the scroll pass.
Future<void> _arrive(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(KMotion.focusSettle + const Duration(milliseconds: 50));
  await tester.pump(KMotion.slow + const Duration(milliseconds: 100));
}

Future<void> _go(WidgetTester tester, ProviderContainer c, String to) async {
  _router(c).go(to);
  await tester.pump();
}

Future<ProviderContainer> _pump(
  WidgetTester tester, {
  double width = 400,
  double height = 500,
}) => pumpKanaruApp(tester, width: width, height: height);

void main() {
  const folders = librarySettingsFoldersLocation;

  testWidgets('the Settings tab already open: a link from another tab '
      'reveals the section', (tester) async {
    final c = await _pump(tester);
    await _go(tester, c, librarySettingsLocation);
    await tester.pumpAndSettle();
    final page = _Page.capture(tester);
    expect(page.scrolled, 0);
    await _go(tester, c, '/');
    await tester.pumpAndSettle();

    await _go(tester, c, folders);
    await _arrive(tester);
    expect(_top(c), librarySettingsLocation);
    expect(page.scrolled, greaterThan(0));
    expect(page.pulsing, isTrue);
    await tester.pumpAndSettle();
  });

  testWidgets('the same link again from another tab does not reveal twice', (
    tester,
  ) async {
    final c = await _pump(tester);
    await _go(tester, c, folders);
    final page = _Page.capture(tester);
    await _arrive(tester);
    await tester.pumpAndSettle();
    expect(page.scrolled, greaterThan(0));

    await _go(tester, c, '/');
    await tester.pumpAndSettle();
    page.jumpTop();
    await _go(tester, c, folders);
    await _arrive(tester);
    await tester.pumpAndSettle();
    expect(page.scrolled, 0);
    expect(page.pulsing, isFalse);
  });

  testWidgets('switching tab during the settle: no reveal on the hidden '
      'page, and a later link reveals', (tester) async {
    final c = await _pump(tester);
    await _go(tester, c, folders);
    await tester.pump(const Duration(milliseconds: 100));
    final page = _Page.capture(tester);
    // The Settings page stays mounted behind Home.
    await _go(tester, c, '/');
    await tester.pump(KMotion.focusSettle + KMotion.slow);
    await tester.pump(KMotion.slow);
    expect(find.byType(SettingsScaffold), findsNothing);
    expect(page.scrolled, 0);
    expect(page.pulsing, isFalse);
    await tester.pumpAndSettle();
    expect(page.scrolled, 0);

    // Coming back by the same link shows nothing: the page is on top again,
    // but the user never asked for this arrival.
    await _go(tester, c, folders);
    await _arrive(tester);
    expect(_top(c), librarySettingsLocation);
    expect(_Page.capture(tester).scrolled, 0);
    expect(_Page.capture(tester).pulsing, isFalse);
    await tester.pumpAndSettle();

    // A dependency change on the page (the app language) does not replay the
    // dropped reveal either.
    final lang = c.read(appLanguageProvider);
    await c
        .read(appLanguageProvider.notifier)
        .set(lang == AppLanguage.vi ? AppLanguage.en : AppLanguage.vi);
    await _arrive(tester);
    expect(_Page.capture(tester).scrolled, 0);
    expect(_Page.capture(tester).pulsing, isFalse);
    await tester.pumpAndSettle();

    // Coming back by a link that differs from the dropped one reveals.
    await _go(tester, c, '/');
    await tester.pumpAndSettle();
    await _go(tester, c, librarySettingsLocation);
    await tester.pumpAndSettle();
    await _go(tester, c, folders);
    await _arrive(tester);
    expect(_Page.capture(tester).scrolled, greaterThan(0));
    // The sections were rebuilt meanwhile: read the pulses again.
    expect(_Page.capture(tester).pulsing, isTrue);
    await tester.pumpAndSettle();
  });

  group('desktop history', () {
    Future<NavHistory> history(WidgetTester tester) async {
      return tester.widget<DesktopTopBar>(find.byType(DesktopTopBar)).history;
    }

    testWidgets('Back to a link dropped by a tab switch shows nothing', (
      tester,
    ) async {
      final c = await _pump(tester, width: 1400, height: 400);
      final h = await history(tester);
      await _go(tester, c, folders);
      await tester.pump(const Duration(milliseconds: 100));
      final page = _Page.capture(tester);
      await _go(tester, c, '/');
      await tester.pump(KMotion.focusSettle + KMotion.slow);
      await tester.pump(KMotion.slow);
      await tester.pumpAndSettle();
      expect(page.scrolled, 0);

      h.back();
      await tester.pumpAndSettle();
      await _arrive(tester);
      await tester.pumpAndSettle();
      expect(_top(c), librarySettingsLocation);
      expect(_Page.capture(tester).scrolled, 0);
      expect(_Page.capture(tester).pulsing, isFalse);
    });

    testWidgets('the reveal adds no entry; Back and Forward do not replay it', (
      tester,
    ) async {
      final c = await _pump(tester, width: 1400, height: 400);
      final h = await history(tester);
      await _go(tester, c, folders);
      final page = _Page.capture(tester);
      await _arrive(tester);
      await tester.pumpAndSettle();
      expect(page.scrolled, greaterThan(0));
      // One entry for the visit: Home, then the page. The reveal added none.
      expect(h.canGoForward, isFalse);

      h.back();
      await tester.pumpAndSettle();
      expect(_top(c), '/');
      expect(h.canGoBack, isFalse);

      h.forward();
      await tester.pumpAndSettle();
      expect(_top(c), librarySettingsLocation);
      expect(h.canGoForward, isFalse);
      // The page kept its place, and nothing scrolled or pulsed again.
      final kept = page.scrolled;
      page.jumpTop();
      await tester.pump();
      await _arrive(tester);
      await tester.pumpAndSettle();
      expect(kept, greaterThan(0));
      expect(page.scrolled, 0);
      expect(page.pulsing, isFalse);
    });
  });
}
