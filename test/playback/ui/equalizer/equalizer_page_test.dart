import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/domain/equalizer.dart';
import 'package:hilody/src/playback/state/equalizer_editor.dart';
import 'package:hilody/src/playback/ui/equalizer/equalizer_compare_button.dart';
import 'package:hilody/src/playback/ui/equalizer/equalizer_header.dart';
import 'package:hilody/src/playback/ui/equalizer/equalizer_now_row.dart';
import 'package:hilody/src/playback/ui/equalizer/equalizer_page.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/hilody_ui_finders.dart';
import 'equalizer_test_host.dart';

EqualizerState _rock() => EqualizerState(
  enabled: true,
  gains: EqualizerPreset.rock.gains,
  preset: 'rock',
);

final _mine = EqualizerUserPreset(
  id: 'me',
  name: 'My headphones',
  gains: const [4, 3, 1, 0, -1, 0, 2, 1, -2, 1],
);

/// The preset card named [name].
Finder _card(String name) =>
    find.byWidgetPredicate((w) => w is Semantics && w.properties.label == name);

Finder get _compare => find.byType(EqualizerCompareButton);

Finder get _reset =>
    find.ancestor(of: find.text('Reset'), matching: find.byType(FilledButton));

Finder _button(String tooltip) =>
    find.byWidgetPredicate((w) => w is KIconButton && w.tooltip == tooltip);

Future<void> _menu(WidgetTester tester, String row) async {
  await tester.tap(find.byType(KMoreButton));
  await settle(tester);
  await tester.tap(find.text(row));
  await settle(tester);
}

Future<void> _name(WidgetTester tester, String name) async {
  await tester.enterText(find.byType(TextField), name);
  await tester.pump();
}

bool _enabled(WidgetTester tester, String label) =>
    tester
        .widget<FilledButton>(
          find.ancestor(
            of: find.text(label),
            matching: find.byType(FilledButton),
          ),
        )
        .onPressed !=
    null;

