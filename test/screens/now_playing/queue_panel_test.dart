import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/src/library/state/browse/selection_providers.dart';
import 'package:hilody/src/library/state/favorites_providers.dart';
import 'package:hilody/src/library/ui/selection/selection_bar.dart';
import 'package:hilody/src/library/ui/selection/selection_panel.dart';
import 'package:hilody/src/library/ui/songs/song_tile.dart';
import 'package:hilody/src/playback/ui/queue/queue_actions.dart';
import 'package:hilody/src/playback/ui/queue/queue_header.dart';
import 'package:hilody/src/playback/ui/queue/queue_locate_button.dart';
import 'package:hilody/src/playback/ui/queue/queue_row.dart';
import 'package:hilody/src/screens/now_playing/ui/queue_host.dart';
import 'package:hilody/src/screens/now_playing/ui/queue_panel.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../playback/support/controller_harness.dart' show ctx;
import '../../playback/support/ui_host.dart';
import '../../playback/ui/queue/queue_test_support.dart' show rowExtent;
import '../../support/async_settle.dart';
import '../../support/fake_favorites.dart';
import '../../support/icon_button_finders.dart';

Future<void> _toggleHeart(WidgetTester tester, UiHost host) async {
  expect(byIconButton('Remove from favorites'), findsNothing);
  await host.tap(tester, byIconButton('Add to favorites').first);
  expect(byIconButton('Remove from favorites'), findsOneWidget);
  await host.tap(tester, byIconButton('Remove from favorites'));
  expect(byIconButton('Remove from favorites'), findsNothing);
}

Future<void> _failingToggle(
  WidgetTester tester,
  QueueHost hostKind,
  Size size,
) async {
  final host = await pumpWithPlayer(
    tester,
    QueuePanel(host: hostKind),
    size: size,
    overrides: [
      favoritesControllerProvider.overrideWithValue(
        FakeFavorites.recording()..failure = StateError('write failed'),
      ),
    ],
  );
  await host.tap(tester, byIconButton('Add to favorites').first);
  await tester.pump(const Duration(milliseconds: 500));
  expect(find.text('Could not change favorites'), findsOneWidget);
}

