import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/domain/tags/tag_editor.dart';
import 'package:hilody/src/library/ui/edit/tag_field.dart';
import 'package:hilody/src/platform/state/link_opener_provider.dart';
import 'package:hilody/src/platform/state/network_cost_provider.dart';
import 'package:hilody/src/platform/domain/network_cost.dart';
import 'package:hilody/src/playback/state/now_playing_panel.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody/src/router/state/router_provider.dart';
import 'package:hilody/src/screens/first_run/state/first_run_gate.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/lyrics_screen_route.dart';
import 'package:hilody/src/screens/plugins/web/web_page_host.dart';
import 'package:hilody/src/shell/state/mobile_sidebar_state.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../library/ui/support/ui_harness.dart' show unmountApp;
import '../screens/plugins/support/page_fixtures.dart';
import '../screens/plugins/web/web_page_support.dart';
import '../shell/support/bubble_support.dart';
import '../support/fake_web_view.dart';

Future<ProviderContainer> _pump(WidgetTester tester) =>
    pumpBubbleApp(tester, place: 0.5);

BuildContext _root(ProviderContainer c) =>
    c.read(routerProvider).routerDelegate.navigatorKey.currentContext!;

NavigatorState _navigator(ProviderContainer c) =>
    c.read(routerProvider).routerDelegate.navigatorKey.currentState!;

/// [open] shows the thing, the pill is [hidden] under it, and it is back once
/// [close] has run.
Future<void> _row(
  WidgetTester tester, {
  required void Function() open,
  required void Function() close,
  bool hidden = true,
}) async {
  expect(pillHidden(tester), isFalse);
  final rest = pillBox(tester);
  open();
  await tester.pumpAndSettle();
  expect(pillHidden(tester), hidden);
  close();
  await tester.pumpAndSettle();
  expect(pillHidden(tester), isFalse);
  expect(pillBox(tester), rest);
}

Widget _page(BuildContext _) => const Scaffold(body: Text('over'));

