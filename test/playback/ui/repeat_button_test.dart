import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/domain/audio_engine.dart';
import 'package:hilody/src/playback/domain/repeat_mode.dart';
import 'package:hilody/src/playback/state/playback_settings_providers.dart';
import 'package:hilody/src/playback/state/queue_view_provider.dart';
import 'package:hilody/src/playback/ui/repeat_button.dart';
import 'package:hilody/src/playback/ui/repeat_menu.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart' hide RepeatMode;

import '../../support/async_settle.dart';
import '../../support/icon_button_finders.dart';
import '../support/ui_host.dart';

const _off = 'Stop at the end';
const _one = 'Repeat this song';
const _all = 'Repeat the whole queue';
const _shuffled = 'Repeat the whole queue, reshuffled every pass';

Future<UiHost> _pump(
  WidgetTester tester, {
  Size size = const Size(1280, 700),
  bool play = true,
}) => pumpWithPlayer(
  tester,
  const Align(alignment: Alignment.bottomCenter, child: RepeatButton()),
  size: size,
  play: play,
);

/// Holds the button until the menu opens (the way a phone user opens it).
Future<void> _open(UiHost host, WidgetTester tester) async {
  final gesture = await tester.startGesture(
    tester.getCenter(find.byType(RepeatButton)),
  );
  await tester.pump(const Duration(milliseconds: 700));
  // Released in the real zone, like UiHost.tap: a step started in the fake
  // zone would leave the host's tearDown waiting for the player for ever.
  await host.run(tester, gesture.up);
  await tester.pumpAndSettle();
}

RepeatMode _mode(UiHost host) => host.container.read(repeatSettingProvider);

Finder _row(String title) =>
    find.ancestor(of: find.text(title), matching: find.byType(SelectionRow));

SelectionRow _rowWidget(WidgetTester tester, String title) =>
    tester.widget<SelectionRow>(_row(title).first);

int _times(UiHost host) =>
    host.container.read(queueViewProvider).requireValue.repeatTimes;

Finder get _counted => find.textContaining('more time');

