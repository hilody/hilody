import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/domain/equalizer.dart';
import 'package:hilody/src/playback/state/equalizer_editor.dart';
import 'package:hilody/src/playback/ui/equalizer/equalizer_body.dart';
import 'package:hilody/src/playback/ui/equalizer/equalizer_compare_button.dart';
import 'package:hilody/src/playback/ui/equalizer/equalizer_graph.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'equalizer_test_host.dart';

EqualizerState _on(List<double> gains) =>
    EqualizerState(enabled: true, gains: gains, preset: null);

List<double> _at(int band, double db) => [
  for (var i = 0; i < 10; i++) i == band ? db : 0,
];

Finder get _compare => find.byType(EqualizerCompareButton);

Finder _card(String name) =>
    find.byWidgetPredicate((w) => w is Semantics && w.properties.label == name);

/// The whole page at once, so nothing has to scroll between two fingers.
const _tall = Size(400, 1800);

const _up = Offset(0, -6 * phonePixelsPerDb);

void main() {
  testWidgets('a second finger on the graph is ignored', (tester) async {
    final host = await openEqualizer(tester, size: _tall);
    final a = await dragUp(tester, dotOf(tester, 5), 6 * phonePixelsPerDb);
    final b = await tester.startGesture(dotOf(tester, 8));
    await b.moveBy(_up);
    await a.moveBy(const Offset(0, -phonePixelsPerDb));
    await tester.pump();
    await b.up();
    await a.up();
    await settle(tester);
    expect(host.saved.gains, _at(5, 7));
    expect(host.writes, 1);
    expect(host.heard.gains, _at(5, 7));
  });

  testWidgets('a knob held ignores another knob, a band and compare', (
    tester,
  ) async {
    final host = await openEqualizer(
      tester,
      size: _tall,
      state: _on(_at(9, 1)),
    );
    final bass = await turnKnob(
      tester,
      tester.getCenter(find.byType(KKnob).first),
      2 * KKnob.pixelsPerUnit,
    );
    final treble = await turnKnob(
      tester,
      tester.getCenter(find.byType(KKnob).last),
      2 * KKnob.pixelsPerUnit,
    );
    final band = await dragUp(tester, dotOf(tester, 5), 40);
    // Away from the dot a finger would select its band.
    final selected = painterOf(tester).selected;
    await tester.tapAt(dotOf(tester, 7) + const Offset(0, 60));
    await tester.pump();
    expect(painterOf(tester).selected, selected);
    final compare = await tester.startGesture(tester.getCenter(_compare));
    await tester.pump();
    expect(host.heard.enabled, isTrue);
    await compare.up();
    await band.up();
    await treble.up();
    await bass.up();
    await settle(tester);
    expect(host.saved.gains, [2, 2, 2, 2, 0, 0, 0, 0, 0, 1]);
    expect(host.writes, 1);
  });

  testWidgets('compare held ignores a band; a band held ignores compare', (
    tester,
  ) async {
    final host = await openEqualizer(
      tester,
      size: _tall,
      state: _on(_at(9, 1)),
    );
    var compare = await tester.startGesture(tester.getCenter(_compare));
    await tester.pump();
    var band = await dragUp(tester, dotOf(tester, 5), 40);
    expect(host.heard.enabled, isFalse);
    await band.up();
    await compare.up();
    await settle(tester);
    expect(host.writes, 0);

    band = await dragUp(tester, dotOf(tester, 5), 6 * phonePixelsPerDb);
    compare = await tester.startGesture(tester.getCenter(_compare));
    await rest(tester);
    expect(host.heard.gains[5], 6);
    await compare.up();
    await band.up();
    await settle(tester);
    expect(host.saved.gains[5], 6);
  });

  testWidgets('switching off mid drag drops it and keeps the page', (
    tester,
  ) async {
    final host = await openEqualizer(
      tester,
      size: _tall,
      state: _on(_at(5, 1)),
    );
    final band = await dragUp(tester, dotOf(tester, 5), 4 * phonePixelsPerDb);
    await tester.tap(find.byType(KSwitch).first);
    await settle(tester);
    await band.moveBy(_up);
    await band.up();
    await settle(tester);
    expect(tester.takeException(), isNull);
    expect(host.saved.gains, _at(5, 1));
    await tester.tap(find.byType(KSwitch).first);
    await settle(tester);
    expect(painterOf(tester).gains[5], 1);
    expect(host.heard.gains[5], 1);
  });

  testWidgets('switching keeps the widgets under the header', (tester) async {
    await openEqualizer(tester, size: _tall);
    final before = tester.state(find.byType(KKnob).first);
    await tester.tap(find.byType(KSwitch).first);
    await settle(tester);
    expect(tester.state(find.byType(KKnob).first), same(before));
  });

  testWidgets('a preset or reset mid drag drops the drag', (tester) async {
    final host = await openEqualizer(
      tester,
      size: _tall,
      state: _on(_at(9, 1)),
    );
    var band = await dragUp(tester, dotOf(tester, 5), 40);
    await tester.tap(_card('Rock'));
    await settle(tester);
    await band.moveBy(_up);
    await band.up();
    await settle(tester);
    expect(host.saved.preset, 'rock');
    expect(host.saved.gains, EqualizerPreset.rock.gains);
    expect(painterOf(tester).gains, EqualizerPreset.rock.gains);
    expect(host.heard.gains, EqualizerPreset.rock.gains);

    band = await dragUp(tester, dotOf(tester, 5), 40);
    await tester.tap(find.text('Reset'));
    await settle(tester);
    await band.moveBy(_up);
    await band.up();
    await settle(tester);
    expect(host.saved.gains, EqualizerPreset.flat.gains);

    // Undo while a finger is down again.
    band = await dragUp(tester, dotOf(tester, 5), 40);
    await tester.tap(find.text('Undo'));
    await settle(tester);
    await band.up();
    await settle(tester);
    expect(host.saved.gains, EqualizerPreset.rock.gains);
    expect(host.heard.gains, EqualizerPreset.rock.gains);
  });

  testWidgets('a step button mid drag drops the drag', (tester) async {
    final host = await openEqualizer(tester, size: _tall);
    // The selected band is one of the zone under the knob.
    await tester.tapAt(dotOf(tester, 2));
    await settle(tester);
    final bass = await turnKnob(
      tester,
      tester.getCenter(find.byType(KKnob).first),
      4 * KKnob.pixelsPerUnit,
    );
    await tester.tap(find.widgetWithIcon(KIconButton, KIcons.add));
    await settle(tester);
    await bass.up();
    await settle(tester);
    expect(host.saved.gains, _at(2, 0.5));
    expect(painterOf(tester).gains, _at(2, 0.5));
  });

  testWidgets('saving what is already stored still drops the draft', (
    tester,
  ) async {
    final host = await openEqualizer(tester);
    final editor = host.ui.container.read(equalizerEditorProvider.notifier);
    editor.drag(_at(1, 3));
    editor.write(host.saved);
    await tester.pump();
    expect(host.ui.container.read(equalizerEditorProvider).draft, isNull);
    expect(host.heard.gains, host.saved.gains);
  });

  testWidgets('a double tap on a knob returns its whole zone to 0', (
    tester,
  ) async {
    // The average of the mid zone is already 0, its bands are not.
    final host = await openEqualizer(
      tester,
      size: _tall,
      state: _on(const [5, 4, 2, 0, -3, 0, 3, 1, 1, 1]),
    );
    for (final knob in [0, 1]) {
      final at = tester.getCenter(find.byType(KKnob).at(knob));
      await tester.tapAt(at);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(at);
      await settle(tester);
    }
    expect(host.saved.gains, [0, 0, 0, 0, 0, 0, 0, 1, 1, 1]);
  });

  testWidgets('one knob drag takes the whole zone to the end and back', (
    tester,
  ) async {
    const start = <double>[10, 6, 2, -2, 0, 0, 0, 0, 0, 0];
    final host = await openEqualizer(tester, size: _tall, state: _on(start));
    final bass = tester.getCenter(find.byType(KKnob).first);
    var drag = await turnKnob(tester, bass, 30 * KKnob.pixelsPerUnit);
    await rest(tester);
    expect(host.heard.gains.sublist(0, 4), [12, 12, 12, 12]);
    await drag.moveBy(const Offset(-29 * KKnob.pixelsPerUnit, 0));
    await tester.pump();
    await drag.up();
    await settle(tester);
    expect(host.saved.gains.sublist(0, 4), [11, 7, 3, -1]);

    drag = await turnKnob(tester, bass, -40 * KKnob.pixelsPerUnit);
    await drag.up();
    await settle(tester);
    expect(host.saved.gains.sublist(0, 4), [-12, -12, -12, -12]);
  });

  testWidgets('keys and the wheel reach the end of a zone too', (tester) async {
    // The average already rounds to 12, one band has room left.
    final host = await openEqualizer(
      tester,
      size: desktopSize,
      state: _on(const [0, 0, 0, 0, 0, 0, 0, 12, 12, 11]),
    );
    final knob = find.byType(KKnob).last;
    await tester.ensureVisible(knob);
    await tester.pump();
    await tester.tap(knob);
    await settle(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await settle(tester);
    expect(host.saved.gains[9], 11.5);
    final mouse = TestPointer(9, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(mouse.hover(tester.getCenter(knob)));
    await tester.sendEventToBinding(mouse.scroll(const Offset(0, -50)));
    await settle(tester);
    expect(host.saved.gains.sublist(7), [12, 12, 12]);
  });

  testWidgets('tap then drag moves the band instead of zeroing it', (
    tester,
  ) async {
    final host = await openEqualizer(tester, state: _on(_at(3, 4)));
    final at = dotOf(tester, 3);
    await tester.tapAt(at);
    await tester.pump(const Duration(milliseconds: 150));
    // Past the touch slop: a drag, not the second tap.
    final drag = await dragUp(tester, at, 4 * phonePixelsPerDb);
    await drag.up();
    await settle(tester);
    expect(host.saved.gains, _at(3, 8));
  });

  testWidgets('away from the dot a swipe scrolls and a tap selects', (
    tester,
  ) async {
    final host = await openEqualizer(tester, state: _on(_at(3, 6)));
    final scroll = Scrollable.of(tester.element(find.byType(KSwitchRow)));
    final away = dotOf(tester, 3) + const Offset(0, 60);
    // The move that wins the arena scrolls nothing itself.
    final swipe = await dragUp(tester, away, 10);
    await swipe.moveBy(const Offset(0, -50));
    await swipe.up();
    await settle(tester);
    expect(scroll.position.pixels, greaterThan(20));
    expect(host.writes, 0);
    expect(host.heard.gains, _at(3, 6));

    scroll.position.jumpTo(0);
    await tester.pump();
    await tester.tapAt(away);
    await settle(tester);
    expect(painterOf(tester).selected, 3);
    expect(host.writes, 0);

    // A mouse still drags the whole column.
    final mouse = await dragUp(
      tester,
      away,
      2 * phonePixelsPerDb,
      kind: PointerDeviceKind.mouse,
    );
    await mouse.up();
    await settle(tester);
    expect(host.saved.gains, _at(3, 8));
  });

  testWidgets('the knobs explain themselves', (tester) async {
    await openEqualizer(tester, size: _tall);
    await tester.tap(find.byType(KHelpIcon));
    await settle(tester);
    expect(find.textContaining('Drag a knob right'), findsOneWidget);
  });

  testWidgets('two short swipes keep both changes', (tester) async {
    final host = await openEqualizer(
      tester,
      size: _tall,
      state: _on(const [5, 4, 2, 0, 0, 0, 0, 4, 0, 0]),
    );
    final knob = tester.getCenter(find.byType(KKnob).first);
    for (var i = 0; i < 2; i++) {
      final band = await dragUp(tester, dotOf(tester, 7), KKnob.pixelsPerUnit);
      await band.up();
      await settle(tester);
      final zone = await turnKnob(tester, knob, KKnob.pixelsPerUnit);
      await zone.up();
      await settle(tester);
    }
    // Two times 8 px: +1 dB each, on the band and on the zone.
    expect(host.saved.gains, [7, 6, 4, 2, 0, 0, 0, 6, 0, 0]);
  });

  testWidgets('a trembling tap saves nothing, two are a double tap', (
    tester,
  ) async {
    final host = await openEqualizer(
      tester,
      size: _tall,
      state: _on(const [5, 4, 2, 0, 0, 0, 0, 4, 0, 0]),
    );
    final knob = tester.getCenter(find.byType(KKnob).first);
    var writes = 0;
    for (final (at, after) in [
      (() => dotOf(tester, 7), const <double>[5, 4, 2, 0, 0, 0, 0, 0, 0, 0]),
      (() => knob, const <double>[0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
    ]) {
      Future<void> tremble() async {
        final tap = await tester.startGesture(at());
        await tap.moveBy(const Offset(0, -10));
        await tap.up();
      }

      await tremble();
      await tester.pump(const Duration(milliseconds: 50));
      expect(host.writes, writes);
      await tremble();
      await settle(tester);
      expect(host.writes, ++writes);
      expect(host.saved.gains, after);
      await tester.pump(const Duration(seconds: 1));
    }
  });

  testWidgets('a drag repaints no preset card, the rest no graph', (
    tester,
  ) async {
    final host = await openEqualizer(tester, state: _on(_at(5, 2)));
    final graph = tester.renderObject(
      find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is EqualizerGraphPainter,
      ),
    );
    final curve = tester.renderObject(
      find.descendant(
        of: _card('Rock'),
        matching: find.byWidgetPredicate(
          (w) => w is CustomPaint && '${w.painter}'.contains('_MiniPainter'),
        ),
      ),
    );
    final painted = <RenderObject>[];
    debugOnProfilePaint = painted.add;
    final band = await dragUp(tester, dotOf(tester, 5), 40);
    final dragged = [...painted];
    await band.cancel();
    await settle(tester);

    painted.clear();
    final scroll = Scrollable.of(tester.element(find.byType(KSwitchRow)));
    scroll.position.jumpTo(120);
    await tester.pump();
    // Something else on the page changes: a knob lights up under the mouse.
    final mouse = TestPointer(7, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(
      mouse.hover(tester.getCenter(find.byType(KKnob).first)),
    );
    await tester.pump();
    debugOnProfilePaint = null;

    expect(dragged, contains(graph));
    expect(dragged, isNot(contains(curve)));
    expect(painted, isNot(contains(graph)));
    expect(host.writes, 0);
  });

  testWidgets('the focus ring comes back with any key after a press', (
    tester,
  ) async {
    await openEqualizer(tester, size: desktopSize);
    Finder rings() =>
        find.byWidgetPredicate((w) => w is KFocusRing && w.focused);
    for (final key in [LogicalKeyboardKey.arrowRight, LogicalKeyboardKey.tab]) {
      await tester.tapAt(dotOf(tester, 4));
      await settle(tester);
      expect(rings(), findsNothing);
      await tester.sendKeyEvent(key);
      await settle(tester);
      expect(rings(), findsOneWidget, reason: key.keyLabel);
    }
  });

  testWidgets('the focus ring is back when focus returns to the graph', (
    tester,
  ) async {
    await openEqualizer(tester, size: desktopSize);
    await tester.tapAt(dotOf(tester, 4));
    await settle(tester);
    FocusManager.instance.primaryFocus!.unfocus();
    await settle(tester);
    // As Tab arriving from elsewhere: no key reaches the graph first.
    tester
        .widgetList<Focus>(find.byType(Focus))
        .firstWhere((f) => f.focusNode?.debugLabel == 'Equalizer band 0')
        .focusNode!
        .requestFocus();
    await settle(tester);
    expect(
      find.byWidgetPredicate((w) => w is KFocusRing && w.focused),
      findsOneWidget,
    );
  });

  testWidgets('a screen reader hears where an off-step band will land', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await openEqualizer(tester, state: _on(_at(5, 2.3)));
    expect(
      tester.getSemantics(find.bySemanticsLabel('1 kHz').first),
      isSemantics(increasedValue: '+3 dB', decreasedValue: '+2 dB'),
    );
    semantics.dispose();
  });

  testWidgets('a preset card shows the keyboard focus ring', (tester) async {
    await openEqualizer(tester, size: _tall, state: _on(_at(5, 2)));
    Focus.of(
      tester.element(
        find.descendant(of: _card('Rock'), matching: find.text('Rock')),
      ),
    ).requestFocus();
    await tester.pump();
    await tester.pump();
    expect(
      find.descendant(
        of: _card('Rock'),
        matching: find.byWidgetPredicate((w) => w is KFocusRing && w.focused),
      ),
      findsOneWidget,
    );
  });

  testWidgets('a screen reader switches compare on and off', (tester) async {
    final semantics = tester.ensureSemantics();
    final host = await openEqualizer(
      tester,
      size: _tall,
      state: _on(_at(5, 2)),
    );
    Finder node(String label) => find.bySemanticsLabel(label).last;
    Future<void> activate(String label) async {
      tester.semantics.tap(find.semantics.byLabel(label).last);
      await settle(tester);
    }

    const off = 'Hold to hear the original';
    const on = 'Hearing the original';
    expect(
      tester.getSemantics(node(off)),
      isSemantics(isButton: true, hasToggledState: true, isToggled: false),
    );
    await activate(off);
    expect(host.heard.enabled, isFalse);
    expect(
      tester.getSemantics(node(on)),
      isSemantics(hasToggledState: true, isToggled: true),
    );
    await activate(on);
    expect(host.heard.enabled, isTrue);

    // The screen reader moving away gives it back too.
    await activate(off);
    tester.binding.renderViews.first.owner!.semanticsOwner!.performAction(
      tester.getSemantics(node(on)).id,
      SemanticsAction.didLoseAccessibilityFocus,
    );
    await settle(tester);
    expect(host.heard.enabled, isTrue);

    // Leaving the foreground gives it back.
    await activate(off);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(host.heard.enabled, isTrue);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle(tester);

    // And so does closing the page.
    await activate(off);
    Navigator.of(tester.element(_compare)).pop();
    await settle(tester);
    expect(host.heard.enabled, isTrue);
    expect(host.writes, 0);
    semantics.dispose();
  });

  testWidgets('a tap of compare within one frame gives the sound back', (
    tester,
  ) async {
    final host = await openEqualizer(
      tester,
      size: _tall,
      state: _on(_at(5, 2)),
    );
    await tester.tap(_compare);
    await settle(tester);
    expect(host.heard.enabled, isTrue);
  });

  testWidgets('a toggled compare is given back when focus leaves', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final host = await openEqualizer(
      tester,
      size: _tall,
      state: _on(_at(5, 2)),
    );
    Focus.of(
      tester.element(
        find.descendant(of: _compare, matching: find.byType(Text)),
      ),
    ).requestFocus();
    await tester.pump();
    tester.semantics.tap(find.semantics.byLabel('Hold to hear the original'));
    await settle(tester);
    expect(host.heard.enabled, isFalse);
    FocusManager.instance.primaryFocus!.unfocus();
    await tester.pump();
    await tester.pump();
    expect(host.heard.enabled, isTrue);
    semantics.dispose();
  });

  testWidgets('the wheel changes a band only when it has the focus', (
    tester,
  ) async {
    final host = await openEqualizer(
      tester,
      size: const Size(1400, 480),
      state: _on(_at(5, 2)),
    );
    final page = Scrollable.of(tester.element(find.byType(KSwitchRow)));
    final mouse = TestPointer(3, PointerDeviceKind.mouse);
    Future<void> wheel(Offset at, double by) async {
      await tester.sendEventToBinding(mouse.hover(at));
      await tester.sendEventToBinding(mouse.scroll(Offset(0, by)));
      await settle(tester);
    }

    await wheel(dotOf(tester, 5), 50);
    expect(host.writes, 0);
    expect(page.position.pixels, 50);
    await tester.tapAt(dotOf(tester, 5));
    await settle(tester);
    await wheel(dotOf(tester, 5), -50);
    expect(host.saved.gains[5], 2.5);
    expect(page.position.pixels, 50);
    // Another band is not the focused one.
    await wheel(dotOf(tester, 7), 50);
    expect(host.saved.gains[7], 0);
    expect(page.position.pixels, 100);
  });

  testWidgets('desktop: the graph card stands clear of the header', (
    tester,
  ) async {
    await openEqualizer(tester, size: desktopSize);
    final card = find.ancestor(
      of: find.byType(EqualizerGraph),
      matching: find.byType(Container),
    );
    final body = find.byType(EqualizerBody);
    expect(
      tester.getTopLeft(card.first).dy - tester.getTopLeft(body).dy,
      KSpace.x4,
    );
  });
}