void main() {
  for (final (name, show) in <(String, void Function(BuildContext))>[
    (
      'a sheet',
      (c) => unawaited(showModalBottomSheet<void>(context: c, builder: _page)),
    ),
    (
      'a dialog',
      (c) => unawaited(showDialog<void>(context: c, builder: _page)),
    ),
    (
      'a menu',
      (c) => unawaited(
        showMenu<int>(
          context: c,
          position: RelativeRect.fill,
          items: const [PopupMenuItem(value: 1, child: Text('one'))],
        ),
      ),
    ),
  ]) {
    testWidgets('$name hides it', (tester) async {
      final c = await _pump(tester);
      await _row(tester, open: () => show(_root(c)), close: _navigator(c).pop);
      await unmountApp(tester);
    });
  }

  testWidgets('a popup on a tab\'s own navigator hides it until the tab is '
      'left', (tester) async {
    final c = await _pump(tester);
    // go_router hands the branch navigators' events to the app's observer.
    final branch = c
        .read(topRoutesProvider)
        .entries
        .map((e) => e.key)
        .firstWhere(
          (n) =>
              n != _navigator(c) &&
              TickerMode.getValuesNotifier(n.context).value.enabled,
        );
    unawaited(
      showDialog<void>(
        context: branch.context,
        useRootNavigator: false,
        builder: _page,
      ),
    );
    await tester.pumpAndSettle();
    expect(pillHidden(tester), isTrue);
    c.read(routerProvider).go('/library');
    await tester.pumpAndSettle();
    expect(pillHidden(tester), isFalse);
    await unmountApp(tester);
  });

  testWidgets('a pull page (song info, all lyrics, equalizer) keeps it', (
    tester,
  ) async {
    final c = await _pump(tester);
    await _row(
      tester,
      hidden: false,
      open: () =>
          unawaited(_navigator(c).push(KPullPageRoute<void>(builder: _page))),
      close: () => _navigator(c).pop(),
    );
    await unmountApp(tester);
  });

  testWidgets('the same page as a box hides it, and turning the phone tells '
      'which it is', (tester) async {
    final c = await _pump(tester);
    unawaited(
      _navigator(c)
          .push(KPullPageRoute<void>(boxFromWidth: 600, builder: _page)),
    );
    await tester.pumpAndSettle();
    expect(pillHidden(tester), isFalse);
    tester.view.physicalSize = const Size(800, 400);
    await tester.pumpAndSettle();
    expect(pillHidden(tester), isTrue);
    tester.view.physicalSize = const Size(400, 800);
    await tester.pumpAndSettle();
    expect(pillHidden(tester), isFalse);
    await unmountApp(tester);
  });

  testWidgets('the lyrics screen hides it', (tester) async {
    final c = await _pump(tester);
    await _row(
      tester,
      open: () => unawaited(_navigator(c).push(LyricsScreenRoute())),
      close: () => _navigator(c).pop(),
    );
    await unmountApp(tester);
  });

  testWidgets('Now Playing, its queue and the sidebar hide it', (tester) async {
    final c = await _pump(tester);
    final panel = c.read(nowPlayingPanelProvider.notifier);
    await _row(tester, open: panel.open, close: panel.close);
    await _row(tester, open: panel.openQueue, close: panel.close);
    final sidebar = c.read(mobileSidebarOpenProvider.notifier);
    await _row(tester, open: sidebar.open, close: sidebar.close);
    await unmountApp(tester);
  });

  testWidgets('it is not there on the first run', (tester) async {
    await pumpBubbleApp(
      tester,
      firstRunRequired: firstRunRequiredProvider.overrideWithValue(true),
    );
    expect(pillHidden(tester), isTrue);
    await unmountApp(tester);
  });

  testWidgets('a list of name suggestions in a tag field hides it', (
    tester,
  ) async {
    final c = await _pump(tester);
    final controller = TextEditingController();
    final dock = ValueNotifier<DockedSuggestions?>(null);
    addTearDown(controller.dispose);
    addTearDown(dock.dispose);
    unawaited(
      _navigator(c).push(
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            body: TagField(
              desktop: false,
              controller: controller,
              label: 'Artist',
              onChanged: (_) {},
              dock: dock,
              suggestions: (
                names: () async => const [NameCount('Abba', 3)],
                split: (text) => ('', text),
                taken: (_) => const [],
                inLibrary: 'in',
                top: 'top',
                icon: KIcons.placeholder,
                detail: (n) => n.name,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(pillHidden(tester), isFalse);
    await tester.enterText(find.byType(TextField), 'Ab');
    await tester.pumpAndSettle(const Duration(milliseconds: 200));
    expect(dock.value, isNotNull);
    expect(pillHidden(tester), isTrue);
    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pumpAndSettle(const Duration(milliseconds: 200));
    expect(pillHidden(tester), isFalse);
    await unmountApp(tester);
  });

  testWidgets('a large web page hides it, its button does not', (tester) async {
    FakeWebViewPlatform.install();
    final c = await pumpBubbleApp(
      tester,
      place: 0.5,
      overrides: [
        installedPluginsProvider.overrideWith(
          (ref) => Stream.value([pageRow()]),
        ),
        networkCostProvider.overrideWithValue(
          FakeNetwork(NetworkCostLevel.unmetered),
        ),
        linkOpenerProvider.overrideWithValue(FakeOpener()),
      ],
    );
    Future<void> settle() async {
      for (var frame = 0; frame < 12; frame++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    final host = tester.element(find.byType(KBottomBar));
    unawaited(
      openPluginWebPage(host, installId: 'id-demo', url: Uri.parse(homeUrl)),
    );
    await settle();
    expect(pillHidden(tester), isTrue);
    // A route change shrinks the page into its button.
    c.read(routerProvider).go('/library');
    await settle();
    expect(find.byType(WebPageView, skipOffstage: false), findsOneWidget);
    expect(pillHidden(tester), isFalse);
    await unmountApp(tester);
  });

  testWidgets('a note in an overlay over the page keeps it', (tester) async {
    await _pump(tester);
    final note = OverlayPortalController();
    final overlay = Navigator.of(
      tester.element(find.byType(KBottomBar)),
      rootNavigator: true,
    );
    unawaited(
      overlay.push(
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            body: OverlayPortal(
              controller: note,
              overlayChildBuilder: (_) => const Text('note'),
              child: const SizedBox.expand(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    note.show();
    await tester.pumpAndSettle();
    expect(find.text('note'), findsOneWidget);
    expect(pillHidden(tester), isFalse);
    await unmountApp(tester);
  });
}
