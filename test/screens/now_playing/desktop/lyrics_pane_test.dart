import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/lyrics/domain/lyrics_status.dart';
import 'package:kanaru/src/lyrics/state/playing_lyrics_providers.dart';
import 'package:kanaru/src/lyrics/ui/lyrics_line.dart';
import 'package:kanaru/src/lyrics/ui/synced_lyrics_scroll.dart';
import 'package:kanaru/src/lyrics/ui/synced_lyrics_view.dart';
import 'package:kanaru/src/playback/state/now_playing_panel.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../lyrics/ui/lyrics_ui_host.dart';
import '../../../shell/support/desktop_now_playing_host.dart';
import '../../../support/async_settle.dart';

void main() {
  testWidgets('desktop lyrics glide, stop at the wheel and return on tap', (
    tester,
  ) async {
    var current = 2;
    final host = await pumpDesktopShell(
      tester,
      size: const Size(1280, 800),
      overrides: [
        playingLyricsProvider.overrideWithValue(
          PlayingLyrics(entryId: 1, lyrics: LyricsShown(syncedLyrics(40))),
        ),
        playingLyricsLineProvider.overrideWith((ref) => current),
      ],
    );
    host.container.read(nowPlayingPanelProvider.notifier).open();
    await settleSlide(tester);
    await settleIo(tester);
    final pane = find.byType(SyncedLyricsView);
    final list = find.descendant(of: pane, matching: find.byType(Scrollable));
    final position = tester.state<ScrollableState>(list).position;
    expect(position, isNot(isA<KPullScrollPosition>()));
    final start = position.pixels;
    current = 7;
    host.container.invalidate(playingLyricsLineProvider);
    await tester.pump();
    await tester.pump(KMotion.lyricStep ~/ 2);
    final middle = position.pixels;
    expect(middle, greaterThan(start));
    expect(position.isScrollingNotifier.value, isTrue);

    final mouse = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(mouse.hover(tester.getCenter(list)));
    await tester.sendEventToBinding(mouse.scroll(const Offset(0, -60)));
    await tester.pump();
    final stopped = position.pixels;
    expect(stopped, lessThan(middle));
    await tester.pump(KMotion.lyricStep);
    expect(position.pixels, stopped);

    final back = find.byTooltip('Back to current line');
    await tester.tap(back);
    await settleSlide(tester);
    expect(back, findsNothing);
    final area = tester.getRect(pane);
    final line = tester.getRect(find.widgetWithText(LyricsLine, 'Line 7'));
    expect(
      line.top + lyricsAnchor * line.height,
      closeTo(area.top + lyricsAnchor * area.height, 1),
    );
  });
}
