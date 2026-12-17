import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show OffsetLayer;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:hilody/src/media/domain/play_context.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/domain/seek_bar_style.dart';
import 'package:hilody/src/playback/domain/seek_style_choice.dart';
import 'package:hilody/src/playback/state/now_playing_panel.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/state/seek_bar_style_provider.dart';
import 'package:hilody/src/screens/now_playing/ui/desktop/desktop_now_playing.dart';
import 'package:hilody/src/screens/now_playing/ui/now_playing_seek_slot.dart';
import 'package:hilody_ui/hilody_ui.dart' show KFocusRing;

import 'support/fixtures.dart';
import 'support/harness.dart';

const _p = 'SEEKFOCUS-CHECK';

/// Self-check of the keyboard focus ring around the Now Playing seek band
/// (Linux desktop panel): hidden after a click and after a key that is not an
/// arrow, shown after Left / Right, for the wave, squiggle and flat styles.
/// Screenshots go to `$SHOT_DIR` as `seekfocus-<state>.png`; the style is put
/// back at the end.
///
/// ```
/// .claude/scripts/it-prepare.sh <ref> linux seek_focus_selfcheck_test.dart
/// SHOT_DIR=<dir> .claude/scripts/it-run.sh <artifact dir>
/// ```
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('focus ring around the seek band', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1400, 900);
    addTearDown(tester.view.reset);

    final app = await startHilody(tester);
    final container = app.container;
    final player = container.read(playerControllerProvider);
    final style0 = container.read(seekStyleChoiceProvider);
    final problems = <String>[];
    void check(bool ok, String what) {
      if (!ok) {
        problems.add(what);
        debugPrint('$_p PROBLEM $what');
      }
    }

    Future<void> settle() async {
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    final shotRoot = Platform.environment['SHOT_DIR'];
    Future<void> shot(String state) async {
      try {
        final view = tester.binding.renderViews.first;
        final layer = view.debugLayer! as OffsetLayer;
        final data = await tester.runAsync(() async {
          final image = await layer.toImage(Offset.zero & view.size);
          return image.toByteData(format: ui.ImageByteFormat.png);
        });
        final dir = Directory(
          shotRoot == null || shotRoot.isEmpty
              ? '/tmp/hilody-it-shots'
              : shotRoot,
        )..createSync(recursive: true);
        File('${dir.path}/seekfocus-$state.png')
            .writeAsBytesSync(data!.buffer.asUint8List());
      } on Object catch (e) {
        debugPrint('$_p screenshot $state FAILED: $e');
      }
    }

    try {
      final ids = await app.trackIdsByTitle();
      await player.playTracks([
        TrackId(ids[fixtureTracks.first.title]!),
      ], context: const PlayContext(PlayContextKind.songs));
      await player.pause();
      container.read(nowPlayingPanelProvider.notifier).open();
      final panel = find.byType(DesktopNowPlaying);
      await app.pumpUntil(
        () => panel.evaluate().isNotEmpty,
        what: 'the desktop Now Playing panel',
      );

      final slot = find.descendant(
        of: panel,
        matching: find.byType(NowPlayingSeekSlot),
      );
      final ring = find.descendant(of: slot, matching: find.byType(KFocusRing));
      bool ringShown() => tester.widget<KFocusRing>(ring.first).visible;

      for (final style in [
        SeekBarStyle.bars,
        SeekBarStyle.squiggle,
        SeekBarStyle.flat,
      ]) {
        await container
            .read(seekStyleChoiceProvider.notifier)
            .set(BuiltinSeekStyle(style));
        await settle();
        final n = style.name;
        check(ring.evaluate().isNotEmpty, '$n: no focus ring widget in band');
        if (ring.evaluate().isEmpty) continue;

        // A mouse click on the band: focus without a ring.
        final box = tester.getRect(slot.first);
        await tester.tapAt(box.center);
        await settle();
        check(!ringShown(), '$n: ring shown after a click');
        // A key that is not an arrow does not hand the bar to the keyboard.
        await tester.sendKeyEvent(LogicalKeyboardKey.controlLeft);
        await settle();
        check(!ringShown(), '$n: ring shown after Control');
        await shot('$n-click');
        // Left / Right do.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await settle();
        check(ringShown(), '$n: no ring after the Right arrow');
        final rect = tester.getRect(ring.first);
        debugPrint(
          '$_p $n ring box ${rect.width.toStringAsFixed(1)}x'
          '${rect.height.toStringAsFixed(1)}',
        );
        await shot('$n-ring');
        // A click hides it again.
        await tester.tapAt(box.center);
        await settle();
        check(!ringShown(), '$n: ring still shown after a second click');
      }
    } finally {
      await container.read(seekStyleChoiceProvider.notifier).set(style0);
      container.read(nowPlayingPanelProvider.notifier).close();
      await settle();
    }
    expect(problems, isEmpty, reason: problems.join('\n'));
  });
}
