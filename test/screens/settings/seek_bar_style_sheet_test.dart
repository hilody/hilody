import 'dart:ui' show Tristate;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show Scrollable;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Dialog, TextButton;
import 'package:hilody/src/playback/domain/seek_bar_options.dart';
import 'package:hilody/src/playback/domain/seek_bar_style.dart';
import 'package:hilody/src/playback/domain/seek_style_tuning.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:hilody/src/playback/state/seek_bar_style_provider.dart';
import 'package:hilody/src/screens/settings/settings_routes.dart';

import '../../support/icon_button_finders.dart';
import '../../support/memory_settings_store.dart';
import 'support/settings_host.dart';

/// The semantics node labelled [label] whose enabled state is [enabled].
SemanticsFinder _button(String label, {required bool enabled}) =>
    find.semantics.byPredicate((node) {
      final data = node.getSemanticsData();
      return data.label.split('\n').contains(label) &&
          data.flagsCollection.isEnabled ==
              (enabled ? Tristate.isTrue : Tristate.isFalse);
    }, describeMatch: (_) => '${enabled ? 'enabled' : 'disabled'} "$label"');

/// Opens the customise sheet of the style card titled [card].
Future<SettingsHarness> _open(
  WidgetTester tester,
  String card, {
  Size size = const Size(400, 1500),
  double textScale = 1,
}) async {
  final h = await pumpSettings(
    tester,
    location: SettingsPaths.seekBar,
    size: size,
    reduceMotion: true,
    scaffold: true,
    textScale: textScale,
  );
  // Bars is chosen on first run; a first tap chooses another card, a second
  // tap on the chosen card opens its sheet.
  final style = find.byWidgetPredicate(
    (w) => w is KSeekStyleCard && w.title == card,
    description: 'the card $card',
  );
  for (var tap = card == 'Bars' ? 1 : 0; tap < 2; tap++) {
    await tester.ensureVisible(style);
    await tester.pumpAndSettle();
    await tester.tap(style);
    await tester.pumpAndSettle();
  }
  return h;
}

