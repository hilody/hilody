import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/state/chat_view/chat_view_state.dart';
import 'package:hilody/src/foundation/ui/leave_root_pages.dart';
import 'package:hilody/src/library/ui/info/open_song_info.dart';
import 'package:hilody/src/library/ui/info/song_info_view.dart';
import 'package:hilody/src/lyrics/ui/lyrics_for_track_modal.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/state/track_info_providers.dart';
import 'package:hilody/src/router/state/router_provider.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:hilody/src/shell/ui/chat_host_shell.dart';
import 'package:material_ui/material_ui.dart';

import '../library/ui/support/ui_harness.dart' show unmountApp;
import 'support/now_playing_route_support.dart';

final _title = find.descendant(
  of: routePage,
  matching: find.text('Not Afraid'),
);

Future<ProviderContainer> _overChat(
  WidgetTester tester, {
  bool Function()? hasTrack,
}) async {
  final c = await pumpRouteApp(tester, hasTrack: hasTrack);
  openChatPage(c.read(routerProvider));
  await tester.pumpAndSettle();
  return c;
}

void main() {
  testWidgets('the ✕ of the pill over song info closes Now Playing under it, '
      'and a link of the info still works', (tester) async {
    var playing = true;
    final c = await _overChat(tester, hasTrack: () => playing);
    await tapPill(tester);
    await tester.tap(_title.first);
    await tester.pumpAndSettle();

    await tester.tap(iconButton('Stop playback'));
    // The player of the harness has no queue to empty: the song ends here.
    playing = false;
    c.invalidate(hasCurrentTrackProvider);
    await tester.pumpAndSettle();
    expect(routePage, findsNothing);
    expect(find.byType(SongInfoView), findsOneWidget);

    await tester.tap(
      find
          .descendant(
            of: find.byType(SongInfoView),
            matching: find.text('Eminem'),
          )
          .first,
    );
    await tester.pumpAndSettle();
    expect(topLocation(c), startsWith('/library/artists/'));
    expect(routeStack(c), isNot(contains('/chat')));
    expect(tester.takeException(), isNull);
    await unmountApp(tester);
  });

  testWidgets('with the chat history open, "Go to" closes it and goes on', (
    tester,
  ) async {
    final c = await _overChat(tester);
    c.read(chatViewProvider.notifier).openHistory();
    await tester.pumpAndSettle();
    await tapPill(tester);
    await goToFromMenu(tester, 'Eminem');
    expect(routeStack(c), isNot(contains('/chat')));
    expect(topLocation(c), startsWith('/library/artists/'));
    await unmountApp(tester);
  });

  testWidgets('while the chat is being renamed, "Go to" ends it and goes on', (
    tester,
  ) async {
    final c = await _overChat(tester);
    c.read(chatViewProvider.notifier).startRename('Old name');
    await tester.pumpAndSettle();
    await tapPill(tester);
    await goToFromMenu(tester, 'Eminem');
    expect(routeStack(c), isNot(contains('/chat')));
    expect(topLocation(c), startsWith('/library/artists/'));
    await unmountApp(tester);
  });

  testWidgets('opened over song info, its title opens the info again', (
    tester,
  ) async {
    final c = await _overChat(tester);
    TrackInfo? info;
    final sub = c.listen(
      trackInfoProvider(const TrackId(1)),
      (_, next) => info = next.value,
      fireImmediately: true,
    );
    addTearDown(sub.close);
    await tester.pumpAndSettle();
    unawaited(
      openSongInfo(
        c.read(routerProvider).routerDelegate.navigatorKey.currentContext!,
        info!,
      ),
    );
    await tester.pumpAndSettle();
    await tapPill(tester);
    expect(find.byType(SongInfoView), findsNothing);

    await tester.tap(_title.first);
    await tester.pumpAndSettle();
    expect(find.byType(SongInfoView), findsOneWidget);
    await unmountApp(tester);
  });

  testWidgets('the settings of the lyrics modal leave the page underneath '
      'alone when the user stays on an edit', (tester) async {
    final c = await pumpRouteApp(tester);
    await pushEdit(tester, c);
    await tester.enterText(find.byType(TextField), 'edited');
    await tapPill(tester);
    unawaited(
      showLyricsForTrack(
        tester.element(routePage),
        const TrackId(1),
        beforeNavigate: tester
            .widget<MobileNowPlaying>(routePage)
            .beforeNavigate,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(iconButton('Lyrics settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keep'));
    await tester.pumpAndSettle();
    expect(find.text('edited'), findsOneWidget);
    expect(topLocation(c), '/');
    expect(tester.takeException(), isNull);
    await unmountApp(tester);
  });

  testWidgets('leaving counts a page that was asked for just before', (
    tester,
  ) async {
    final c = await pumpRouteApp(tester);
    final router = c.read(routerProvider);
    openChatPage(router);
    final left = leaveRootPages(
      router.routerDelegate.navigatorKey.currentState!,
    );
    await tester.pumpAndSettle();
    expect(await left, isTrue);
    expect(routeStack(c), isNot(contains('/chat')));
    await unmountApp(tester);
  });

  testWidgets('the song ending while the pill asks a page above to close '
      'takes no page from under Now Playing', (tester) async {
    var playing = true;
    final c = await pumpRouteApp(tester, hasTrack: () => playing);
    final navigator = c
        .read(routerProvider)
        .routerDelegate
        .navigatorKey
        .currentState!;
    unawaited(
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('page under')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tapPill(tester);
    await pushEdit(tester, c);
    await tapPill(tester);

    playing = false;
    c.invalidate(hasCurrentTrackProvider);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.byType(EditPage), findsNothing);
    expect(routePage, findsNothing);
    expect(find.text('page under'), findsOneWidget);
    await unmountApp(tester);
  });
}
