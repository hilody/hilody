import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/ui/info/song_info_actions.dart';
import 'package:hilody/src/library/ui/info/song_info_view.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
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
  testWidgets('two quick taps on the title open one song info', (tester) async {
    final c = await pumpRouteApp(tester);
    openChatPage(c.read(routerProvider));
    await tester.pumpAndSettle();
    await tapPill(tester);
    final at = tester.getCenter(_title.first);
    await tester.tapAt(at);
    await tester.tapAt(at);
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
}
