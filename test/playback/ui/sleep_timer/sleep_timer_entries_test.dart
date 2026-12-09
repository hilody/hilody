import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/playback/state/sleep_timer_provider.dart';
import 'package:kanaru/src/playback/ui/sleep_timer/sleep_timer_entries.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/ui_host.dart';
import 'sleep_timer_modal_host.dart';

const _desktop = Size(1300, 800);

/// Entries on a desktop-size window.
class _Host {
  late UiHost ui;
  int shellEscapes = 0;
  int parentBuilds = 0;

  /// Whether the desktop entry is in the tree (a narrowing bar drops it).
  final entryShown = ValueNotifier<bool>(true);

  FakeSleepTimer get timer =>
      ui.container.read(sleepTimerProvider.notifier) as FakeSleepTimer;
}

Future<_Host> _pump(
  WidgetTester tester, {
  bool play = true,
  bool tile = false,
  SleepTimerOpener? opener,
}) async {
  final host = _Host();
  addTearDown(host.entryShown.dispose);
  host.ui = await pumpWithPlayer(
    tester,
    CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            host.shellEscapes++,
      },
      child: Builder(
        builder: (context) {
          host.parentBuilds++;
          return Row(
            children: [
              ValueListenableBuilder<bool>(
                valueListenable: host.entryShown,
                builder: (_, shown, _) => shown
                    ? SleepTimerDesktopEntry(opener: opener)
                    : const SizedBox(),
              ),
              if (tile) const SizedBox(width: 160, child: SleepTimerTile()),
            ],
          );
        },
      ),
    ),
    play: play,
    size: _desktop,
    overrides: [
      sleepTimerProvider.overrideWith(FakeSleepTimer.new),
      ...sleepEstimates(),
    ],
  );
  return host;
}

Finder get _pill => find.byType(KPill);
Finder get _icon => find.byWidgetPredicate(
  (w) => w is KIconButton && w.icon == KIcons.sleepTimer,
);
Finder get _modal => find.byType(KStartArea);
Finder get _dot => find.byType(KDotIcon);
Finder get _tile => find.byType(KActionTile);
Finder _inTile(String text) =>
    find.descendant(of: _tile, matching: find.text(text));

FocusNode _pillNode(WidgetTester tester) =>
    tester.widget<KPill>(_pill).focusNode!;

