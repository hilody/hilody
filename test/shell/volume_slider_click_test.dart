import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/playback/domain/audio_engine.dart';
import 'package:kanaru/src/playback/state/playback_settings_providers.dart';
import 'package:kanaru/src/playback/ui/volume_control.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import '../support/async_settle.dart';
import 'support/desktop_now_playing_host.dart';

void main() {
  testWidgets(
    'a mouse click on the player bar volume slider leaves the arrows to the '
    'song and End does not touch the volume',
    (tester) async {
      final host = await pumpDesktopShell(tester);
      host.h.engine.emit(
        EngineLoaded(host.h.loadedToken, const Duration(minutes: 3)),
      );
      await host.run(tester, () => host.h.c.setVolume(50));
      await settleIo(tester);

      await tester.tapAt(
        tester.getCenter(
          find.descendant(
            of: find.byType(VolumeControl),
            matching: find.byType(KSlider),
          ),
        ),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      final volume = host.container.read(volumeSettingProvider);
      int seeks() =>
          host.h.engine.commands.where((c) => c.startsWith('seek')).length;
      final seeksBefore = seeks();

      await tester.runAsync(() async {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await host.h.settle();
      });
      await tester.pump();
      expect(seeks(), seeksBefore + 1, reason: 'Right still seeks');
      expect(host.container.read(volumeSettingProvider), volume);

      await tester.runAsync(() async {
        await tester.sendKeyEvent(LogicalKeyboardKey.end);
        await host.h.settle();
      });
      await tester.pump();
      expect(host.container.read(volumeSettingProvider), volume);
    },
  );

  testWidgets(
    'the player bar volume slider takes a click and the wheel 30 dp above '
    'the track, as the bar always did',
    (tester) async {
      final host = await pumpDesktopShell(tester);
      await host.run(tester, () => host.h.c.setVolume(50));
      await settleIo(tester);
      final slider = find.descendant(
        of: find.byType(VolumeControl),
        matching: find.byType(KSlider),
      );
      final above = tester.getCenter(slider) - const Offset(0, 30);
      // The press area reaches that high.
      expect(tester.getRect(slider).contains(above), isTrue);

      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      await tester.runAsync(() async {
        await tester.sendEventToBinding(pointer.hover(above));
        await tester.sendEventToBinding(pointer.scroll(const Offset(0, -20)));
        await host.h.settle();
      });
      await tester.pump();
      expect(host.container.read(volumeSettingProvider), 55);

      final click = TestPointer(2, PointerDeviceKind.mouse);
      final at = above + const Offset(-30, 0);
      await tester.runAsync(() async {
        await tester.sendEventToBinding(click.hover(at));
        await tester.sendEventToBinding(click.down(at));
        await tester.sendEventToBinding(click.up());
        await host.h.settle();
      });
      await tester.pump();
      expect(host.container.read(volumeSettingProvider), lessThan(55));
    },
  );
}