void main() {
  testWidgets('phone: a full page, ← goes back to where it was opened', (
    tester,
  ) async {
    await openEqualizer(tester);
    expect(tester.getSize(find.byType(EqualizerPage)), phone);
    await tester.tap(_button('Back'));
    await settle(tester);
    expect(find.byType(EqualizerPage), findsNothing);
    expect(find.text('open'), findsOneWidget);
  });

  for (final (name, size) in [('phone', phone), ('desktop', desktopSize)]) {
    testWidgets('$name: a screen reader finds the switch by itself, not the '
        'whole page as one switch', (tester) async {
      final semantics = tester.ensureSemantics();
      await openEqualizer(tester, size: size);
      final toggle = tester.getSemantics(find.byType(EqualizerSwitch));
      expect(toggle.label, 'Equalizer');
      expect(toggle.rect.width, lessThan(100));
      semantics.dispose();
    });
  }

  testWidgets('desktop: a 640 dialog closed by ✕ or Esc', (tester) async {
    await openEqualizer(tester, size: desktopSize);
    expect(find.byType(EqualizerPage), findsNothing);
    // The card fills the box: 640 less the gutters and the card padding.
    expect(tester.getSize(_compare).width, 640 - 2 * 24 - 2 * 16);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
    expect(_compare, findsNothing);
    await tester.tap(find.text('open'));
    await settle(tester);
    await tester.tap(_button('Close'));
    await settle(tester);
    expect(_compare, findsNothing);
  });

  testWidgets('holding compare plays the original and release restores', (
    tester,
  ) async {
    final host = await openEqualizer(tester, state: _rock());
    await tester.ensureVisible(_compare);
    await tester.pump();
    var gesture = await tester.startGesture(tester.getCenter(_compare));
    await tester.pump();
    expect(host.heard.enabled, isFalse);
    expect(find.text('Hearing the original'), findsNWidgets(2));
    expect(painterOf(tester).ghost, isTrue);
    await gesture.up();
    await settle(tester);
    expect(host.heard, _rock());
    expect(painterOf(tester).ghost, isFalse);
    expect(host.writes, 0);

    // Sliding off the button gives it back before the finger lifts.
    gesture = await tester.startGesture(tester.getCenter(_compare));
    await tester.pump();
    await gesture.moveBy(const Offset(0, 120));
    await tester.pump();
    expect(host.heard, _rock());
    await gesture.up();
    await settle(tester);
  });

  testWidgets('closing the page while holding restores the sound', (
    tester,
  ) async {
    final host = await openEqualizer(tester, state: _rock());
    await tester.ensureVisible(_compare);
    await tester.pump();
    await tester.startGesture(tester.getCenter(_compare));
    await tester.pump();
    expect(host.heard.enabled, isFalse);
    Navigator.of(tester.element(_compare)).pop();
    await settle(tester);
    expect(_compare, findsNothing);
    expect(host.heard, _rock());
  });

  testWidgets('an editor let go of drops whatever was only heard', (
    tester,
  ) async {
    final host = await openEqualizer(tester, state: _rock());
    Navigator.of(tester.element(_compare)).pop();
    await settle(tester);
    // No widget gives the pointer back here: only disposal can.
    final editor = host.ui.container.listen(
      equalizerEditorProvider.notifier,
      (_, _) {},
    );
    editor.read().compare(true);
    await tester.pump();
    expect(host.heard.enabled, isFalse);
    editor.close();
    await settle(tester);
    expect(host.heard, _rock());
  });

  testWidgets('Space holds compare; losing focus lets go', (tester) async {
    final host = await openEqualizer(tester, state: _rock());
    await tester.ensureVisible(_compare);
    await tester.pump();
    Focus.of(
      tester.element(
        find.descendant(of: _compare, matching: find.byType(Text)),
      ),
    ).requestFocus();
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(host.heard.enabled, isFalse);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(host.heard, _rock());

    await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(host.heard.enabled, isFalse);
    FocusManager.instance.primaryFocus!.unfocus();
    await tester.pump();
    expect(host.heard, _rock());
    await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
  });

  testWidgets('flat: reset and compare are dimmed', (tester) async {
    await openEqualizer(tester);
    expect(_enabled(tester, 'Reset'), isFalse);
    expect(_enabled(tester, 'Hold to hear the original'), isFalse);
  });

  testWidgets('no song: the song row is gone and compare is dimmed', (
    tester,
  ) async {
    await openEqualizer(tester, state: _rock(), play: false);
    expect(find.byType(EqualizerNowRow), findsNothing);
    expect(_enabled(tester, 'Hold to hear the original'), isFalse);
  });

  testWidgets('the song row shows the playing song and pauses it', (
    tester,
  ) async {
    final host = await openEqualizer(tester);
    expect(find.byType(EqualizerNowRow), findsOneWidget);
    await host.ui.tap(tester, _button('Pause'));
    expect(_button('Play'), findsOneWidget);
  });

  testWidgets('a preset is applied; editing it leaves it, even undone', (
    tester,
  ) async {
    final host = await openEqualizer(tester, presets: [_mine]);
    // The user's own card comes first.
    expect(
      tester.getTopLeft(_card('My headphones')).dx,
      lessThan(tester.getTopLeft(_card('Flat')).dx),
    );
    await tapShown(tester, _card('Rock'));
    expect(host.saved, _rock());
    expect(bySelected('Rock'), findsOneWidget);
    expect(find.text('Edited'), findsNothing);
    await tapShown(tester, _button('Raise by 0.5 dB'));
    await tapShown(tester, _button('Lower by 0.5 dB'));
    expect(host.saved.gains, EqualizerPreset.rock.gains);
    expect(host.saved.preset, isNull);
    expect(bySelected('Rock'), findsNothing);
    // The name over the graph and the card that offers to save.
    expect(find.text('Edited'), findsNWidgets(2));
    expect(find.text('Save…'), findsOneWidget);
  });

  testWidgets('save, refuse a taken name, rename, delete and undo', (
    tester,
  ) async {
    final edited = EqualizerState(
      enabled: true,
      gains: const [3, 0, 0, 0, 0, 0, 0, 0, 0, 0],
      preset: null,
    );
    final host = await openEqualizer(tester, state: edited, presets: [_mine]);
    await tapShown(tester, find.text('Save…'));
    for (final taken in ['rock', 'my HEADPHONES']) {
      await _name(tester, taken);
      expect(find.text('A preset with this name exists'), findsOneWidget);
      expect(_enabled(tester, 'Save'), isFalse);
    }
    await _name(tester, '  ');
    expect(_enabled(tester, 'Save'), isFalse);
    await _name(tester, 'Car');
    await tester.tap(find.text('Save'));
    await settle(tester);
    expect(host.presets.map((p) => p.name), ['My headphones', 'Car']);
    expect(host.saved.preset, host.presets.last.id);
    expect(host.saved.gains, edited.gains);

    await _menu(tester, 'Rename…');
    await _name(tester, 'Bus');
    await tester.tap(find.text('Save'));
    await settle(tester);
    expect(host.presets.map((p) => p.name), ['My headphones', 'Bus']);

    final id = host.presets.last.id;
    await _menu(tester, 'Delete preset');
    expect(host.presets.map((p) => p.name), ['My headphones']);
    expect(host.saved.preset, isNull);
    expect(host.saved.gains, edited.gains);
    expect(find.text('Deleted “Bus”'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await settle(tester);
    expect(host.presets.map((p) => p.name), ['My headphones', 'Bus']);
    expect(host.saved.preset, id);
  });

  testWidgets('a built-in preset cannot be renamed or deleted', (tester) async {
    await openEqualizer(tester, state: _rock());
    await _menu(tester, 'Delete preset');
    expect(find.byType(SnackBar), findsNothing);
    // The menu is still open: the dimmed row did nothing.
    expect(find.text('Delete preset'), findsOneWidget);
    await tester.tap(find.text('Rename…'));
    await settle(tester);
    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.text('Save as preset…'));
    await settle(tester);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('reset goes flat and undo brings back levels and preset', (
    tester,
  ) async {
    final host = await openEqualizer(tester, state: _rock());
    await tapShown(tester, _reset);
    expect(host.saved.preset, 'flat');
    expect(host.saved.gains, EqualizerPreset.flat.gains);
    await tester.tap(find.text('Undo'));
    await settle(tester);
    expect(host.saved, _rock());
  });

  testWidgets('off: only the switch and ⋮ answer', (tester) async {
    final off = EqualizerState(gains: EqualizerPreset.rock.gains);
    final host = await openEqualizer(tester, state: off);
    for (final target in [_card('Flat'), _reset, _button('Raise by 0.5 dB')]) {
      await tester.ensureVisible(target);
      await tester.pump();
      await tester.tap(target, warnIfMissed: false);
      await settle(tester);
    }
    final gesture = await dragUp(tester, dotOf(tester, 2), 40);
    await gesture.up();
    await settle(tester);
    expect(host.writes, 0);
    // Tab reaches nothing under the header.
    for (var i = 0; i < 6; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
    }
    await settle(tester);
    expect(host.saved.gains, off.gains);
    await tester.tap(find.byType(KMoreButton));
    await settle(tester);
    expect(find.text('Delete preset'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
    await tester.tap(find.byType(KSwitch).first);
    await settle(tester);
    expect(host.saved.enabled, isTrue);
  });

  testWidgets('the automatic volume says what it lowers and can be off', (
    tester,
  ) async {
    final host = await openEqualizer(tester, state: _rock());
    final db = (_rock().reductionDb * 2).ceil() / 2;
    final shown = db == db.roundToDouble() ? '${db.round()}' : '$db';
    expect(find.textContaining('Lowering by $shown dB.'), findsOneWidget);
    await tapShown(tester, find.text('Lower the volume automatically'));
    expect(host.saved.autoVolume, isFalse);
    expect(find.textContaining('Off now.'), findsOneWidget);
  });

  testWidgets('200 % text on a small phone does not overflow', (tester) async {
    await openEqualizer(
      tester,
      size: const Size(360, 640),
      textScale: 2,
      presets: [
        EqualizerUserPreset(
          id: 'long',
          name: 'Loa Bluetooth phòng khách tầng hai',
          gains: const [1],
        ),
      ],
    );
    expect(tester.takeException(), isNull);
    // The knobs stand one under the other.
    final knobs = find.byType(KKnob);
    for (var i = 1; i < 3; i++) {
      expect(
        tester.getTopLeft(knobs.at(i)).dy,
        greaterThanOrEqualTo(tester.getBottomLeft(knobs.at(i - 1)).dy),
      );
    }
    // Scrolled to the end as well.
    await tester.ensureVisible(find.text('Lower the volume automatically'));
    await settle(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a low desktop window scrolls', (tester) async {
    await openEqualizer(tester, size: const Size(1400, 480), textScale: 2);
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.text('Lower the volume automatically'));
    await settle(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('animations off: the page is there at once', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await openEqualizer(tester);
    Navigator.of(tester.element(_compare)).pop();
    await settle(tester);
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump();
    expect(tester.getTopLeft(find.byType(EqualizerPage)), Offset.zero);
  });
}
