import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/state/menus/online_song_entry.dart';
import 'package:hilody/src/playback/state/now_playing_panel.dart';
import 'package:hilody/src/router/state/router_provider.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:hilody/src/screens/now_playing/ui/queue_panel.dart';
import 'package:hilody/src/screens/now_playing/ui/track_navigation.dart';
import 'package:hilody/src/shell/ui/chat_host_shell.dart';
import 'package:material_ui/material_ui.dart';

import '../library/ui/support/ui_harness.dart' show unmountApp;
import 'support/now_playing_route_support.dart';

void main() {
  testWidgets('an unsaved edit stays under it, and going to the artist asks '
      'first', (tester) async {
    final c = await pumpRouteApp(tester);
    await pushEdit(tester, c);
    await tester.enterText(find.byType(TextField), 'edited');
    await tester.pumpAndSettle();
    await tapPill(tester);
    await systemBack(tester);
    expect(find.text('edited'), findsOneWidget);
    expect(find.text('Keep'), findsNothing);

    await tapPill(tester);
    await goToFromMenu(tester, 'Eminem');
    expect(routePage, findsNothing);
    await tester.tap(find.text('Keep'));
    await tester.pumpAndSettle();
    expect(find.text('edited'), findsOneWidget);
    expect(topLocation(c), '/');

    await tapPill(tester);
    await goToFromMenu(tester, 'Eminem');
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.byType(EditPage), findsNothing);
    expect(topLocation(c), contains('/artists/'));
    expect(tester.takeException(), isNull);
    await unmountApp(tester);
  });

  for (final (name, location) in [
    ('Eminem', '/library/artists/'),
    ('Recovery', '/library/albums/'),
  ]) {
    testWidgets(
      'over the chat, going to "$name" leaves the chat and opens its page',
      (tester) async {
        final c = await pumpRouteApp(tester);
        openChatPage(c.read(routerProvider));
        await tester.pumpAndSettle();
        await tapPill(tester);
        await goToFromMenu(tester, name);
        expect(routePage, findsNothing);
        expect(routeStack(c), isNot(contains('/chat')));
        expect(topLocation(c), startsWith(location));
        expect(tester.takeException(), isNull);
        await unmountApp(tester);
      },
    );
  }

  testWidgets('over the chat, a page of an online song opens below, not on '
      'the chat', (tester) async {
    final c = await pumpRouteApp(tester);
    openChatPage(c.read(routerProvider));
    await tester.pumpAndSettle();
    for (final location in ['/settings/plugins', '/settings/about']) {
      await tapPill(tester);
      goToOnlinePlace(
        tester.element(routePage),
        OnlinePlace(location: location, name: 'Eminem'),
        beforeNavigate: tester
            .widget<MobileNowPlaying>(routePage)
            .beforeNavigate,
      );
      await tester.pumpAndSettle();
      expect(routePage, findsNothing);
      expect(routeStack(c), isNot(contains('/chat')));
      expect(topLocation(c), location);
      expect(tester.takeException(), isNull);
      openChatPage(c.read(routerProvider));
      await tester.pumpAndSettle();
    }
    await unmountApp(tester);
  });

  testWidgets('a "Go to" of its queue leaves the sheet, the page and the '
      'chat', (tester) async {
    final c = await pumpRouteApp(tester);
    openChatPage(c.read(routerProvider));
    await tester.pumpAndSettle();
    await tapPill(tester);
    await openRouteQueue(tester);
    final gate =
        tester.widget<QueuePanel>(find.byType(QueuePanel)).beforeNavigate!
            as Future<bool> Function();
    final left = gate();
    await tester.pumpAndSettle();
    expect(await left, isTrue);
    expect(find.byType(QueuePanel), findsNothing);
    expect(routePage, findsNothing);
    expect(routeStack(c), isNot(contains('/chat')));
    await unmountApp(tester);
  });

  testWidgets('the shell opening its own panel replaces the page', (
    tester,
  ) async {
    final c = await pumpRouteApp(tester);
    openChatPage(c.read(routerProvider));
    await tester.pumpAndSettle();
    await tapPill(tester);
    c.read(nowPlayingPanelProvider.notifier).open();
    await tester.pumpAndSettle();
    expect(routePage, findsOneWidget);
    expect(routeStack(c), isNot(contains('/chat')));
    await unmountApp(tester);
  });
}