Future<void> _pick(WidgetTester tester, String label) async {
  await tester.ensureVisible(find.text(label));
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

void main() {
  for (final (name, size) in [
    ('mobile', const Size(400, 1500)),
    ('desktop', const Size(1400, 1500)),
  ]) {
    group(name, () {
      testWidgets('the wave group shows its three rows and writes at once', (
        tester,
      ) async {
        final h = await _open(tester, 'Mirror', size: size);
        expect(find.text('Customise · Mirror'), findsOneWidget);
        for (final row in ['Density', 'Unplayed part', 'Seek feedback']) {
          expect(find.text(row), findsOneWidget);
        }
        await _pick(tester, 'Dense');
        await _pick(tester, 'Outline');
        await _pick(tester, 'Jelly');
        expect(
          waveOptionsOf(
            h.container.read(seekStyleTuningProvider),
            SeekBarStyle.mirror,
          ),
          const WaveSeekOptions(
            density: WaveDensity.dense,
            rest: WaveRest.outline,
            feedback: WaveFeedback.jelly,
          ),
        );
        expect(h.store.read('playback.seek_bar_tuning'), {
          'mirror': {
            'density': 'dense',
            'rest': 'outline',
            'feedback': 'jelly',
          },
        });
      });

      testWidgets('the squiggle group shows its rows and the drift note only '
          'while the motion follows the music', (tester) async {
        final h = await _open(tester, 'Squiggle', size: size);
        for (final row in ['Wave height', 'Wave length', 'Motion', 'Thumb']) {
          expect(find.text(row), findsOneWidget);
        }
        const note = 'A track with no waveform drifts steadily.';
        expect(find.text(note), findsNothing);
        await _pick(tester, 'Follow music');
        expect(find.text(note), findsOneWidget);
        await _pick(tester, 'Still');
        expect(find.text(note), findsNothing);
        await _pick(tester, 'High');
        await _pick(tester, 'Long');
        await _pick(tester, 'Dot');
        expect(
          squiggleOptionsOf(
            h.container.read(seekStyleTuningProvider),
            SeekBarStyle.squiggle,
          ),
          const SquiggleSeekOptions(
            amplitude: SquiggleAmplitude.high,
            wavelength: SquiggleWavelength.long,
            motion: SquiggleMotion.still,
            thumb: SeekThumb.dot,
          ),
        );
      });

      testWidgets('the flat group shows its rows and writes at once', (
        tester,
      ) async {
        final h = await _open(tester, 'Flat bar', size: size);
        for (final row in [
          'Thickness',
          'Stroke',
          'Thumb',
          'Effect while playing',
        ]) {
          expect(find.text(row), findsOneWidget);
        }
        await _pick(tester, 'Thin');
        await _pick(tester, 'None');
        await _pick(tester, 'Comet');
        expect(
          flatOptionsOf(
            h.container.read(seekStyleTuningProvider),
            SeekBarStyle.flat,
          ),
          const FlatSeekOptions(
            thickness: FlatThickness.thin,
            thumb: SeekThumb.none,
            effect: FlatEffect.comet,
          ),
        );
      });
    });
  }

  testWidgets('reset is dim at the origin, lit after a change, resets all', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final h = await _open(tester, 'Bars');
    expect(_button('Reset Bars to default', enabled: false), findsOneWidget);
    await _pick(tester, 'Outline');
    expect(_button('Reset Bars to default', enabled: true), findsOneWidget);
    await tester.tap(byIconButton('Reset Bars to default'));
    await tester.pumpAndSettle();
    expect(h.container.read(seekStyleTuningProvider), SeekStyleTuning.empty);
    expect(_button('Reset Bars to default', enabled: false), findsOneWidget);
    // Still open: reset asks nothing and closes nothing.
    expect(find.text('Customise · Bars'), findsOneWidget);
    expect(find.byType(Dialog), findsNothing);
    semantics.dispose();
  });

  testWidgets('reset leaves the options of the other styles alone', (
    tester,
  ) async {
    final h = await _open(tester, 'Bars');
    await h.container
        .read(seekStyleTuningProvider.notifier)
        .update(
          (t) => t
              .withValue('squiggle', 'motion', 'still')
              .withValue('flat', 'effect', 'sparks')
              .withValue('dots', 'density', 'loose'),
        );
    await _pick(tester, 'Dense');
    await tester.tap(byIconButton('Reset Bars to default'));
    await tester.pumpAndSettle();
    final tuning = h.container.read(seekStyleTuningProvider);
    expect(waveOptionsOf(tuning, SeekBarStyle.bars), WaveSeekOptions.defaults);
    expect(
      squiggleOptionsOf(tuning, SeekBarStyle.squiggle),
      const SquiggleSeekOptions(motion: SquiggleMotion.still),
    );
    expect(
      flatOptionsOf(tuning, SeekBarStyle.flat),
      const FlatSeekOptions(effect: FlatEffect.sparks),
    );
    expect(
      waveOptionsOf(tuning, SeekBarStyle.dots).density,
      WaveDensity.loose,
      reason: 'Chấm keeps its own tuning',
    );
  });

  group('no row reset, no bottom reset', () {
    testWidgets('a changed row shows no reset text anywhere', (tester) async {
      final h = await _open(tester, 'Bars');
      await _pick(tester, 'Dense');
      await _pick(tester, 'Outline');
      expect(find.textContaining('Back to default'), findsNothing);
      expect(find.text('Reset all to default'), findsNothing);
      expect(
        find.descendant(
          of: find.byType(KCustomiseSheetFrame),
          matching: find.byType(TextButton),
        ),
        findsNothing,
      );
      expect(h.store.read('playback.seek_bar_tuning'), {
        'bars': {'density': 'dense', 'rest': 'outline'},
      });
    });

    testWidgets('picking the origin value again dims the reset', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final h = await _open(tester, 'Bars');
      await _pick(tester, 'Dense');
      expect(_button('Reset Bars to default', enabled: true), findsOneWidget);
      await _pick(tester, 'Medium');
      expect(_button('Reset Bars to default', enabled: false), findsOneWidget);
      expect(h.container.read(seekStyleTuningProvider), SeekStyleTuning.empty);
      semantics.dispose();
    });

    testWidgets('the flat bar has a Stroke row', (tester) async {
      final h = await _open(tester, 'Flat bar');
      final sheet = find.byType(KCustomiseSheetFrame);
      for (final label in ['Solid', 'Dots', 'Dashes']) {
        expect(
          find.descendant(of: sheet, matching: find.text(label)),
          findsOneWidget,
        );
      }
      await tester.tap(find.descendant(of: sheet, matching: find.text('Dots')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Back to default'), findsNothing);
      expect(h.store.read('playback.seek_bar_tuning'), {
        'flat': {'stroke': 'dots'},
      });
    });

    testWidgets('only the flat bar has a Stroke row', (tester) async {
      await _open(tester, 'Squiggle');
      expect(find.text('Stroke'), findsNothing);
    });
  });

  group('reset', () {
    testWidgets('removes the entry of the style only and says so', (
      tester,
    ) async {
      final h = await _open(tester, 'Bars');
      await h.container
          .read(seekStyleTuningProvider.notifier)
          .update((t) => t.withValue('dots', 'density', 'loose'));
      await _pick(tester, 'Dense');
      await tester.tap(byIconButton('Reset Bars to default'));
      await tester.pumpAndSettle();
      expect(h.store.read('playback.seek_bar_tuning'), {
        'dots': {'density': 'loose'},
      });
      expect(find.text('Bars set to default.'), findsOneWidget);
    });

    testWidgets('Undo puts the exact previous values back', (tester) async {
      final h = await _open(tester, 'Bars');
      await _pick(tester, 'Dense');
      await _pick(tester, 'Outline');
      final before = h.store.read('playback.seek_bar_tuning');
      await tester.tap(byIconButton('Reset Bars to default'));
      await tester.pumpAndSettle();
      expect(h.container.read(seekStyleTuningProvider), SeekStyleTuning.empty);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(h.store.read('playback.seek_bar_tuning'), before);
      expect(h.container.read(seekStyleTuningProvider).entryOf('bars'), {
        'density': 'dense',
        'rest': 'outline',
      });
    });

    testWidgets('phone size: the toast and Undo are over the bottom sheet', (
      tester,
    ) async {
      final h = await _open(tester, 'Bars');
      await _pick(tester, 'Dense');
      final before = h.store.read('playback.seek_bar_tuning');
      await tester.tap(byIconButton('Reset Bars to default'));
      await tester.pumpAndSettle();
      final sheet = tester.getRect(find.byType(KCustomiseSheetFrame));
      final toast = tester.getRect(find.text('Bars set to default.'));
      expect(toast.top, greaterThanOrEqualTo(sheet.top));
      expect(toast.bottom, lessThanOrEqualTo(sheet.bottom));
      expect(find.text('Undo').hitTestable(), findsOneWidget);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(h.store.read('playback.seek_bar_tuning'), before);
    });

    testWidgets('Undo is skipped when the user edited after the reset', (
      tester,
    ) async {
      final h = await _open(tester, 'Bars');
      await _pick(tester, 'Dense');
      await tester.tap(byIconButton('Reset Bars to default'));
      await tester.pumpAndSettle();
      await _pick(tester, 'Outline');
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(h.store.read('playback.seek_bar_tuning'), {
        'bars': {'rest': 'outline'},
      });
    });
  });

  group('fallback switch', () {
    testWidgets('the wave styles have none', (tester) async {
      await _open(tester, 'Bars');
      expect(find.text('Fallback style ★'), findsNothing);
    });

    testWidgets('the style that holds the star has it on and locked', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final h = await _open(tester, 'Flat bar');
      final node = tester.getSemantics(find.text('Fallback style ★').first);
      expect(
        find.semantics.byPredicate(
          (n) =>
              n.getSemanticsData().label.contains('Fallback style ★') &&
              n.getSemanticsData().flagsCollection.isEnabled ==
                  Tristate.isFalse &&
              n.getSemanticsData().flagsCollection.isToggled == Tristate.isTrue,
          describeMatch: (_) => 'locked, on',
        ),
        findsWidgets,
        reason: 'node ${node.id}',
      );
      await tester.tap(find.text('Fallback style ★'));
      await tester.pumpAndSettle();
      expect(h.store.read('playback.seek_bar_fallback'), isNull);
      semantics.dispose();
    });

    testWidgets('turning it on in the other style moves the star and says so', (
      tester,
    ) async {
      final h = await _open(tester, 'Squiggle');
      await tester.ensureVisible(find.text('Fallback style ★'));
      await tester.tap(find.text('Fallback style ★'));
      await tester.pumpAndSettle();
      expect(h.store.read('playback.seek_bar_fallback'), 'squiggle');
      expect(find.text('★ Fallback style: Squiggle.'), findsOneWidget);
      // Now it holds the star: locked, and the chosen style is untouched.
      expect(
        find.text(
          'Used while a track has no waveform. There is always one fallback: '
          'turn it on in another style to replace it.',
        ),
        findsOneWidget,
      );
      expect(h.store.read('playback.seek_bar_style'), 'squiggle');
    });

    testWidgets('aligns horizontally with the segmented option rows', (
      tester,
    ) async {
      await _open(tester, 'Flat bar');
      final sheet = find.byType(KCustomiseSheetFrame);
      final sheetRect = tester.getRect(sheet);
      final optionTitle = tester.getRect(
        find.descendant(of: sheet, matching: find.text('Thickness')),
      );
      final fallbackTitle = tester.getRect(
        find.descendant(of: sheet, matching: find.text('Fallback style ★')),
      );
      final switchRect = tester.getRect(
        find.descendant(of: sheet, matching: find.byType(KSwitch)),
      );
      expect(
        fallbackTitle.left,
        moreOrLessEquals(optionTitle.left, epsilon: 1),
      );
      expect(
        switchRect.right,
        moreOrLessEquals(sheetRect.right - KSpace.x6, epsilon: 1),
      );
    });
  });

  testWidgets('keyboard order: reset, close, rows, the star switch', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _open(tester, 'Squiggle', size: const Size(1400, 1500));
    await _pick(tester, 'Still');
    final focused = find.semantics.byPredicate(
      (n) => n.getSemanticsData().flagsCollection.isFocused == Tristate.isTrue,
      describeMatch: (_) => 'focused node',
    );
    String label() => focused.evaluate().isEmpty
        ? ''
        : focused.evaluate().first.getSemanticsData().label.split('\n').first;
    final order = <String>[];
    for (var i = 0; i < 200; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final l = label();
      if (l.isNotEmpty && (order.isEmpty || order.last != l)) order.add(l);
      if (l.contains('Fallback style')) break;
    }
    expect(order.first, 'Reset Squiggle to default');
    expect(order[1], 'Close');
    expect(order.last, contains('Fallback style'));
    expect(order.any((l) => l.contains('Back to default')), isFalse);
    semantics.dispose();
  });

  group('phone-size window: the body scrolls to the footer and the switch', () {
    // Opened from the Customise button under the row of styles, which large
    // text puts below the fold.
    Future<SettingsHarness> openFromRow(
      WidgetTester tester,
      SeekBarStyle style,
      double textScale,
    ) async {
      final store = MemorySettingsStore();
      await store.write('playback.seek_bar_style', style.name);
      final h = await pumpSettings(
        tester,
        location: SettingsPaths.seekBar,
        size: const Size(400, 800),
        reduceMotion: true,
        scaffold: true,
        textScale: textScale,
        store: store,
      );
      await tester.scrollUntilVisible(
        find.text('Customise'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Customise'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Customise'));
      await tester.pumpAndSettle();
      return h;
    }

    Finder inSheet(Finder f) =>
        find.descendant(of: find.byType(KCustomiseSheetFrame), matching: f);

    Future<void> reach(WidgetTester tester, Finder target) =>
        tester.scrollUntilVisible(
          target,
          200,
          scrollable: inSheet(find.byType(Scrollable)).first,
        );

    for (final scale in [1.0, 2.0]) {
      testWidgets('flat bar at ${scale * 100} % text: the header reset works', (
        tester,
      ) async {
        final h = await openFromRow(tester, SeekBarStyle.flat, scale);
        await reach(tester, inSheet(find.text('Dots')));
        await tester.tap(inSheet(find.text('Dots')));
        await tester.pumpAndSettle();
        expect(
          h.container.read(seekStyleTuningProvider),
          isNot(SeekStyleTuning.empty),
        );
        await tester.tap(byIconButton('Reset Flat bar to default'));
        await tester.pumpAndSettle();
        expect(
          h.container.read(seekStyleTuningProvider),
          SeekStyleTuning.empty,
        );
        expect(tester.takeException(), isNull);
      });

      testWidgets('squiggle at ${scale * 100} % text: the star switch works', (
        tester,
      ) async {
        final h = await openFromRow(tester, SeekBarStyle.squiggle, scale);
        await reach(tester, find.text('Fallback style ★'));
        await tester.tap(find.text('Fallback style ★'));
        await tester.pumpAndSettle();
        expect(h.store.read('playback.seek_bar_fallback'), 'squiggle');
        expect(tester.takeException(), isNull);
      });
    }
  });

  testWidgets('200 % text: the flat sheet has no overflow', (tester) async {
    await _open(tester, 'Flat bar', textScale: 2, size: const Size(400, 4000));
    await tester.tap(
      find.descendant(
        of: find.byType(KCustomiseSheetFrame),
        matching: find.text('Dots'),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('desktop: the toast is drawn over the side sheet, not under it', (
    tester,
  ) async {
    await _open(tester, 'Bars', size: const Size(1400, 1500));
    await _pick(tester, 'Dense');
    await tester.tap(byIconButton('Reset Bars to default'));
    await tester.pumpAndSettle();
    final toast = find.text('Bars set to default.');
    expect(toast, findsOneWidget);
    // Inside the side sheet's own area, not centred on the window under it.
    final sheet = tester.getRect(find.byType(KCustomiseSheetFrame));
    final rect = tester.getRect(toast);
    expect(rect.left, greaterThanOrEqualTo(sheet.left));
    expect(rect.right, lessThanOrEqualTo(sheet.right));
  });

  testWidgets('Esc closes the sheet', (tester) async {
    await _open(tester, 'Bars', size: const Size(1400, 900));
    expect(find.text('Customise · Bars'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Customise · Bars'), findsNothing);
  });

  testWidgets('the close button closes the sheet', (tester) async {
    await _open(tester, 'Bars', size: const Size(1400, 900));
    await tester.tap(byIconButton('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Customise · Bars'), findsNothing);
  });

  testWidgets('a tap on the scrim closes the sheet', (tester) async {
    await _open(tester, 'Bars');
    await tester.tapAt(const Offset(200, 20));
    await tester.pumpAndSettle();
    expect(find.text('Customise · Bars'), findsNothing);
  });

  testWidgets('Back closes the sheet', (tester) async {
    await _open(tester, 'Bars');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Customise · Bars'), findsNothing);
  });

  testWidgets('the sheet preview follows a changed row', (tester) async {
    await _open(tester, 'Bars');
    KWaveLook look() => tester
        .widget<KWaveformSeekBar>(
          find.descendant(
            of: find.byType(KCustomiseSheetFrame),
            matching: find.byType(KWaveformSeekBar),
          ),
        )
        .look;
    expect(look().density, KWaveDensity.mid);
    await _pick(tester, 'Dense');
    expect(look().density, KWaveDensity.dense);
  });

  testWidgets('focus returns to the card that opened the sheet', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpSettings(
      tester,
      location: SettingsPaths.seekBar,
      size: const Size(1400, 1000),
      reduceMotion: true,
    );
    final focused = find.semantics.byPredicate(
      (n) => n.getSemanticsData().flagsCollection.isFocused == Tristate.isTrue,
      describeMatch: (_) => 'focused node',
    );
    String label() => focused.evaluate().isEmpty
        ? ''
        : focused.evaluate().first.getSemanticsData().label;
    for (var i = 0; i < 80 && !label().startsWith('Bars'); i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    expect(label(), startsWith('Bars'));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('Customise · Bars'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Customise · Bars'), findsNothing);
    expect(label(), startsWith('Bars'));
    semantics.dispose();
  });
}
