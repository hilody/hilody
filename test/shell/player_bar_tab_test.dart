import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/playback/ui/play_pause_button.dart';
import 'package:kanaru/src/shell/ui/player_bar.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../playback/support/ui_host.dart';

void main() {
  for (final loading in [false, true]) {
    testWidgets('Tab reaches the play button, loading $loading', (
      tester,
    ) async {
      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTraditional;
      addTearDown(
        () => FocusManager.instance.highlightStrategy =
            FocusHighlightStrategy.automatic,
      );
      final host = await pumpWithPlayer(
        tester,
        const Align(alignment: Alignment.bottomCenter, child: PlayerBar()),
        size: const Size(1280, 700),
      );
      if (loading) {
        host.h.engine.holdSound = true;
        await host.run(tester, host.h.play);
        await host.run(
          tester,
          () async =>
              host.h.loadingTicker.fireFor(const Duration(milliseconds: 500)),
        );
        expect(host.h.c.loadingNow.shown, true);
      }
      final stops = <String>[];
      for (var i = 0; i < 8; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        final ctx = FocusManager.instance.primaryFocus?.context;
        if (ctx == null) continue;
        final onPlay = find
            .ancestor(
              of: find.byElementPredicate((e) => e == ctx),
              matching: find.byType(PlayPauseButton),
            )
            .evaluate()
            .isNotEmpty;
        stops.add(onPlay ? 'PLAY' : ctx.widget.runtimeType.toString());
        if (onPlay && loading) {
          final onSurface = Theme.of(ctx).colorScheme.onSurface;
          final ring = find.descendant(
            of: find.byType(KPlayButton),
            matching: find.byWidgetPredicate(
              (w) =>
                  w is DecoratedBox &&
                  w.decoration is BoxDecoration &&
                  (w.decoration as BoxDecoration).shape == BoxShape.circle &&
                  (w.decoration as BoxDecoration).border?.top.color ==
                      onSurface,
            ),
          );
          expect(
            ring,
            findsOneWidget,
            reason: 'ring on the focused play button',
          );
        }
      }
      // ignore: avoid_print
      print(stops);
      expect(stops, contains('PLAY'));
    });
  }
}
