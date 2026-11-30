import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/rendering.dart' show OffsetLayer;
import 'package:flutter/widgets.dart' show Offset, Size, Text, TextOverflow;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kanaru/src/database/state/database_providers.dart';
import 'package:kanaru/src/media/domain/play_context.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/playback/state/now_playing_panel.dart';
import 'package:kanaru/src/playback/state/playback_providers.dart';
import 'package:kanaru/src/screens/now_playing/ui/desktop/desktop_now_playing.dart';
import 'package:kanaru/src/screens/now_playing/ui/desktop/desktop_track_column.dart';
import 'package:kanaru/src/shell/ui/player_bar.dart';
import 'package:kanaru_ui/kanaru_ui.dart' show KMarqueeText;
import 'package:kanaru_ui/src/tokens/k_motion.dart';
import 'package:kanaru_ui/src/widgets/k_marquee_text_loop.dart';
import 'package:material_ui/material_ui.dart' show Tooltip;

import 'support/harness.dart';

const _longTitle =
    'An Exceptionally Long Song Title That Keeps Going And Going Across '
    'Several Lines Of The Narrow Now Playing Column So That It Has To Be '
    'Cut Off With An Ellipsis After The Second Line Of Text Appears Here';
const _longArtist =
    'The Extraordinarily Long Named Artist Collective Of Many Many Musicians';
const _longAlbum =
    'A Very Long Album Title For The Greatest Hits Collection Of All Time';
const _shortTitle = 'Short Song';
const _shortArtist = 'Short Artist';
const _shortAlbum = 'Short Album';

