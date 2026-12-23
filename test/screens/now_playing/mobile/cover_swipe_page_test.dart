import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody/src/playback/domain/playback_settings.dart';
import 'package:hilody/src/playback/domain/repeat_mode.dart';
import 'package:hilody/src/playback/state/playback_settings_providers.dart';
import 'package:hilody/src/playback/state/track_info_providers.dart';
import 'package:hilody/src/screens/now_playing/ui/favorite_button.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/cover_swiper.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/now_playing_cover.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/now_playing_title_row.dart';
import 'package:material_ui/material_ui.dart' hide RepeatMode;

import '../../../playback/support/controller_harness.dart' show ctx;
import '../../../playback/support/ui_host.dart';
import '../../../shell/support/player_panel_harness.dart';
import '../../../support/async_settle.dart';

/// Every song is named after its id, so the neighbours can be told apart.
final _named = trackInfoProvider.overrideWith(
  (ref, id) => Stream.value(
    TrackInfo(
      id: id,
      title: 'Song $id',
      status: TrackAvailability.present,
      relPath: 'song.flac',
    ),
  ),
);

Future<UiHost> _open(WidgetTester tester) async {
  final host = await pumpPlayerPanel(
    tester,
    shellBody: const Center(child: Text('home page')),
    overrides: [_named],
    size: const Size(390, 844),
  );
  await openNowPlaying(tester);
  await settleIo(tester);
  return host;
}

String _title(UiHost host, int index) =>
    'Song ${host.h.c.queueState.items[index].trackId}';

/// [text] as the title block draws it.
Finder _inTitle(String text) => find.descendant(
  of: find.byType(NowPlayingTitleRow),
  matching: find.text(text),
);

Future<TestGesture> _pull(WidgetTester tester, double dx) async {
  final g = await tester.startGesture(
    tester.getCenter(find.byType(NowPlayingCover)),
  );
  await g.moveBy(Offset(dx, 0), timeStamp: const Duration(seconds: 1));
  await tester.pump();
  return g;
}

void main() {
  testWidgets('the title follows the finger and the next title comes in', (
    tester,
  ) async {
    final host = await _open(tester);
    final current = _inTitle(_title(host, 0));
    final next = _inTitle(_title(host, 1));
    expect(next, findsNothing);
    final rest = tester.getTopLeft(current).dx;
    final heart = tester.getTopLeft(find.byType(FavoriteButton));
    final width = tester
        .getSize(
          find.descendant(
            of: find.byType(NowPlayingTitleRow),
            matching: find.byType(ClipRect),
          ),
        )
        .width;

    final g = await _pull(tester, -156); // 0.4 of the page
    expect(tester.getTopLeft(current).dx, closeTo(rest - 0.3 * width, 0.5));
    expect(tester.getTopLeft(next).dx, closeTo(rest + 0.45 * width, 0.5));
    double opacityOf(Finder text) => tester
        .widgetList<Opacity>(
          find.ancestor(
            of: text,
            matching: find.descendant(
              of: find.byType(NowPlayingTitleRow),
              matching: find.byType(Opacity),
            ),
          ),
        )
        .fold(1, (all, o) => all * o.opacity);
    expect(opacityOf(current), closeTo(0.4, 0.01));
    expect(opacityOf(next), closeTo(0.1, 0.01));
    expect(tester.getTopLeft(find.byType(FavoriteButton)), heart);

    await g.cancel();
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(current).dx, rest);
  });

  testWidgets('a swipe that changes track shows the song that slid in', (
    tester,
  ) async {
    final host = await _open(tester);
    final second = _title(host, 1);
    final third = _title(host, 2);
    final rest = tester.getTopLeft(_inTitle(_title(host, 0))).dx;
    await tester.runAsync(() async {
      final g = await _pull(tester, -200);
      await g.up(timeStamp: const Duration(seconds: 2));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await host.h.settle();
    });
    await tester.pump();
    expect(host.h.c.queueState.current, 1);
    expect(tester.getTopLeft(_inTitle(second)).dx, rest);
    expect(_inTitle(third), findsNothing);
    await settleIo(tester);
    final g = await _pull(tester, -200);
    expect(_inTitle(third), findsOneWidget);
    await g.cancel();
    await tester.pumpAndSettle();
  });

  testWidgets('a queue edit during the finish leaves the incoming song', (
    tester,
  ) async {
    final host = await _open(tester);
    final second = _title(host, 1);
    await tester.runAsync(() async {
      final g = await _pull(tester, -200);
      await g.up(timeStamp: const Duration(seconds: 2));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      await host.h.c.remove({host.h.c.queueState.items[1].entryId});
      await host.h.settle();
      await tester.pump();
      expect(_inTitle(second), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 200));
      await host.h.settle();
    });
    await tester.pumpAndSettle();
    await settleIo(tester);
  });

  testWidgets('a swipe goes back a song where the button only restarts it', (
    tester,
  ) async {
    final host = await _open(tester);
    await host.run(tester, () async {
      await host.container
          .read(previousButtonProvider.notifier)
          .set(PreviousButtonPolicy.restartAfter3s);
      await host.h.c.next();
      await host.h.c.seek(const Duration(seconds: 30));
    });
    await settleIo(tester);
    await tester.runAsync(() async {
      final g = await _pull(tester, 200);
      await g.up(timeStamp: const Duration(seconds: 2));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await host.h.settle();
    });
    await tester.pump();
    expect(host.h.c.queueState.current, 0);
    await tester.pumpAndSettle();
    await settleIo(tester);
  });

  testWidgets('a queue of one with repeat all has no neighbour', (
    tester,
  ) async {
    final host = await _open(tester);
    await host.run(tester, () async {
      await host.h.c.playTracks([host.h.tracks.first], context: ctx);
      await host.h.c.setRepeat(RepeatMode.all);
    });
    await settleIo(tester);
    final swiper = tester.widget<CoverSwiper>(find.byType(CoverSwiper));
    expect((swiper.hasPrevious, swiper.hasNext), (false, false));
    final g = await _pull(tester, -200);
    await g.up(timeStamp: const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(host.h.c.queueState.current, 0);
  });

  testWidgets('the same song twice in a row is a neighbour like any', (
    tester,
  ) async {
    final host = await _open(tester);
    await host.run(tester, () async {
      await host.h.c.playTracks([
        host.h.tracks.first,
        host.h.tracks.first,
      ], context: ctx);
    });
    await settleIo(tester);
    await tester.runAsync(() async {
      final g = await _pull(tester, -200);
      await g.up(timeStamp: const Duration(seconds: 2));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await host.h.settle();
    });
    await tester.pump();
    expect(host.h.c.queueState.current, 1);
    final swiper = tester.widget<CoverSwiper>(find.byType(CoverSwiper));
    expect((swiper.hasPrevious, swiper.hasNext), (true, false));
    await tester.pumpAndSettle();
    await settleIo(tester);
  });
}