void main() {
  group('desktop entry', () {
    testWidgets('off: the icon says "Sleep timer"; no pill', (tester) async {
      await _pump(tester);
      final button = tester.widget<KIconButton>(_icon);
      expect(button.tooltip, 'Sleep timer');
      expect(button.onPressed, isNotNull);
      expect(_pill, findsNothing);
    });

    testWidgets('no track: no entry', (tester) async {
      await _pump(tester, play: false);
      expect(_icon, findsNothing);
      expect(_pill, findsNothing);
    });

    for (final (name, state, label, tooltip, spoken, held) in [
      (
        'minutes',
        runningMinutes(),
        '23:41',
        'Sleep timer: Sleep in 23:41',
        'Sleep timer: 24 minutes left',
        false,
      ),
      (
        'minutes, counting paused',
        runningMinutes(held: true),
        '23:41',
        'Sleep timer: Counting paused · 23:41 left',
        'Sleep timer: 24 minutes left (counting paused)',
        true,
      ),
      (
        'tracks',
        runningTracks(),
        '3 tracks',
        'Sleep timer: Pause after 3 tracks',
        'Sleep timer: 3 tracks left',
        false,
      ),
      (
        'end of track',
        runningEndOf(SleepTimerMode.endOfTrack),
        'Track',
        'Sleep timer: Pause at the end of this track',
        'Sleep timer: end of this track',
        false,
      ),
      (
        'end of album',
        runningEndOf(SleepTimerMode.endOfAlbum),
        'Album',
        'Sleep timer: Pause at the end of this album',
        'Sleep timer: end of this album',
        false,
      ),
      (
        'end of queue',
        runningEndOf(SleepTimerMode.endOfQueue),
        '7 tracks',
        'Sleep timer: Pause at the end of the queue, 7 tracks left',
        'Sleep timer: end of the queue, 7 tracks left',
        false,
      ),
    ]) {
      testWidgets('running, $name: label, seconds tooltip, minute semantics', (
        tester,
      ) async {
        final host = await _pump(tester);
        final handle = tester.ensureSemantics();
        host.timer.set(state);
        await tester.pump();
        expect(_icon, findsNothing);
        final pill = tester.widget<KPill>(_pill);
        expect(pill.label, label);
        expect(pill.tooltip, tooltip);
        expect(pill.semanticLabel, spoken);
        expect(pill.held, held);
        expect(find.bySemanticsLabel(spoken), findsOneWidget);
        handle.dispose();
      });
    }

    testWidgets('the pill keeps a width for the widest label of the run', (
      tester,
    ) async {
      final host = await _pump(tester);
      host.timer.set(runningMinutes());
      await tester.pump();
      expect(tester.widget<KPill>(_pill).reservedLabels, ['00:00']);
      host.timer.set(
        runningMinutes(remaining: const Duration(hours: 1, minutes: 5)),
      );
      await tester.pump();
      expect(tester.widget<KPill>(_pill).reservedLabels, ['0:00:00']);
      // 720 minutes read "12:00:00": two-digit hours need the wider box.
      host.timer.set(runningMinutes(remaining: const Duration(hours: 12)));
      await tester.pump();
      expect(tester.widget<KPill>(_pill).label, '12:00:00');
      expect(tester.widget<KPill>(_pill).reservedLabels, ['00:00:00']);
    });

    testWidgets('a tick changes the label; the rest of the screen is idle', (
      tester,
    ) async {
      final host = await _pump(tester);
      final handle = tester.ensureSemantics();
      host.timer.set(runningMinutes());
      await tester.pump();
      final builds = host.parentBuilds;
      for (var s = 40; s >= 38; s--) {
        host.timer.set(
          runningMinutes(remaining: Duration(minutes: 23, seconds: s)),
        );
        await tester.pump();
        expect(tester.widget<KPill>(_pill).label, '23:$s');
      }
      // Seconds change the text, minutes the spoken label.
      expect(find.bySemanticsLabel('Sleep timer: 24 minutes left'), findsOne);
      expect(host.parentBuilds, builds);
      handle.dispose();
    });

    testWidgets('the entry has the whole timer off and on again', (
      tester,
    ) async {
      final host = await _pump(tester);
      host.timer.set(runningMinutes());
      await tester.pump();
      host.timer.set(const SleepTimerState.off());
      await tester.pump();
      expect(_pill, findsNothing);
      expect(_icon, findsOneWidget);
    });
  });

  group('desktop entry focus', () {
    testWidgets('icon -> tile with Enter -> the pill has focus', (
      tester,
    ) async {
      final host = await _pump(tester);
      await tester.tap(_icon);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(host.timer.calls, ['startMinutes:45']);
      expect(_modal, findsNothing);
      expect(_pillNode(tester).hasPrimaryFocus, isTrue);
    });

    testWidgets('Tắt from the pill: the icon has focus', (tester) async {
      final host = await _pump(tester);
      host.timer.set(runningMinutes());
      await tester.pump();
      await tester.tap(_pill);
      await tester.pumpAndSettle();
      await tapVisible(tester, find.text('Turn off timer'));
      expect(host.timer.state.active, isFalse);
      expect(
        tester.widget<KIconButton>(_icon).focusNode!.hasPrimaryFocus,
        isTrue,
      );
    });

    testWidgets('Esc closes only the modal and returns to the pill', (
      tester,
    ) async {
      final host = await _pump(tester);
      host.timer.set(runningMinutes());
      await tester.pump();
      await tester.tap(_pill);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(_modal, findsNothing);
      expect(host.shellEscapes, 0);
      expect(_pillNode(tester).hasPrimaryFocus, isTrue);
    });

    testWidgets('the queue cleared while the modal is open: no error', (
      tester,
    ) async {
      final host = await _pump(tester);
      await tester.tap(_icon);
      await tester.pumpAndSettle();
      await host.ui.run(tester, host.ui.h.c.clearQueue);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(_modal, findsNothing);
      expect(_icon, findsNothing);
    });

    testWidgets(
      'the entry leaving the tree while the modal is open: no error',
      (tester) async {
        final host = await _pump(tester);
        await tester.tap(_icon);
        await tester.pumpAndSettle();
        // The bar narrows and drops the entry; the modal stays.
        host.entryShown.value = false;
        await tester.pumpAndSettle();
        expect(_modal, findsWidgets);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('a custom opener is used and its result awaited', (
      tester,
    ) async {
      final opened = <String>[];
      await _pump(
        tester,
        opener: (context, returnFocus) async {
          opened.add('open');
          await openSleepTimerModal(context, returnFocus);
          opened.add('closed');
        },
      );
      await tester.tap(_icon);
      await tester.pumpAndSettle();
      expect(opened, ['open']);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(opened, ['open', 'closed']);
    });
  });

  group('tile', () {
    testWidgets('always there: the timer icon and "Sleep" while off', (
      tester,
    ) async {
      await _pump(tester, tile: true);
      final tile = tester.widget<KActionTile>(_tile);
      expect(tile.icon, KIcons.sleepTimer);
      expect(tile.tooltip, 'Sleep timer');
      expect(tile.caption, 'Sleep');
      expect(_inTile('Sleep'), findsOneWidget);
      expect(tile.onPressed, isNotNull);
      expect(_dot, findsNothing);
    });

    testWidgets('no track: the tile stays, disabled', (tester) async {
      await _pump(tester, tile: true, play: false);
      expect(tester.widget<KActionTile>(_tile).onPressed, isNull);
    });

    testWidgets('minutes: a dot icon, the value as caption, held, tooltips', (
      tester,
    ) async {
      final host = await _pump(tester, tile: true);
      final handle = tester.ensureSemantics();
      host.timer.set(runningMinutes());
      await tester.pump();
      expect(tester.widget<KDotIcon>(_dot).held, isFalse);
      expect(tester.widget<KDotIcon>(_dot).icon, KIcons.sleepTimerActive);
      final tile = tester.widget<KActionTile>(_tile);
      expect(tile.caption, '23:41');
      expect(tile.active, isTrue);
      expect(tile.held, isFalse);
      expect(tile.tooltip, 'Sleep timer: 23:41 left');
      expect(tile.semanticLabel, 'Sleep timer: 24 minutes left');
      expect(_inTile('23:41'), findsOneWidget);
      expect(
        tester.getSemantics(_tile),
        isSemantics(
          label: 'Sleep timer: 24 minutes left',
          isButton: true,
          isEnabled: true,
        ),
      );
      host.timer.set(runningMinutes(held: true));
      await tester.pump();
      expect(tester.widget<KDotIcon>(_dot).held, isTrue);
      expect(tester.widget<KActionTile>(_tile).held, isTrue);
      expect(
        tester.getSemantics(_tile).label,
        'Sleep timer: 24 minutes left (counting paused)',
      );
      handle.dispose();
    });

    for (final (name, state, label) in [
      ('tracks', runningTracks(), '3 tracks'),
      ('end of track', runningEndOf(SleepTimerMode.endOfTrack), 'Track'),
      ('end of album', runningEndOf(SleepTimerMode.endOfAlbum), 'Album'),
      ('end of queue', runningEndOf(SleepTimerMode.endOfQueue), '7 tracks'),
    ]) {
      testWidgets('$name: the same dot icon, and "$label"', (tester) async {
        final host = await _pump(tester, tile: true);
        host.timer.set(state);
        await tester.pump();
        expect(_dot, findsOneWidget);
        expect(tester.widget<KActionTile>(_tile).caption, label);
        expect(_inTile(label), findsOneWidget);
      });
    }

    testWidgets('a long timer shows hours in the caption, still one line', (
      tester,
    ) async {
      final host = await _pump(tester, tile: true);
      host.timer.set(runningMinutes(remaining: const Duration(hours: 12)));
      await tester.pump();
      expect(tester.widget<KActionTile>(_tile).caption, '12:00:00');
      expect(_inTile('12:00:00'), findsOneWidget);
    });

    testWidgets('a tap opens the modal on the running screen', (tester) async {
      final host = await _pump(tester, tile: true);
      host.timer.set(runningTracks());
      await tester.pump();
      await tester.tap(_tile);
      await tester.pumpAndSettle();
      expect(find.text('Turn off timer'), findsOneWidget);
    });

    testWidgets('off: a tap opens the tiles screen', (tester) async {
      await _pump(tester, tile: true);
      await tester.tap(_tile);
      await tester.pumpAndSettle();
      expect(_modal, findsOneWidget);
    });

    testWidgets('Esc returns focus to the tile', (tester) async {
      final host = await _pump(tester, tile: true);
      host.timer.set(runningMinutes());
      await tester.pump();
      await tester.tap(_tile);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(
        tester.widget<KActionTile>(_tile).focusNode!.hasPrimaryFocus,
        isTrue,
      );
    });

    testWidgets('Tắt: the tile stays, shows the icon and keeps focus', (
      tester,
    ) async {
      final host = await _pump(tester, tile: true);
      host.timer.set(runningMinutes());
      await tester.pump();
      await tester.tap(_tile);
      await tester.pumpAndSettle();
      await tapVisible(tester, find.text('Turn off timer'));
      expect(host.timer.state.active, isFalse);
      expect(tester.takeException(), isNull);
      expect(_tile, findsOneWidget);
      expect(_dot, findsNothing);
      final tile = tester.widget<KActionTile>(_tile);
      expect(tile.icon, KIcons.sleepTimer);
      expect(tile.caption, 'Sleep');
      expect(tile.focusNode!.hasPrimaryFocus, isTrue);
    });
  });
}