/// Desktop shell self-check of the scrolling artist and album lines and the
/// two-line title with its tooltip in Now Playing, plus the unchanged player
/// bar title. Real time (the marquee runs on real frames). Window 1400x900.
/// Screenshots (the app's own root layer) go to `$SHOT_DIR`
/// (default `/tmp/kanaru-it/shots`) as `linux-NN-*.png`.
///
/// Run (build lock for the compile only, device lock for the run):
/// ```
/// .claude/scripts/it-prepare.sh <ref> linux now_playing_marquee_selfcheck_test.dart
/// SHOT_DIR=<dir> .claude/scripts/it-run.sh <artifact dir>
/// ```
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('desktop: Now Playing scrolling lines and title tooltip', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1400, 900);
    addTearDown(tester.view.reset);

    final app = await startKanaru(tester);
    final container = app.container;
    final db = container.read(appDatabaseProvider);

    // Long text on one scanned track, short text on another.
    Future<void> setTexts(
      String from,
      String title,
      String artist,
      String album,
    ) async {
      final changed = await db.customUpdate(
        "UPDATE tracks SET title = '$title', artist = '$artist', "
        "album = '$album', album_title_key = '${album.toLowerCase()}', "
        "album_artist_key = '${artist.toLowerCase()}' "
        "WHERE title = '$from'",
      );
      if (changed != 1) {
        throw TestFailure('Expected to update one "$from" row, got $changed');
      }
      // The artist line reads the track's artist rows first: replace them.
      await db.customStatement(
        'DELETE FROM track_artists WHERE track_id = '
        "(SELECT id FROM tracks WHERE title = '$title')",
      );
      await db.customStatement(
        'INSERT INTO track_artists (track_id, artist_key, artist_name, '
        "position) SELECT id, '${artist.toLowerCase()}', '$artist', 0 "
        "FROM tracks WHERE title = '$title'",
      );
    }

    await setTexts('IT Sylt Tag', _longTitle, _longArtist, _longAlbum);
    await setTexts('IT Uslt Tag', _shortTitle, _shortArtist, _shortAlbum);
    final ids = await app.trackIdsByTitle();
    final player = container.read(playerControllerProvider);

    Future<void> wait(Duration d) async {
      final end = DateTime.now().add(d);
      while (DateTime.now().isBefore(end)) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump();
      }
    }

    final shotRoot = Platform.environment['SHOT_DIR'];
    Future<void> shot(String name) async {
      try {
        final view = tester.binding.renderViews.first;
        final layer = view.debugLayer! as OffsetLayer;
        final data = await tester.runAsync(() async {
          final image = await layer.toImage(Offset.zero & view.size);
          return image.toByteData(format: ui.ImageByteFormat.png);
        });
        final dir = Directory(
          shotRoot == null || shotRoot.isEmpty
              ? '/tmp/kanaru-it/shots'
              : shotRoot,
        )..createSync(recursive: true);
        File('${dir.path}/$name.png')
            .writeAsBytesSync(data!.buffer.asUint8List());
      } on Object catch (e) {
        // A screenshot is for the eye only: never fail the test for it.
        debugPrint('screenshot $name failed: $e');
      }
    }

    Future<void> playOnly(String title) async {
      final id = TrackId(ids[title]!);
      await player.playTracks([
        id,
      ], context: const PlayContext(PlayContextKind.songs));
      await app.pumpUntil(
        () => container.read(nowPlayingProvider).value?.trackId == id,
        what: 'the track to be playing',
      );
      await player.pause();
    }

    Finder label(String text) =>
        find.byWidgetPredicate((w) => w is KMarqueeText && w.text == text);
    Finder loopOf(String text) =>
        find.descendant(of: label(text), matching: find.byType(KMarqueeLoop));
    KMarqueeLoopState loopState(String text) =>
        tester.state<KMarqueeLoopState>(loopOf(text));
    final column = find.byType(DesktopTrackColumn);
    Finder tooltipOf(String title) => find.descendant(
      of: column,
      matching: find.byWidgetPredicate(
        (w) => w is Tooltip && w.message == title,
      ),
    );
    final titleTooltip = tooltipOf(_longTitle);

    // ---- long track ----
    await playOnly(_longTitle);
    container.read(nowPlayingPanelProvider.notifier).open();
    await app.pumpUntil(
      () =>
          container.read(nowPlayingPanelProvider).covered &&
          find.byType(DesktopNowPlaying).evaluate().isNotEmpty &&
          loopOf(_longArtist).evaluate().isNotEmpty &&
          loopOf(_longAlbum).evaluate().isNotEmpty,
      what: 'Now Playing with both lines scrolling',
    );
    // A mouse parked away from every label.
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(2, 2));
    addTearDown(mouse.removePointer);
    await tester.pump();

    // 1-2-3: start, scrolled, after a loop. Timing from the artist loop; the
    // clock is restarted by waiting for it to be at its start first.
    final artist = loopState(_longArtist);
    final loopSeconds = artist.loop / KMotion.marqueeSpeed;
    final started = DateTime.now();
    await wait(const Duration(milliseconds: 500));
    expect(
      loopState(_longArtist).offset,
      lessThan(10),
      reason: 'still at the start of the wait',
    );
    await shot('linux-01-start');
    await wait(const Duration(seconds: 4) - DateTime.now().difference(started));
    expect(
      loopState(_longArtist).offset,
      greaterThan(0),
      reason: 'scrolling after the wait',
    );
    await shot('linux-02-scrolled');
    final after = Duration(
      milliseconds:
          ((KMotion.marqueeWait.inMilliseconds / 1000 + loopSeconds + 0.3) *
                  1000)
              .round(),
    );
    await wait(after - DateTime.now().difference(started));
    expect(
      loopState(_longArtist).offset,
      lessThan(10),
      reason: 'the loop wrapped back to the start',
    );
    await shot('linux-03-after-loop');

    // 4: title cut after two lines, tooltip with the full title on hover.
    await app.pumpUntil(
      () => titleTooltip.evaluate().isNotEmpty,
      what: 'the title tooltip (title overflows two lines)',
    );
    expect(tester.widget<Tooltip>(titleTooltip.first).message, _longTitle);
    final titleText = tester.widget<Text>(
      find.descendant(of: titleTooltip.first, matching: find.byType(Text)),
    );
    expect(titleText.maxLines, 2);
    expect(titleText.overflow, TextOverflow.ellipsis);
    await shot('linux-04-title-ellipsis');
    await mouse.moveTo(tester.getCenter(titleTooltip.first));
    await wait(const Duration(seconds: 2));
    expect(
      find.text(_longTitle),
      findsNWidgets(2),
      reason: 'the title plus its tooltip bubble',
    );
    await shot('linux-05-title-tooltip');
    await mouse.moveTo(const Offset(2, 2));
    await wait(const Duration(milliseconds: 500));

    // 5: hover pauses the artist line, leaving resumes it.
    await app.pumpUntil(() {
      final o = loopState(_longArtist).offset;
      return o > 10 && o < loopState(_longArtist).loop - 80;
    }, what: 'the artist line to be mid-loop');
    await mouse.moveTo(tester.getCenter(label(_longArtist)));
    await wait(const Duration(milliseconds: 200));
    final frozen = loopState(_longArtist).offset;
    expect(frozen, greaterThan(0));
    await wait(const Duration(seconds: 1));
    expect(
      loopState(_longArtist).offset,
      frozen,
      reason: 'hover holds the line in place',
    );
    await shot('linux-06-artist-hover');
    await mouse.moveTo(const Offset(2, 2));
    await wait(const Duration(milliseconds: 600));
    expect(
      loopState(_longArtist).offset,
      greaterThan(frozen),
      reason: 'the line moves again after the pointer leaves',
    );
    await shot('linux-07-artist-leave');

    // ---- short track: nothing moves ----
    await playOnly(_shortTitle);
    await app.pumpUntil(
      () => label(_shortArtist).evaluate().isNotEmpty,
      what: 'the short track in Now Playing',
    );
    await wait(const Duration(seconds: 1));
    expect(label(_shortArtist), findsOneWidget);
    expect(label(_shortAlbum), findsOneWidget);
    expect(loopOf(_shortArtist), findsNothing);
    expect(loopOf(_shortAlbum), findsNothing);
    expect(
      find.descendant(of: column, matching: find.text(_shortTitle)),
      findsOneWidget,
    );
    expect(
      tooltipOf(_shortTitle),
      findsNothing,
      reason: 'a short title has no tooltip',
    );
    await shot('linux-08-short');

    // ---- player bar title stays an ellipsis, never a marquee ----
    await playOnly(_longTitle);
    await wait(const Duration(seconds: 1));
    // The bar lives in the shell, which Now Playing covers: close the page.
    container.read(nowPlayingPanelProvider.notifier).close();
    await app.pumpUntil(
      () => !container.read(nowPlayingPanelProvider).covered,
      what: 'Now Playing to stop covering the shell',
    );
    await wait(const Duration(seconds: 1));
    final barTitle = find.descendant(
      of: find.byType(PlayerBar),
      matching: find.text(_longTitle),
    );
    expect(barTitle, findsOneWidget);
    expect(tester.widget<Text>(barTitle).overflow, TextOverflow.ellipsis);
    expect(
      find.descendant(
        of: find.byType(PlayerBar),
        matching: find.byType(KMarqueeText),
      ),
      findsNothing,
    );
    await shot('linux-09-player-bar');
  }, timeout: const Timeout(Duration(minutes: 4)));
}