void main() {
  group('sheet host', () {
    testWidgets('head: title and counts, Save, more, close', (tester) async {
      var closed = 0;
      await pumpWithPlayer(
        tester,
        QueuePanel(host: QueueHost.sheet, onClose: () => closed++),
      );
      expect(find.text('Queue'), findsOneWidget);
      expect(find.textContaining('1/6'), findsOneWidget);
      final save = tester.widget<KIconButton>(byIconButton('Save as playlist'));
      expect(save.onPressed, isNotNull);
      // Rows carry a ⋮ with the same tooltip: look inside the head menu only.
      expect(
        find.descendant(
          of: find.byType(QueueMoreMenu),
          matching: byIconButton('More'),
        ),
        findsOneWidget,
      );
      await tester.tap(find.byIcon(KIcons.collapse));
      expect(closed, 1);
    });

    testWidgets(
      'floating pill holds Shuffle, Add tracks and Clean up, centred and level with locate',
      (tester) async {
        // A gesture bar: pill and locate both sit above it.
        tester.view.viewPadding = const FakeViewPadding(bottom: 24);
        tester.view.padding = const FakeViewPadding(bottom: 24);
        final host = await pumpWithPlayer(
          tester,
          const QueuePanel(host: QueueHost.sheet),
          size: const Size(360, 800),
          play: false,
        );
        await host.run(
          tester,
          () => host.h.c.playTracks([
            for (var i = 0; i < 24; i++)
              host.h.tracks[i % host.h.tracks.length],
          ], context: ctx),
        );
        await settleIo(tester);

        final pill = find.ancestor(
          of: find.byType(QueueActions),
          matching: find.byType(KFloatingBlock),
        );
        expect(pill, findsOneWidget);
        for (final icon in [
          KIcons.shuffle,
          KIcons.libraryAdd,
          KIcons.cleaning,
        ]) {
          expect(
            find.descendant(of: pill, matching: find.byIcon(icon)),
            findsOneWidget,
            reason: '$icon',
          );
        }
        // Save is in the head, once, not in the pill.
        expect(find.byIcon(KIcons.playlistAdd), findsOneWidget);
        expect(
          find.descendant(of: pill, matching: find.byIcon(KIcons.playlistAdd)),
          findsNothing,
        );
        for (final tip in ['Shuffle', 'Add tracks · Coming soon', 'Clean up']) {
          expect(
            tester.getSize(byIconButton(tip)),
            const Size(48, 48),
            reason: tip,
          );
        }
        final panelRect = tester.getRect(find.byType(QueuePanel));
        final pillRect = tester.getRect(pill);
        expect(pillRect.center.dx, closeTo(panelRect.center.dx, 1));
        expect(pillRect.bottom, closeTo(800 - 24 - KSpace.x4, 1));

        // Scroll far from current (row 0) so the locate button appears.
        final scroll = tester.state<ScrollableState>(
          find.byType(Scrollable).first,
        );
        scroll.position.jumpTo(scroll.position.maxScrollExtent);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        final locate = find.byTooltip('Go to current track');
        expect(locate, findsOneWidget);
        final locateRect = tester.getRect(find.byType(QueueLocateButton));
        expect(locateRect.bottom, closeTo(pillRect.bottom, 1));
        expect(pillRect.overlaps(locateRect), isFalse);
      },
    );

    testWidgets(
      'selecting swaps the pill for the selection panel and lifts locate above it',
      (tester) async {
        final host = await pumpWithPlayer(
          tester,
          const QueuePanel(host: QueueHost.sheet),
          size: const Size(360, 800),
          play: false,
          routes: const <RouteBase>[],
        );
        await host.run(
          tester,
          () => host.h.c.playTracks([
            for (var i = 0; i < 24; i++)
              host.h.tracks[i % host.h.tracks.length],
          ], context: ctx),
        );
        await settleIo(tester);

        final scroll = tester.state<ScrollableState>(
          find.byType(Scrollable).first,
        );
        scroll.position.jumpTo(scroll.position.maxScrollExtent);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byType(QueueActions), findsOneWidget);
        expect(find.byType(LibrarySelectionBar), findsNothing);
        expect(find.byTooltip('Go to current track'), findsOneWidget);

        // Select a visible row via long press.
        await tester.longPress(find.byType(QueueRow).first);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.byType(QueueActions), findsNothing);
        expect(find.byType(LibrarySelectionBar), findsOneWidget);
        expect(find.byType(SelectionPanel), findsOneWidget);
        final panelRect = tester.getRect(find.byType(SelectionPanel));
        final locateRect = tester.getRect(find.byType(QueueLocateButton));
        expect(locateRect.bottom, lessThanOrEqualTo(panelRect.top));

        // Clear selection: pill returns.
        host.container.read(librarySelectionProvider.notifier).clear();
        await tester.pump();
        await tester.pump(const Duration(seconds: 3));
        expect(find.byType(LibrarySelectionBar), findsNothing);
        expect(find.byType(QueueActions), findsOneWidget);
        expect(
          find.ancestor(
            of: find.byType(QueueActions),
            matching: find.byType(KFloatingBlock),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets('rows are mobile rows with the library ♥', (tester) async {
      await pumpWithPlayer(tester, const QueuePanel(host: QueueHost.sheet));
      expect(tester.getSize(find.byType(QueueRow).first).height, rowExtent());
      expect(find.byType(SongFavoriteButton), findsWidgets);
    });

    testWidgets('the ♥ toggles the favorite', (tester) async {
      final host = await pumpWithPlayer(
        tester,
        const QueuePanel(host: QueueHost.sheet),
      );
      await _toggleHeart(tester, host);
    });

    testWidgets('a failing toggle shows the toast above the pill', (
      tester,
    ) async {
      // Mount without an outer Scaffold (as QueueStage and showChatQueueSheet
      // do) so QueuePanel's own Scaffold owns the SnackBar, with a gesture bar.
      tester.view.viewPadding = const FakeViewPadding(bottom: 24);
      tester.view.padding = const FakeViewPadding(bottom: 24);
      final host = await pumpWithPlayer(
        tester,
        const SizedBox.shrink(),
        size: const Size(360, 800),
        routes: [
          GoRoute(
            path: '/q',
            builder: (_, _) => const QueuePanel(host: QueueHost.sheet),
          ),
        ],
        overrides: [
          favoritesControllerProvider.overrideWithValue(
            FakeFavorites.recording()..failure = StateError('write failed'),
          ),
        ],
      );
      host.router!.go('/q');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await settleIo(tester);

      await host.tap(tester, byIconButton('Add to favorites').first);
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Could not change favorites'), findsOneWidget);
      final pill = tester.getRect(
        find.ancestor(
          of: find.byType(QueueActions),
          matching: find.byType(KFloatingBlock),
        ),
      );
      final snack = tester.getRect(
        find
            .descendant(
              of: find.byType(SnackBar),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(snack.bottom, lessThanOrEqualTo(pill.top));
      expect(pill.top - snack.bottom, closeTo(KSpace.x2, 1));
    });
  });

  group('panel host', () {
    Future<UiHost> pump(WidgetTester tester) async {
      final host = await pumpWithPlayer(
        tester,
        const QueuePanel(host: QueueHost.panel),
        size: const Size(900, 800),
        play: false,
      );
      // Durations first, so the rows load them with their infos.
      await host.run(tester, () async {
        await host.h.db.customStatement(
          'UPDATE tracks SET duration_ms = 200000',
        );
        await host.h.play();
      });
      await settleIo(tester);
      return host;
    }

    testWidgets('head: counts left, four actions and more on the right', (
      tester,
    ) async {
      await pump(tester);
      expect(find.textContaining('6 tracks · '), findsOneWidget);
      for (final icon in [
        KIcons.shuffle,
        KIcons.libraryAdd,
        KIcons.cleaning,
        KIcons.playlistAdd,
        KIcons.moreVert,
      ]) {
        expect(find.byIcon(icon), findsWidgets, reason: '$icon');
      }
      final counts = tester.getTopLeft(find.textContaining('6 tracks')).dx;
      final shuffle = tester.getTopLeft(find.byIcon(KIcons.shuffle)).dx;
      expect(counts, lessThan(shuffle));
      expect(find.byIcon(KIcons.collapse), findsNothing);
    });

    testWidgets('rows are desktop rows with duration over ♥ and a menu', (
      tester,
    ) async {
      await pump(tester);
      expect(tester.getSize(find.byType(QueueRow).first).height, rowExtent());
      expect(find.byType(SongFavoriteButton), findsWidgets);
      final row = find.byType(QueueRow).first;
      final time = tester.getRect(
        find.descendant(
          of: row,
          matching: find.byWidgetPredicate(
            (w) => w is Text && RegExp(r'^\d+:\d\d$').hasMatch(w.data ?? ''),
          ),
        ),
      );
      final heart = tester.getRect(
        find.descendant(of: row, matching: find.byIcon(KIcons.heart)),
      );
      expect(time.bottom, lessThanOrEqualTo(heart.top + 1));
      expect(
        find.descendant(of: row, matching: find.byIcon(KIcons.moreVert)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: row, matching: find.byIcon(KIcons.dragHandle)),
        findsOneWidget,
      );
    });

    testWidgets('the ♥ toggles the favorite', (tester) async {
      await _toggleHeart(tester, await pump(tester));
    });

    testWidgets('a failing toggle shows the toast', (tester) async {
      await _failingToggle(tester, QueueHost.panel, const Size(900, 800));
    });

    testWidgets('the cleanup dropdown opens downward', (tester) async {
      await pump(tester);
      final button = tester.getRect(byIconButton('Clean up'));
      await tester.tap(byIconButton('Clean up'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        tester.getTopLeft(find.text('Remove from queue').first).dy,
        greaterThanOrEqualTo(button.bottom - 1),
      );
    });
  });
}