void main() {
  group('tap, hold and the other ways to the menu', () {
    testWidgets('a tap steps off, all, one, off and shows no menu', (
      tester,
    ) async {
      final host = await _pump(tester);
      for (final next in [RepeatMode.all, RepeatMode.one, RepeatMode.off]) {
        await host.tap(tester, find.byType(RepeatButton));
        await tester.pumpAndSettle();
        expect(_mode(host), next);
        expect(find.byType(SelectionRow), findsNothing);
      }
    });

    for (final from in RepeatMode.values) {
      testWidgets('a tap from ${from.name} goes to the next mode', (
        tester,
      ) async {
        final host = await _pump(tester);
        await host.run(tester, () => host.h.c.setRepeat(from));
        await host.tap(tester, find.byType(RepeatButton));
        final expected = switch (from) {
          RepeatMode.off => RepeatMode.all,
          RepeatMode.all => RepeatMode.one,
          RepeatMode.one || RepeatMode.allShuffled => RepeatMode.off,
        };
        expect(_mode(host), expected);
      });
    }

    testWidgets('a tap from a counted repeat goes to off', (tester) async {
      final host = await _pump(tester);
      await host.run(tester, () => host.h.c.setRepeat(RepeatMode.all));
      await host.run(tester, () => host.h.c.setRepeatTimes(3));
      await host.tap(tester, find.byType(RepeatButton));
      expect(_mode(host), RepeatMode.off);
      expect(_times(host), 0);
    });

    testWidgets('three quick taps make three steps', (tester) async {
      final host = await _pump(tester);
      await tester.runAsync(() async {
        final centre = tester.getCenter(find.byType(RepeatButton));
        for (var i = 0; i < 3; i++) {
          await tester.tapAt(centre);
        }
        await host.h.settle();
      });
      await tester.pump();
      expect(_mode(host), RepeatMode.off);
      expect(find.byType(SelectionRow), findsNothing);
    });

    testWidgets('a hold opens the menu, and its release does not step', (
      tester,
    ) async {
      final host = await _pump(tester);
      await _open(host, tester);
      await settleIo(tester);
      expect(find.byType(SelectionRow), findsNWidgets(5));
      expect(_mode(host), RepeatMode.off);
    });

    testWidgets('a right click opens the menu and does not step', (
      tester,
    ) async {
      final host = await _pump(tester);
      await host.run(
        tester,
        () => tester.tap(find.byType(RepeatButton), buttons: kSecondaryButton),
      );
      await tester.pumpAndSettle();
      await settleIo(tester);
      expect(find.byType(SelectionRow), findsNWidgets(5));
      expect(_mode(host), RepeatMode.off);
    });

    testWidgets('a tap while the menu is open closes it and does not step', (
      tester,
    ) async {
      final host = await _pump(tester);
      await _open(host, tester);
      await host.tap(tester, find.byType(RepeatButton));
      await tester.pumpAndSettle();
      expect(find.byType(SelectionRow), findsNothing);
      expect(_mode(host), RepeatMode.off);
    });

    testWidgets('Enter while the menu is open closes it and does not step', (
      tester,
    ) async {
      final host = await _pump(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
      await tester.pumpAndSettle();
      expect(find.byType(SelectionRow), findsNWidgets(5));
      // In the real zone, as UiHost.tap: a step started in the fake zone would
      // leave the host's tearDown waiting for the player for ever.
      await tester.runAsync(() async {
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await host.h.settle();
      });
      await tester.pumpAndSettle();
      await settleIo(tester);
      expect(find.byType(SelectionRow), findsNothing);
      expect(_mode(host), RepeatMode.off);
    });

    testWidgets('the Menu key opens the menu on the focused button', (
      tester,
    ) async {
      final host = await _pump(tester);
      await host.run(tester, () async {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
      });
      await tester.pumpAndSettle();
      expect(find.byType(SelectionRow), findsNWidgets(5));
      expect(_mode(host), RepeatMode.off);
    });

    testWidgets('Shift+F10 opens the menu on the focused button', (
      tester,
    ) async {
      final host = await _pump(tester);
      await host.run(tester, () async {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.f10);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      });
      await tester.pumpAndSettle();
      expect(find.byType(SelectionRow), findsNWidgets(5));
      expect(_mode(host), RepeatMode.off);
    });

    testWidgets('a screen reader gets "All repeat modes…" that opens it', (
      tester,
    ) async {
      final host = await _pump(tester);
      final handle = tester.ensureSemantics();
      final node = tester.getSemantics(find.byType(KIconButton));
      final ids = node.getSemanticsData().customSemanticsActionIds!;
      expect(
        [for (final id in ids) CustomSemanticsAction.getAction(id)!.label],
        ['All repeat modes…'],
      );
      await host.run(
        tester,
        () async => tester.semantics.performAction(
          find.semantics.byLabel(_off),
          SemanticsAction.customAction,
          args: ids.single,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(SelectionRow), findsNWidgets(5));
      expect(_mode(host), RepeatMode.off);
      handle.dispose();
    });

    testWidgets('an empty queue: no step, no menu, no semantic action', (
      tester,
    ) async {
      final host = await _pump(tester, play: false);
      final handle = tester.ensureSemantics();
      final centre = tester.getCenter(find.byType(RepeatButton));
      await host.run(tester, () async {
        await tester.tapAt(centre);
        await tester.tapAt(centre, buttons: kSecondaryButton);
      });
      final hold = await tester.startGesture(centre);
      await tester.pump(const Duration(milliseconds: 700));
      await host.run(tester, hold.up);
      await host.run(tester, () async {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      });
      await tester.pumpAndSettle();
      await settleIo(tester);
      expect(find.byType(SelectionRow), findsNothing);
      expect(_mode(host), RepeatMode.off);
      expect(
        tester
            .getSemantics(find.byType(KIconButton))
            .getSemanticsData()
            .customSemanticsActionIds,
        anyOf(isNull, isEmpty),
      );
      handle.dispose();
    });

    testWidgets('the button shows no hint text', (tester) async {
      await _pump(tester);
      expect(find.byType(Tooltip), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(RepeatButton),
          matching: find.byType(Text),
        ),
        findsNothing,
      );
    });
  });

  testWidgets('stopped at the end: plain icon, no dot, tooltip names it', (
    tester,
  ) async {
    await _pump(tester);
    expect(byIconButton(_off), findsOneWidget);
    expect(find.byIcon(KIcons.repeat), findsOneWidget);
    expect(find.byKey(KToggleIconButton.dotKey), findsNothing);
  });

  testWidgets('disabled while the queue is empty', (tester) async {
    final host = await _pump(tester, play: false);
    final button = tester.widget<KIconButton>(find.byType(KIconButton));
    expect(button.onPressed, isNull);

    await host.run(tester, () => host.h.c.setRepeat(RepeatMode.one));
    expect(find.byIcon(KIcons.repeatOne), findsOneWidget);
    expect(find.byKey(KToggleIconButton.dotKey), findsOneWidget);
    expect(
      tester.widget<KIconButton>(find.byType(KIconButton)).onPressed,
      isNull,
    );
  });

  testWidgets('closes an open menu when the queue becomes empty', (
    tester,
  ) async {
    final host = await _pump(tester);
    await _open(host, tester);
    expect(find.byType(SelectionRow), findsNWidgets(5));

    final allIds = {for (final i in host.h.c.queueState.items) i.entryId};
    await host.run(tester, () => host.h.c.remove(allIds));
    await tester.pumpAndSettle();

    expect(find.byType(SelectionRow), findsNothing);
    expect(
      tester.widget<KIconButton>(find.byType(KIconButton)).onPressed,
      isNull,
    );
  });

  for (final (name, size) in [
    ('desktop', const Size(1280, 700)),
    ('mobile', const Size(400, 800)),
  ]) {
    group(name, () {
      testWidgets('the menu lists the five choices in order', (tester) async {
        final host = await _pump(tester, size: size);
        await _open(host, tester);
        expect(find.byType(SelectionRow), findsNWidgets(5));
        final titles = [
          _off,
          _one,
          'Repeat this song 1 more time',
          _all,
          _shuffled,
        ];
        double? last;
        for (final t in titles) {
          expect(find.text(t), findsOneWidget, reason: t);
          final y = tester.getTopLeft(_row(t)).dy;
          if (last != null) expect(y, greaterThan(last), reason: t);
          last = y;
        }
        expect(find.byType(Radio), findsNothing);
        expect(find.byType(RadioListTile), findsNothing);
      });

      testWidgets('the current mode is the selected row, tinted, no mark', (
        tester,
      ) async {
        final host = await _pump(tester, size: size);
        await _open(host, tester);
        final selected = [
          for (final e in tester.widgetList<SelectionRow>(
            find.byType(SelectionRow),
          ))
            e.selected,
        ];
        expect(selected, [true, false, false, false, false]);
        // Icon rows, single choice: the tint marks the choice, no check mark.
        expect(
          find.descendant(
            of: find.byType(SelectionRow),
            matching: find.byType(KCheckMark),
          ),
          findsNothing,
        );
      });

      testWidgets('choosing a mode sets it and closes the menu', (
        tester,
      ) async {
        final host = await _pump(tester, size: size);
        for (final (title, mode) in [
          (_one, RepeatMode.one),
          (_all, RepeatMode.all),
          (_shuffled, RepeatMode.allShuffled),
          (_off, RepeatMode.off),
        ]) {
          await _open(host, tester);
          await host.tap(tester, find.text(title));
          await tester.pumpAndSettle();
          expect(
            host.container.read(repeatSettingProvider),
            mode,
            reason: title,
          );
          expect(find.byType(SelectionRow), findsNothing, reason: 'closed');
        }
      });

      testWidgets('icon and dot follow the mode', (tester) async {
        final host = await _pump(tester, size: size);
        await host.run(tester, () => host.h.c.setRepeat(RepeatMode.one));
        expect(find.byIcon(KIcons.repeatOne), findsOneWidget);
        expect(find.byKey(KToggleIconButton.dotKey), findsOneWidget);
        await host.run(tester, () => host.h.c.setRepeat(RepeatMode.all));
        expect(find.byIcon(KIcons.repeat), findsOneWidget);
        expect(find.byKey(KToggleIconButton.dotKey), findsOneWidget);
        await host.run(
          tester,
          () => host.h.c.setRepeat(RepeatMode.allShuffled),
        );
        expect(find.byIcon(KIcons.shuffle), findsOneWidget, reason: 'badge');
        expect(find.byIcon(KIcons.repeat), findsOneWidget);
        expect(find.byKey(KToggleIconButton.dotKey), findsOneWidget);
        await host.run(tester, () => host.h.c.setRepeat(RepeatMode.off));
        expect(find.byKey(KToggleIconButton.dotKey), findsNothing);
      });
    });
  }

  group('counted row', () {
    Finder minus() => find.byKey(KCountStepper.decreaseKey);
    Finder plus() => find.byKey(KCountStepper.increaseKey);
    bool enabled(WidgetTester tester, Finder f) =>
        tester.widget<KIconButton>(f).onPressed != null;

    testWidgets('stepping before arming changes the draft only', (
      tester,
    ) async {
      final host = await _pump(tester);
      await _open(host, tester);
      expect(enabled(tester, minus()), isFalse, reason: 'bound 1');
      await tester.tap(plus());
      await tester.pumpAndSettle();
      await tester.tap(plus());
      await tester.pumpAndSettle();
      expect(find.text('Repeat this song 3 more times'), findsOneWidget);
      expect(host.container.read(repeatSettingProvider), RepeatMode.off);
      expect(
        _rowWidget(tester, 'Repeat this song 3 more times').selected,
        isFalse,
      );
      // Choosing the row arms the number shown.
      await host.tap(tester, find.text('Repeat this song 3 more times'));
      await tester.pumpAndSettle();
      expect(_times(host), 3);
    });

    testWidgets('while counting the stepper changes the live count and the '
        'icon shows the number', (tester) async {
      final host = await _pump(tester);
      await host.run(tester, () => host.h.c.setRepeatTimes(5));
      expect(find.text('5'), findsOneWidget, reason: 'circled count');
      expect(find.byKey(KToggleIconButton.dotKey), findsOneWidget);
      expect(byIconButton('Repeat this song 5 more times'), findsOneWidget);
      await _open(host, tester);
      expect(
        _rowWidget(tester, 'Repeat this song 5 more times').selected,
        isTrue,
      );
      expect(_rowWidget(tester, _off).selected, isFalse);
      await host.tap(tester, plus());
      expect(_times(host), 6);
      await host.tap(tester, minus());
      await host.tap(tester, minus());
      expect(_times(host), 4);
    });

    testWidgets('the bounds are 1 and 99', (tester) async {
      final host = await _pump(tester);
      await host.run(tester, () => host.h.c.setRepeatTimes(99));
      await _open(host, tester);
      expect(enabled(tester, plus()), isFalse);
      expect(enabled(tester, minus()), isTrue);
      await host.run(tester, () => host.h.c.setRepeatTimes(1));
      await tester.pumpAndSettle();
      expect(enabled(tester, minus()), isFalse);
      expect(enabled(tester, plus()), isTrue);
    });

    testWidgets('dimmed and inert while stopped', (tester) async {
      final host = await _pump(tester);
      await host.run(tester, () => host.h.c.stop());
      await _open(host, tester);
      final title = tester.element(find.text('Repeat this song 1 more time'));
      expect(
        DefaultTextStyle.of(title).style.color,
        KRowColors.disabledTitle(
          Theme.of(title).colorScheme,
          Theme.of(title).brightness,
        ),
      );
      expect(enabled(tester, plus()), isFalse);
      expect(enabled(tester, minus()), isFalse);
      await tester.tap(find.text('Repeat this song 1 more time'));
      await tester.pumpAndSettle();
      expect(_times(host), 0);
      expect(find.byType(SelectionRow), findsNWidgets(5), reason: 'stays open');
    });

    testWidgets('a counted repeat on top of repeat all keeps all', (
      tester,
    ) async {
      final host = await _pump(tester);
      await host.run(tester, () => host.h.c.setRepeat(RepeatMode.allShuffled));
      await host.run(tester, () => host.h.c.setRepeatTimes(2));
      await _open(host, tester);
      expect(_rowWidget(tester, _shuffled).selected, isFalse);
      expect(
        _rowWidget(tester, 'Repeat this song 2 more times').selected,
        isTrue,
      );
      await host.tap(tester, find.text(_off));
      await tester.pumpAndSettle();
      expect(_counted, findsNothing);
      expect(_times(host), 0);
    });

    testWidgets('the count goes down on the icon as the loops play', (
      tester,
    ) async {
      final host = await _pump(tester);
      await host.run(tester, () => host.h.c.setRepeatTimes(2));
      expect(find.text('2'), findsOneWidget);
      await host.run(tester, () async {
        final t = host.h.engine.nexts.last!.token;
        host.h.engine.emit(EngineAdvanced(t));
      });
      expect(find.text('1'), findsOneWidget);
      expect(find.text('2'), findsNothing);
    });
  });

  testWidgets('the menu fits a 360 dp screen', (tester) async {
    final host = await _pump(tester, size: const Size(360, 640));
    await _open(host, tester);
    expect(tester.takeException(), isNull);
    final box = tester.getRect(find.byType(SelectionRow).first);
    expect(box.left, greaterThanOrEqualTo(0));
    expect(box.right, lessThanOrEqualTo(360));
    final heights = [
      for (final e in find.byType(SelectionRow).evaluate())
        tester.getSize(find.byWidget(e.widget)).height,
    ];
    expect(heights.every((h) => h == 40), isTrue, reason: '$heights');
  });

  for (final (name, size) in [
    ('desktop', const Size(1280, 700)),
    ('mobile', const Size(400, 800)),
  ]) {
    testWidgets('$name: dense rows, no gap, width within 200-360', (
      tester,
    ) async {
      final host = await _pump(tester, size: size);
      await _open(host, tester);
      final rows = find.byType(SelectionRow);
      for (var i = 0; i < 5; i++) {
        final r = tester.getRect(rows.at(i));
        expect(r.height, 40, reason: 'row $i');
        if (i > 0) {
          expect(r.top, tester.getRect(rows.at(i - 1)).bottom, reason: 'gap');
        }
      }
      final width = tester.getSize(rows.first).width + 2 * KSpace.x2;
      expect(width, inInclusiveRange(200, 360));
    });
  }

  Rect surface(WidgetTester tester) => tester.getRect(
    find
        .ancestor(
          of: find.byType(RepeatMenuRows),
          matching: find.byType(Material),
        )
        .first,
  );

  for (final (name, size) in [
    ('desktop', const Size(1280, 700)),
    ('mobile', const Size(400, 800)),
  ]) {
    for (final (side, alignment) in [
      ('right', Alignment.bottomRight),
      ('left', Alignment.bottomLeft),
    ]) {
      testWidgets('$name: a button at the $side edge keeps the menu 16 dp in', (
        tester,
      ) async {
        final host = await pumpWithPlayer(
          tester,
          Align(alignment: alignment, child: const RepeatButton()),
          size: size,
        );
        await _open(host, tester);
        final menu = surface(tester);
        final button = tester.getRect(find.byType(RepeatButton));
        final vertical = menu.top == button.bottom || menu.bottom == button.top;
        expect(
          vertical,
          isTrue,
          reason: 'flush with the button: $menu $button',
        );
        expect(menu.left, greaterThanOrEqualTo(KSpace.x4));
        expect(size.width - menu.right, greaterThanOrEqualTo(KSpace.x4));
      });
    }

    // A phone menu is as wide as the screen allows, so it cannot line up.
    if (size.width > 1000) {
      testWidgets('$name: a centred button keeps the menu on its left edge', (
        tester,
      ) async {
        final host = await pumpWithPlayer(
          tester,
          const Center(child: RepeatButton()),
          size: size,
        );
        await _open(host, tester);
        expect(
          surface(tester).left,
          tester.getRect(find.byType(RepeatButton)).left,
        );
      });
    }
  }

  group('menu above', () {
    Future<UiHost> pumpAbove(
      WidgetTester tester,
      Size size,
      Alignment alignment, {
      bool above = true,
    }) => pumpWithPlayer(
      tester,
      Align(
        alignment: alignment,
        child: RepeatButton(menuAbove: above),
      ),
      size: size,
    );

    for (final (name, size, alignment) in [
      ('412 x 915, bottom', const Size(412, 915), Alignment.bottomCenter),
      ('412 x 915, middle', const Size(412, 915), Alignment.center),
      ('very tall window, middle', const Size(412, 4000), Alignment.center),
      (
        'very tall window, bottom',
        const Size(412, 4000),
        Alignment.bottomRight,
      ),
    ]) {
      testWidgets('$name: the menu ends where the button begins', (
        tester,
      ) async {
        final host = await pumpAbove(tester, size, alignment);
        await _open(host, tester);
        final menu = surface(tester);
        final button = tester.getRect(find.byType(RepeatButton));
        expect(menu.bottom, button.top);
        expect(menu.left, greaterThanOrEqualTo(KSpace.x4));
        expect(size.width - menu.right, greaterThanOrEqualTo(KSpace.x4));
        expect(find.byType(SelectionRow), findsNWidgets(5));
      });
    }

    for (final (side, alignment) in [
      ('left', Alignment.bottomLeft),
      ('right', Alignment.bottomRight),
    ]) {
      testWidgets('at the $side edge it stays 16 dp from both edges', (
        tester,
      ) async {
        final host = await pumpAbove(tester, const Size(360, 640), alignment);
        await _open(host, tester);
        final menu = surface(tester);
        expect(menu.left, greaterThanOrEqualTo(KSpace.x4));
        expect(360 - menu.right, greaterThanOrEqualTo(KSpace.x4));
        expect(menu.bottom, tester.getRect(find.byType(RepeatButton)).top);
      });
    }

    testWidgets('no room above: it opens below the button', (tester) async {
      final host = await pumpAbove(
        tester,
        const Size(412, 915),
        Alignment.topCenter,
      );
      await _open(host, tester);
      final menu = surface(tester);
      final button = tester.getRect(find.byType(RepeatButton));
      expect(menu.top, button.bottom);
      expect(find.byType(SelectionRow), findsNWidgets(5));
    });

    testWidgets('the menu is measured again on every opening', (tester) async {
      final host = await pumpAbove(
        tester,
        const Size(412, 915),
        Alignment.bottomCenter,
      );
      await _open(host, tester);
      final first = surface(tester);
      await host.tap(tester, find.text(_off));
      await tester.pumpAndSettle();
      expect(find.byType(SelectionRow), findsNothing);
      await _open(host, tester);
      expect(surface(tester), first);
    });

    testWidgets('without menuAbove the button keeps today\'s placement', (
      tester,
    ) async {
      final host = await pumpAbove(
        tester,
        const Size(412, 915),
        Alignment.topCenter,
        above: false,
      );
      await _open(host, tester);
      expect(
        surface(tester).top,
        tester.getRect(find.byType(RepeatButton)).bottom,
      );
    });
  });

  testWidgets('right to left: the menu lines up on the button right edge', (
    tester,
  ) async {
    final host = await pumpWithPlayer(
      tester,
      const Directionality(
        textDirection: TextDirection.rtl,
        child: Center(child: RepeatButton()),
      ),
      size: const Size(1280, 700),
    );
    await _open(host, tester);
    final menu = surface(tester);
    expect(menu.right, tester.getRect(find.byType(RepeatButton)).right);
    expect(menu.left, greaterThanOrEqualTo(KSpace.x4));
    expect(1280 - menu.right, greaterThanOrEqualTo(KSpace.x4));
  });

  testWidgets('only the chosen row is selected for semantics', (tester) async {
    final host = await _pump(tester);
    await host.run(tester, () => host.h.c.setRepeat(RepeatMode.one));
    await _open(host, tester);
    final handle = tester.ensureSemantics();
    expect(
      tester.getSemantics(_row(_one).first),
      isSemantics(isSelected: true),
    );
    expect(
      tester.getSemantics(_row(_off).first),
      isSemantics(isSelected: false),
    );
    handle.dispose();
  });

  group('menu open and close callbacks', () {
    /// A button that counts its callbacks; [shown] false removes it.
    Future<(UiHost, List<String>, ValueNotifier<bool>)> pumpCounting(
      WidgetTester tester,
    ) async {
      final calls = <String>[];
      final shown = ValueNotifier(true);
      final host = await pumpWithPlayer(
        tester,
        ValueListenableBuilder<bool>(
          valueListenable: shown,
          builder: (_, on, _) => on
              ? Align(
                  alignment: Alignment.bottomCenter,
                  child: RepeatButton(
                    onMenuOpen: () => calls.add('open'),
                    onMenuClose: () => calls.add('close'),
                  ),
                )
              : const SizedBox.shrink(),
        ),
        size: const Size(1280, 700),
      );
      addTearDown(shown.dispose);
      return (host, calls, shown);
    }

    testWidgets('a tap steps and calls neither', (tester) async {
      final (host, calls, _) = await pumpCounting(tester);
      await host.tap(tester, find.byType(RepeatButton));
      await tester.pumpAndSettle();
      expect(calls, isEmpty);
    });

    testWidgets('open once on a hold, close once on Esc', (tester) async {
      final (host, calls, _) = await pumpCounting(tester);
      await _open(host, tester);
      expect(calls, ['open']);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(SelectionRow), findsNothing);
      expect(calls, ['open', 'close']);
    });

    testWidgets('a choice closes the menu and calls close once', (
      tester,
    ) async {
      final (host, calls, _) = await pumpCounting(tester);
      await _open(host, tester);
      await host.tap(tester, find.text(_one));
      await tester.pumpAndSettle();
      expect(calls, ['open', 'close']);
    });

    testWidgets('a tap on the button while open closes it: one close', (
      tester,
    ) async {
      final (host, calls, _) = await pumpCounting(tester);
      await _open(host, tester);
      await host.tap(tester, find.byType(RepeatButton));
      await tester.pumpAndSettle();
      expect(calls, ['open', 'close']);
    });

    testWidgets('the button leaving under an open menu calls close once', (
      tester,
    ) async {
      final (host, calls, shown) = await pumpCounting(tester);
      await _open(host, tester);
      shown.value = false;
      await tester.pumpAndSettle();
      expect(find.byType(SelectionRow), findsNothing);
      expect(calls, ['open', 'close']);
    });

    testWidgets('open again after a close calls open again', (tester) async {
      final (host, calls, _) = await pumpCounting(tester);
      await _open(host, tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await _open(host, tester);
      expect(calls, ['open', 'close', 'open']);
    });
  });
}
