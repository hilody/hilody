import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/state/browse/selection_providers.dart';
import 'package:kanaru/src/library/ui/selection/selection_panel.dart';
import 'package:kanaru/src/playback/state/now_playing_panel.dart';
import 'package:kanaru/src/screens/now_playing/state/desktop_view.dart';
import 'package:kanaru/src/screens/now_playing/ui/now_playing_seek_slot.dart';
import 'package:kanaru/src/screens/now_playing/ui/desktop/desktop_track_column.dart';
import 'package:kanaru/src/shell/state/right_panel.dart';
import 'package:kanaru/src/shell/ui/desktop_shell.dart';
import 'package:kanaru/src/shell/ui/desktop_snack_bar_theme.dart';
import 'package:kanaru/src/shell/ui/player_bar.dart';
import 'package:kanaru/src/shell/ui/right_panel/right_panel_host.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/desktop_now_playing_host.dart';

Future<Rect> _showNotice(WidgetTester tester, {bool withAction = false}) async {
  final shell = tester.element(find.byType(DesktopShell));
  showAppSnackBar(
    shell,
    'Đã thêm 3 bài vào playlist “Road trip”.',
    actionLabel: withAction ? 'Hoàn tác' : null,
    onAction: withAction ? () {} : null,
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
  // The SnackBar widget includes its margin; the surface is what is seen.
  return tester.getRect(
    find
        .descendant(of: find.byType(SnackBar), matching: find.byType(Material))
        .first,
  );
}

Rect _rectOf(WidgetTester tester, Finder f) => tester.getRect(f.first);

void _expectClear(Rect notice, Rect other, String what) {
  expect(
    notice.overlaps(other),
    isFalse,
    reason: 'notice $notice lies over $what $other',
  );
}

void main() {
  for (final width in [1200.0, 1400.0, 1920.0]) {
    for (final song in [true, false]) {
      for (final panel in [false, true]) {
        testWidgets('notice clears the player bar, sidebar and panel: '
            '$width wide, song $song, panel $panel', (tester) async {
          final host = await pumpDesktopShell(
            tester,
            size: Size(width, 800),
            play: song,
          );
          if (panel) {
            host.container
                .read(rightPanelProvider.notifier)
                .show(RightPanelKind.queue);
            await tester.pump();
            await tester.pump(const Duration(seconds: 1));
          }
          final notice = await _showNotice(tester, withAction: true);
          final sidebar = _rectOf(
            tester,
            find.byKey(const ValueKey('sidebar')),
          );
          if (song) {
            _expectClear(
              notice,
              _rectOf(tester, find.byType(PlayerBar)),
              'the player bar',
            );
          } else {
            expect(find.byType(PlayerBar), findsNothing);
            expect(notice.bottom, 800 - desktopSnackBarGap);
          }
          _expectClear(notice, sidebar, 'the sidebar');
          final right = panel ? rightPanelWidth : 0.0;
          expect(notice.left, greaterThanOrEqualTo(sidebar.right));
          expect(notice.right, lessThanOrEqualTo(width - right));
          expect(notice.width, lessThanOrEqualTo(desktopSnackBarMaxWidth));
          // Centred over the page area.
          final area = (sidebar.right + width - right) / 2;
          expect(notice.center.dx, closeTo(area, 1));
        });
      }
    }
  }

  testWidgets('notice shrinks in a narrow page area and at 200 % text', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    final host = await pumpDesktopShell(tester, size: const Size(1000, 800));
    host.container.read(rightPanelProvider.notifier).show(RightPanelKind.queue);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final notice = await _showNotice(tester, withAction: true);
    final sidebar = _rectOf(tester, find.byKey(const ValueKey('sidebar')));
    _expectClear(notice, _rectOf(tester, find.byType(PlayerBar)), 'player bar');
    expect(notice.left, greaterThanOrEqualTo(sidebar.right));
    expect(notice.right, lessThanOrEqualTo(1000 - rightPanelWidth));
    expect(notice.width, lessThan(desktopSnackBarMaxWidth));
  });

  testWidgets('notice stands above the selection bar', (tester) async {
    final host = await pumpDesktopShell(tester, size: const Size(1400, 800));
    host.container
        .read(librarySelectionProvider.notifier)
        .toggle(host.h.tracks.first);
    await tester.pump();
    final notice = await _showNotice(tester);
    _expectClear(
      notice,
      _rectOf(tester, find.byType(SelectionPanel)),
      'the selection bar',
    );
    _expectClear(notice, _rectOf(tester, find.byType(PlayerBar)), 'player bar');
    host.container.read(librarySelectionProvider.notifier).clear();
    await tester.pump();
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('over Now Playing the notice keeps off the track column', (
    tester,
  ) async {
    final host = await pumpDesktopShell(tester, size: const Size(1400, 800));
    host.container.read(nowPlayingPanelProvider.notifier).open();
    await tester.pump();
    await settleSlide(tester);
    expect(host.container.read(nowPlayingPanelProvider).covered, isTrue);
    final notice = await _showNotice(tester, withAction: true);
    _expectClear(
      notice,
      _rectOf(tester, find.byType(DesktopTrackColumn)),
      'the track column',
    );
    expect(notice.right, lessThanOrEqualTo(1400));
  });

  for (final mode in [
    NowPlayingViewMode.lyricsOnly,
    NowPlayingViewMode.coverOnly,
  ]) {
    for (final (width, height) in [
      (1200.0, 800.0),
      (1280.0, 800.0),
      (1920.0, 1080.0),
      // Tall: the width holds the cover back and the block stands centred
      // with room under it.
      (1200.0, 1800.0),
    ]) {
      for (final chat in [false, true]) {
        for (final scale in [1.0, 2.0]) {
          // 200 % text only at the narrow sizes: the widest window adds
          // nothing there.
          if (scale == 2 && width == 1280) continue;
          testWidgets(
            'over $mode the notice keeps off the controls: $width wide, '
            'chat $chat, text $scale',
            (tester) async {
              tester.platformDispatcher.textScaleFactorTestValue = scale;
              addTearDown(tester.platformDispatcher.clearAllTestValues);
              final host = await pumpDesktopShell(
                tester,
                size: Size(width, height),
                withChat: chat,
              );
              host.container.read(nowPlayingPanelProvider.notifier).open();
              await tester.pump();
              await settleSlide(tester);
              host.container
                  .read(nowPlayingViewModeProvider.notifier)
                  .show(mode);
              await tester.pump();
              await tester.pump(const Duration(milliseconds: 400));
              final notice = await _showNotice(tester, withAction: true);
              final controls = mode == NowPlayingViewMode.lyricsOnly
                  ? [find.byType(KNowPlayingStrip)]
                  : [
                      find.byType(KTransportRow),
                      find.byType(NowPlayingSeekSlot),
                      find.byType(KTimeRow),
                    ];
              for (final f in controls) {
                expect(f, findsOneWidget);
                _expectClear(
                  notice,
                  _rectOf(tester, f),
                  f.describeMatch(Plurality.one),
                );
              }
              if (mode == NowPlayingViewMode.coverOnly) {
                // Right above the band, also where the block has room below.
                final band = _rectOf(tester, find.byType(NowPlayingSeekSlot));
                expect(
                  band.top - notice.bottom,
                  moreOrLessEquals(desktopSnackBarGap, epsilon: 1),
                );
              }
            },
          );
        }
      }
    }
  }
}
