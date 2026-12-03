import 'dart:ui' show Tristate;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/playback/domain/seek_bar_options.dart';
import 'package:kanaru/src/playback/domain/seek_bar_style.dart';
import 'package:kanaru/src/playback/domain/seek_style_tuning.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:kanaru/src/playback/state/seek_bar_style_provider.dart';
import 'package:kanaru/src/screens/settings/settings_routes.dart';

import '../../support/icon_button_finders.dart';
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
  Size size = const Size(400, 900),
}) async {
  final h = await pumpSettings(
    tester,
    location: SettingsPaths.seekBar,
    size: size,
    reduceMotion: true,
  );
  // Bars is chosen on first run; a first tap chooses another card, a second
  // tap on the chosen card opens its sheet.
  if (card != 'Bars') {
    await tester.ensureVisible(find.text(card));
    await tester.tap(find.text(card));
    await tester.pumpAndSettle();
  }
  await tester.ensureVisible(find.text(card));
  await tester.tap(find.text(card));
  await tester.pumpAndSettle();
  return h;
}

Future<void> _pick(WidgetTester tester, String label) async {
  await tester.ensureVisible(find.text(label));
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

void main() {
  for (final (name, size) in [
    ('mobile', const Size(400, 900)),
    ('desktop', const Size(1400, 900)),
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
        for (final row in ['Thickness', 'Thumb', 'Effect while playing']) {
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

  testWidgets('reset writes the defaults and disables itself', (tester) async {
    final semantics = tester.ensureSemantics();
    final h = await _open(tester, 'Bars');
    expect(_button('Reset to default', enabled: false), findsOneWidget);
    await _pick(tester, 'Outline');
    expect(_button('Reset to default', enabled: true), findsOneWidget);
    await tester.tap(find.text('Reset to default'));
    await tester.pumpAndSettle();
    expect(h.container.read(seekStyleTuningProvider), SeekStyleTuning.empty);
    expect(_button('Reset to default', enabled: false), findsOneWidget);
    // Still open: reset asks nothing and closes nothing.
    expect(find.text('Customise · Bars'), findsOneWidget);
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
    await tester.tap(find.text('Reset to default'));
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

  testWidgets('Esc closes the sheet', (tester) async {
    await _open(tester, 'Bars', size: const Size(1400, 900));
    expect(find.text('Customise · Bars'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Customise · Bars'), findsNothing);
  });

  testWidgets('the close button closes the sheet', (tester) async {
    await _open(tester, 'Bars');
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
