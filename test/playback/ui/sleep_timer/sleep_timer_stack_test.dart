import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/state/sleep_timer_provider.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../screens/now_playing/support/song_menu_pump.dart';
import '../../../shell/support/player_panel_harness.dart';
import '../../../support/async_settle.dart';
import '../../../support/icon_button_finders.dart';
import 'sleep_timer_modal_host.dart';

const _desktop = Size(1300, 800);

List<ModalBarrier> _dimBarriers(WidgetTester tester) => tester
    .widgetList<ModalBarrier>(find.byType(ModalBarrier))
    .where((b) => (b.color?.a ?? 0) > 0.01)
    .toList();

double _sheetOpacity(WidgetTester tester, Finder sheetFinder) {
  final opacities = tester.widgetList<Opacity>(
    find.ancestor(of: sheetFinder, matching: find.byType(Opacity)),
  );
  return opacities.fold<double>(1.0, (acc, o) => acc * o.opacity);
}

void main() {
  testWidgets(
    'mobile: Tuỳ chỉnh stacks over tiles with Mochy recede and 1 scrim; Back, swipe, ‹, and Huỷ close only child',
    (tester) async {
      await pumpSleepModal(tester);
      await openSleepModal(tester);

      final sheets = find.byType(BottomSheet);
      expect(sheets, findsOneWidget);
      final rootWidth = tester.getRect(sheets.first).width;

      // Open Custom from "Tuỳ chỉnh".
      await tapVisible(tester, find.text('Tuỳ chỉnh'));
      expect(sheets, findsNWidgets(2));
      expect(_dimBarriers(tester), hasLength(1));
      expect(
        tester.getRect(sheets.at(0)).width,
        closeTo(rootWidth * KModal.sheetRecedeScale, 0.5),
      );
      expect(find.byType(KSheetBackHeader), findsOneWidget);

      // 1. Back closes only Custom.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(sheets, findsOneWidget);
      expect(find.text('Chạm một mục là bắt đầu ngay.'), findsOneWidget);
      expect(tester.getRect(sheets.at(0)).width, closeTo(rootWidth, 0.5));

      // 2. ‹ header closes only Custom.
      await tapVisible(tester, find.text('Tuỳ chỉnh'));
      expect(sheets, findsNWidgets(2));
      await tester.tap(backButton);
      await tester.pumpAndSettle();
      expect(sheets, findsOneWidget);

      // 3. Swipe down closes only Custom.
      await tapVisible(tester, find.text('Tuỳ chỉnh'));
      expect(sheets, findsNWidgets(2));
      final topCenter = tester.getRect(sheets.last).topCenter;
      await tester.flingFrom(
        topCenter + const Offset(0, 12),
        const Offset(0, 350),
        1000,
      );
      await tester.pumpAndSettle();
      expect(sheets, findsOneWidget);

      // 4. Huỷ closes only Custom.
      await tapVisible(tester, find.text('Tuỳ chỉnh'));
      expect(sheets, findsNWidgets(2));
      await tapVisible(tester, find.text('Huỷ'));
      expect(sheets, findsOneWidget);
      expect(find.text('Chạm một mục là bắt đầu ngay.'), findsOneWidget);
    },
  );

  testWidgets(
    'mobile: Sau số bài stacks over tiles; Bắt đầu starts and closes both',
    (tester) async {
      final host = await pumpSleepModal(tester);
      await openSleepModal(tester);

      final sheets = find.byType(BottomSheet);
      final rootWidth = tester.getRect(sheets.first).width;

      await tapVisible(tester, find.text('Sau số bài'));
      expect(sheets, findsNWidgets(2));
      expect(_dimBarriers(tester), hasLength(1));
      expect(
        tester.getRect(sheets.at(0)).width,
        closeTo(rootWidth * KModal.sheetRecedeScale, 0.5),
      );

      await tapVisible(tester, find.text('Bắt đầu'));
      expect(host.timer.calls, ['startTracks:3']);
      expect(sheets, findsNothing);
      expect(modalOpen, findsNothing);
    },
  );

  testWidgets(
    'mobile: running (minutes) › Đổi… stacks custom over running; swipe/‹ return, Bắt đầu closes both',
    (tester) async {
      final host = await pumpSleepModal(tester, initial: runningMinutes());
      await openSleepModal(tester);

      final sheets = find.byType(BottomSheet);
      final rootWidth = tester.getRect(sheets.first).width;

      await tapVisible(tester, find.text('Đổi…'));
      expect(sheets, findsNWidgets(2));
      expect(_dimBarriers(tester), hasLength(1));
      expect(
        tester.getRect(sheets.at(0)).width,
        closeTo(rootWidth * KModal.sheetRecedeScale, 0.5),
      );
      expect(find.byType(KSheetBackHeader), findsOneWidget);

      // ‹ returns to running screen.
      await tester.tap(backButton);
      await tester.pumpAndSettle();
      expect(sheets, findsOneWidget);
      expect(find.text('Tắt hẹn giờ'), findsOneWidget);

      // Reopen via Đổi… and press Bắt đầu: closes both.
      await tapVisible(tester, find.text('Đổi…'));
      expect(sheets, findsNWidgets(2));
      await tapVisible(tester, find.text('Bắt đầu'));
      expect(host.timer.calls, ['startMinutes:24']);
      expect(sheets, findsNothing);
      expect(modalOpen, findsNothing);
    },
  );

  testWidgets(
    'mobile: running (end-of-queue) › Đổi… stacks tiles over running; ‹ returns, picking a tile closes both',
    (tester) async {
      final host = await pumpSleepModal(
        tester,
        initial: runningEndOf(SleepTimerMode.endOfQueue),
      );
      await openSleepModal(tester);

      final sheets = find.byType(BottomSheet);
      final rootWidth = tester.getRect(sheets.first).width;

      await tapVisible(tester, find.text('Đổi…'));
      expect(sheets, findsNWidgets(2));
      expect(_dimBarriers(tester), hasLength(1));
      expect(
        tester.getRect(sheets.at(0)).width,
        closeTo(rootWidth * KModal.sheetRecedeScale, 0.5),
      );
      expect(find.byType(KSheetBackHeader), findsOneWidget);

      await tester.tap(backButton);
      await tester.pumpAndSettle();
      expect(sheets, findsOneWidget);
      expect(find.text('Tắt hẹn giờ'), findsOneWidget);

      await tapVisible(tester, find.text('Đổi…'));
      await tapVisible(tester, find.text('30 phút'));
      expect(host.timer.calls, ['startMinutes:30']);
      expect(sheets, findsNothing);
      expect(modalOpen, findsNothing);
    },
  );

  testWidgets(
    'desktop: Type B dialog stacking; Esc and ‹ return focus to the button that opened child',
    (tester) async {
      final host = await pumpSleepModal(tester, size: _desktop);
      await openSleepModal(tester);

      final dialogs = find.byType(Dialog);
      expect(dialogs, findsOneWidget);
      final rootWidth = tester.getRect(dialogs.first).width;

      // 1. Tiles › Tuỳ chỉnh -> Esc returns focus to Tuỳ chỉnh tile.
      await tapVisible(tester, find.text('Tuỳ chỉnh'));
      expect(dialogs, findsNWidgets(2));
      expect(_dimBarriers(tester), hasLength(1));
      expect(
        tester.getRect(dialogs.at(0)).width,
        closeTo(rootWidth * KModal.dialogRecedeScale, 1.0),
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(dialogs, findsOneWidget);
      expect(focusedWithin(tester, holding(KStartTile, 'Tuỳ chỉnh')), isTrue);

      // 2. Tiles › Sau số bài -> ‹ returns focus to Sau số bài row.
      await tapVisible(tester, find.text('Sau số bài'));
      expect(dialogs, findsNWidgets(2));
      await tester.tap(backButton);
      await tester.pumpAndSettle();
      expect(dialogs, findsOneWidget);
      expect(
        focusedWithin(tester, holding(SelectionRow, 'Sau số bài')),
        isTrue,
      );

      // Second Esc closes tiles and returns focus to opener.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(dialogs, findsNothing);
      expect(host.opener.hasFocus, isTrue);

      // 3. Running › Đổi… -> Esc returns focus to Đổi… button.
      host.timer.set(runningMinutes());
      await openSleepModal(tester);
      await tapVisible(tester, find.text('Đổi…'));
      expect(dialogs, findsNWidgets(2));
      expect(_dimBarriers(tester), hasLength(1));

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(dialogs, findsOneWidget);
      expect(focusedWithin(tester, holding(KModalButton, 'Đổi…')), isTrue);
    },
  );

  testWidgets(
    '3-level mobile chain: ⋮ Now Playing → Sleep timer → Custom fades menu, recedes tiles, Bắt đầu closes all 3',
    (tester) async {
      final host = await pumpPlayerPanel(
        tester,
        shellBody: const Text('home'),
        size: const Size(390, 900),
        play: true,
        overrides: [
          sleepTimerProvider.overrideWith(FakeSleepTimer.new),
          ...sleepEstimates(),
        ],
      );
      await tester.pump();
      await settleIo(tester);
      await openNowPlaying(tester);
      await tester.tap(byIconButton('More').first);
      await menuLoads(tester);

      final sheets = find.byType(BottomSheet);
      expect(sheets, findsOneWidget);

      await tester.tap(
        find.descendant(
          of: find.byType(KMenuActionBar),
          matching: find.text('Sleep'),
        ),
      );
      await tester.pumpAndSettle();
      expect(sheets, findsNWidgets(2));
      final tilesWidth = tester.getRect(sheets.at(1)).width;

      await tapVisible(tester, find.text('Custom'));
      expect(sheets, findsNWidgets(3));
      expect(_dimBarriers(tester), hasLength(1));
      // Level 0 (menu) faded out completely; Level 1 (tiles) receded 90%.
      expect(_sheetOpacity(tester, sheets.at(0)), closeTo(0.0, 0.01));
      expect(
        tester.getRect(sheets.at(1)).width,
        closeTo(tilesWidth * KModal.sheetRecedeScale, 0.5),
      );
      expect(_sheetOpacity(tester, sheets.at(1)), closeTo(1.0, 0.01));

      // ‹ returns to tiles; menu reappears receded behind tiles.
      await tester.tap(backButton);
      await tester.pumpAndSettle();
      expect(sheets, findsNWidgets(2));
      expect(_sheetOpacity(tester, sheets.at(0)), closeTo(1.0, 0.01));

      // Reopen Custom and Start: closes all 3 sheets back to Now Playing.
      await tapVisible(tester, find.text('Custom'));
      expect(sheets, findsNWidgets(3));
      await tapVisible(tester, find.text('Start'));
      expect(sheets, findsNothing);
      expect(find.byType(MobileNowPlaying), findsOneWidget);
      expect(
        (host.container.read(
          sleepTimerProvider.notifier,
        ) as FakeSleepTimer).calls,
        ['startMinutes:45'],
      );
    },
  );
}
