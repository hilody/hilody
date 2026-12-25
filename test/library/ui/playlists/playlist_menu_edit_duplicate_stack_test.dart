import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/ui/playlists/menu/playlist_menu.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

import 'support/playlist_ui_harness.dart';

const _mobileWidth = 400.0;
const _desktopWidth = 1300.0;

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

Future<void> _openPlaylistMenu(
  WidgetTester t,
  PlaylistUiHarness h,
  String uid,
) async {
  final l10n = h.l10n(t);
  unawaited(h.launch(t, (c) => openPlaylistMenu(c, uid, onOwnPage: false)));
  await pumpLiveUntil(
    t,
    () => find.text(l10n.libraryMenuAdvanced).evaluate().isNotEmpty,
    what: 'playlist menu',
  );
  await t.pumpAndSettle();
}

Future<void> _openPlaylistMenuAdvanced(
  WidgetTester t,
  PlaylistUiHarness h,
  String uid,
) async {
  final l10n = h.l10n(t);
  await _openPlaylistMenu(t, h, uid);
  await t.ensureVisible(find.text(l10n.libraryMenuAdvanced));
  await t.pumpAndSettle();
  await t.tap(find.text(l10n.libraryMenuAdvanced));
  await t.pumpAndSettle();
  await pumpLiveUntil(
    t,
    () => find.text(l10n.playlistMenuDuplicate).evaluate().isNotEmpty,
    what: 'playlist Advanced sub-menu',
  );
}

void main() {
  setUpAll(() => initializeDateFormatting('en'));

  uiTest(
    'mobile: Edit playlist, in the main menu, opens fullscreen over it; Cancel/Back returns, Save closes all',
    (t) async {
      final h = await PlaylistUiHarness.pump(t, width: _mobileWidth);
      final l10n = h.l10n(t);
      final uid = (await t.runAsync(
        () =>
            h.fixture.repo.createPlaylist(name: 'Road Trip', tracks: const []),
      ))!;

      await _openPlaylistMenu(t, h, uid);
      final sheets = find.byType(BottomSheet);
      expect(sheets, findsOneWidget);

      // Open Edit playlist: menu stays underneath the fullscreen form.
      await t.tap(find.text(l10n.playlistMenuEdit));
      await t.pumpAndSettle();
      expect(find.widgetWithText(TextField, 'Road Trip'), findsOneWidget);
      expect(find.byType(BottomSheet, skipOffstage: false), findsOneWidget);

      // Back closes only Edit playlist, returning to the menu.
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(sheets, findsOneWidget);
      expect(find.text(l10n.playlistMenuEdit), findsOneWidget);

      // Reopen Edit playlist, rename and Save: closes Edit AND the menu stack.
      await t.tap(find.text(l10n.playlistMenuEdit));
      await t.pumpAndSettle();
      await t.enterText(
        find.widgetWithText(TextField, 'Road Trip'),
        'Night Drive',
      );
      await t.pump();
      await t.tap(find.text(l10n.playlistSave));
      await pumpLiveUntil(
        t,
        () => find.byType(BottomSheet).evaluate().isEmpty,
        what: 'menu closed after Edit playlist save',
      );
      await t.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(sheets, findsNothing);
      final updated = (await t.runAsync(
        () => h.fixture.repo.loadPlaylist(uid),
      ))!;
      expect(updated.summary.name, 'Night Drive');
    },
  );

  uiTest(
    'mobile: Duplicate playlist stacks centered dialog over Advanced sheet with 1 scrim and parent recede; Cancel returns, Confirm closes all',
    (t) async {
      final h = await PlaylistUiHarness.pump(t, width: _mobileWidth);
      final l10n = h.l10n(t);
      final uid = (await t.runAsync(
        () => h.fixture.repo.createPlaylist(name: 'Focus', tracks: const []),
      ))!;

      await _openPlaylistMenuAdvanced(t, h, uid);
      final sheets = find.byType(BottomSheet);
      expect(sheets, findsNWidgets(2));
      final advWidthBefore = t.getRect(sheets.at(1)).width;

      // Open Duplicate playlist: centered Dialog over Advanced sheet, 1 dim barrier,
      // Advanced recedes 90%, root menu fades out.
      await t.tap(find.text(l10n.playlistMenuDuplicate));
      await t.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      expect(sheets, findsNWidgets(2));
      expect(_dimBarriers(t), hasLength(1));
      expect(
        t.getRect(sheets.at(1)).width,
        closeTo(advWidthBefore * KModal.sheetRecedeScale, 0.5),
      );
      expect(_sheetOpacity(t, sheets.at(0)), closeTo(0.0, 0.01));

      // Cancel closes only Duplicate dialog back to Advanced sheet.
      await t.tap(find.text(l10n.playlistCancel));
      await t.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(sheets, findsNWidgets(2));
      expect(t.getRect(sheets.at(1)).width, closeTo(advWidthBefore, 0.5));
      expect(_sheetOpacity(t, sheets.at(0)), closeTo(1.0, 0.01));

      // Reopen Duplicate and confirm: closes dialog AND both menu sheets.
      await t.tap(find.text(l10n.playlistMenuDuplicate));
      await t.pumpAndSettle();
      await t.tap(find.text(l10n.plScreensDuplicateConfirm));
      await pumpLiveUntil(
        t,
        () => find.byType(BottomSheet).evaluate().isEmpty,
        what: 'menu closed after Duplicate playlist confirm',
      );
      await t.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(sheets, findsNothing);
      expect(await storedPlaylists(t, h), hasLength(2));
    },
  );

  uiTest(
    'desktop: Edit and Duplicate stack Type B over menu; Esc/Cancel returns, Save/Confirm closes both',
    (t) async {
      final h = await PlaylistUiHarness.pump(t, width: _desktopWidth);
      final l10n = h.l10n(t);
      final uid = (await t.runAsync(
        () => h.fixture.repo.createPlaylist(name: 'Desk', tracks: const []),
      ))!;

      await _openPlaylistMenu(t, h, uid);
      expect(_dimBarriers(t), hasLength(1));

      // 1. Edit playlist: Type B stacked dialog over menu.
      await t.tap(find.text(l10n.playlistMenuEdit));
      await t.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.widgetWithText(TextField, 'Desk'), findsOneWidget);
      expect(_dimBarriers(t), hasLength(1));

      // Esc closes only Edit dialog, menu stays open.
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text(l10n.playlistMenuEdit), findsOneWidget);

      // 2. Duplicate playlist: Type B stacked dialog over menu; Confirm closes both.
      await t.ensureVisible(find.text(l10n.libraryMenuAdvanced));
      await t.pumpAndSettle();
      await t.tap(find.text(l10n.libraryMenuAdvanced));
      await t.pumpAndSettle();
      await t.tap(find.text(l10n.playlistMenuDuplicate));
      await t.pumpAndSettle();
      expect(find.text(l10n.plScreensDuplicateConfirm), findsOneWidget);
      expect(_dimBarriers(t), hasLength(1));

      await t.tap(find.text(l10n.plScreensDuplicateConfirm));
      await pumpLiveUntil(
        t,
        () => find.text(l10n.playlistMenuDuplicate).evaluate().isEmpty,
        what: 'desktop menu closed after Duplicate confirm',
      );
      await t.pumpAndSettle();
      expect(await storedPlaylists(t, h), hasLength(2));
    },
  );
}
