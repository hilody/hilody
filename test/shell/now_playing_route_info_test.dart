import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/ui/info/open_song_info.dart';
import 'package:hilody/src/library/ui/info/song_info_actions.dart';
import 'package:hilody/src/library/ui/info/song_info_view.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/state/track_info_providers.dart';
import 'package:hilody/src/router/state/router_provider.dart';
import 'package:hilody/src/shell/ui/chat_host_shell.dart';
import 'package:material_ui/material_ui.dart';

import '../library/ui/support/ui_harness.dart' show unmountApp;
import 'support/now_playing_route_support.dart';

final _title = find.descendant(
  of: routePage,
  matching: find.text('Not Afraid'),
);

void main() {
  // A tap cannot do it: the navigator swallows the second one. A swipe and
  // Alt+Enter call this directly.
  testWidgets('song info asked for twice in a row is one page', (tester) async {
    final c = await pumpRouteApp(tester);
    openChatPage(c.read(routerProvider));
    await tester.pumpAndSettle();
    await tapPill(tester);
    final info = await c.read(trackInfoProvider(const TrackId(1)).future);
    final context = tester.element(routePage);
    unawaited(openSongInfo(context, info!));
    unawaited(openSongInfo(context, info));
    await tester.pumpAndSettle();
    expect(find.byType(SongInfoView), findsOneWidget);
    await systemBack(tester);
    expect(find.byType(SongInfoView), findsNothing);
    expect(routePage, findsOneWidget);
    await unmountApp(tester);
  });

  testWidgets('the song ending under the menu of song info closes Now Playing '
      'and leaves the menu', (tester) async {
    var playing = true;
    final c = await pumpRouteApp(tester, hasTrack: () => playing);
    openChatPage(c.read(routerProvider));
    await tester.pumpAndSettle();
    await tapPill(tester);
    await tester.tap(_title.first);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(SongInfoMoreButton));
    await tester.pumpAndSettle();
    final sheets = find.byType(BottomSheet).evaluate().length;
    expect(sheets, greaterThan(0));

    playing = false;
    c.invalidate(hasCurrentTrackProvider);
    await tester.pumpAndSettle();
    expect(routePage, findsNothing);
    expect(find.byType(BottomSheet), findsNWidgets(sheets));
    expect(tester.takeException(), isNull);
    await unmountApp(tester);
  });

  testWidgets('the song ending under a dialog of a page over the Now Playing '
      'menu keeps that dialog', (tester) async {
    var playing = true;
    final c = await pumpRouteApp(tester, hasTrack: () => playing);
    openChatPage(c.read(routerProvider));
    await tester.pumpAndSettle();
    await tapPill(tester);
    await tester.tap(routeMore);
    await tester.pumpAndSettle();
    await pushEdit(tester, c);
    unawaited(
      showDialog<void>(
        context: tester.element(find.byType(EditPage)),
        builder: (_) => const AlertDialog(title: Text('Sure?')),
      ),
    );
    await tester.pumpAndSettle();

    playing = false;
    c.invalidate(hasCurrentTrackProvider);
    await tester.pumpAndSettle();
    expect(routePage, findsNothing);
    expect(find.text('Sure?'), findsOneWidget);
    expect(find.byType(EditPage), findsOneWidget);
    expect(tester.takeException(), isNull);
    await unmountApp(tester);
  });
}
