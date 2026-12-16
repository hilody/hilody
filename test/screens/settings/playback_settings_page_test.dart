import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/platform/state/system_audio_provider.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/screens/settings/settings_routes.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../playback/support/controller_harness.dart';
import '../../support/fake_system_audio.dart';
import '../../support/icon_button_finders.dart';
import 'support/settings_host.dart';

const _listenKey = 'playback.listen_rule';

/// The slider whose spoken value is [label] (its live label).
Finder bySliderValue(String label) => find.byWidgetPredicate(
  (widget) =>
      widget is Slider &&
      widget.semanticFormatterCallback?.call(widget.value) == label,
  description: 'Slider at "$label"',
);

/// The listen row's line under the title, read from the row's own subtree.
Finder _listenRow() => find.ancestor(
  of: find.text('Count a listen after'),
  matching: find.byType(SetupValueRow),
);

SetupValueRow _row(WidgetTester tester) =>
    tester.widget<SetupValueRow>(_listenRow());

void main() {
  const tall = Size(400, 1800);

  Future<SettingsHarness> open(WidgetTester tester, {Size size = tall}) =>
      pumpSettings(tester, location: SettingsPaths.playback, size: size);

  testWidgets('shows the three blocks; gapless and crossfade are soon', (
    tester,
  ) async {
    await open(tester);
    for (final text in [
      'Playback',
      'Gapless playback',
      'Fade in when playing',
      'Fade out when pausing',
      'Previous button',
      'Crossfade',
      'ReplayGain',
      'Record listening history',
      'Count a listen after',
    ]) {
      expect(find.text(text), findsAtLeastNWidgets(1), reason: text);
    }
    // Output device is desktop only.
    expect(find.text('Output device'), findsNothing);
    // Gapless and crossfade.
    expect(find.text('Coming soon'), findsNWidgets(2));
  });

  testWidgets('dependent sound rows are hidden while ReplayGain is off', (
    tester,
  ) async {
    await pumpSettings(
      tester,
      location: SettingsPaths.playback,
      size: const Size(400, 1600),
    );
    expect(find.text('ReplayGain'), findsOneWidget);
    expect(find.text('Preamp'), findsNothing);
    expect(find.text('Prevent clipping'), findsNothing);
    expect(find.textContaining('Turn on ReplayGain'), findsNothing);
  });

  testWidgets('desktop adds the output device row, coming soon', (
    tester,
  ) async {
    await open(tester, size: const Size(1400, 1800));
    expect(find.text('Output device'), findsOneWidget);
    expect(find.text('Coming soon'), findsNWidgets(3));
  });

  group('ReplayGain', () {
    SetupValueRow valueRow(WidgetTester tester, String title) =>
        tester.widget<SetupValueRow>(
          find.ancestor(
            of: find.text(title),
            matching: find.byType(SetupValueRow),
          ),
        );

    KSwitchRow clippingRow(WidgetTester tester) => tester.widget<KSwitchRow>(
      find.ancestor(
        of: find.text('Prevent clipping'),
        matching: find.byType(KSwitchRow),
      ),
    );

    testWidgets('off by default: dependent rows are hidden', (tester) async {
      await open(tester);
      expect(find.text('Preamp'), findsNothing);
      expect(find.text('Prevent clipping'), findsNothing);
    });

    testWidgets('the mode picker writes the key and unlocks the rows', (
      tester,
    ) async {
      final h = await open(tester);
      await tester.tap(find.text('ReplayGain'));
      await tester.pumpAndSettle();
      expect(find.text('Every track equally loud'), findsOneWidget);
      await tester.tap(find.text('By album'));
      await tester.pumpAndSettle();
      expect(h.store.read('playback.replay_gain_mode'), 'album');
      expect(valueRow(tester, 'Preamp').enabled, isTrue);
      expect(clippingRow(tester).onChanged, isNotNull);

      // Off again: the rows leave, the chosen preamp is kept.
      await h.store.write('playback.replay_gain_preamp_db', -6);
      await h.store.write('playback.replay_gain_mode', 'off');
      await tester.pumpAndSettle();
      expect(find.text('Preamp'), findsNothing);
      expect(find.text('Prevent clipping'), findsNothing);
      await h.store.write('playback.replay_gain_mode', 'track');
      await tester.pumpAndSettle();
      expect(h.store.read('playback.replay_gain_preamp_db'), -6);
      expect(find.text('−6 dB'), findsOneWidget);
    });

    testWidgets('the preamp picker writes the number', (tester) async {
      final h = await open(tester);
      await h.store.write('playback.replay_gain_mode', 'track');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Preamp'));
      await tester.pumpAndSettle();
      expect(find.text('Default'), findsOneWidget);
      await tester.tap(find.text('−6 dB'));
      await tester.pumpAndSettle();
      expect(h.store.read('playback.replay_gain_preamp_db'), -6);
      expect(find.text('−6 dB'), findsOneWidget);
    });

    testWidgets('a stored off-grid preamp shows the nearest preset', (
      tester,
    ) async {
      final h = await open(tester);
      await h.store.write('playback.replay_gain_mode', 'track');
      await h.store.write('playback.replay_gain_preamp_db', 2.2);
      await tester.pumpAndSettle();
      expect(find.text('+3 dB'), findsOneWidget);
    });

    testWidgets('the clipping switch writes the key', (tester) async {
      final h = await open(tester);
      await h.store.write('playback.replay_gain_mode', 'track');
      await tester.pumpAndSettle();
      expect(clippingRow(tester).value, isTrue);
      await tester.tap(find.text('Prevent clipping'));
      await tester.pumpAndSettle();
      expect(h.store.read('playback.replay_gain_prevent_clipping'), false);
      expect(clippingRow(tester).value, isFalse);
    });
  });

  group('Fades', () {
    String? valueOf(WidgetTester tester, String title) {
      final row = tester.widget<SetupValueRow>(
        find.ancestor(
          of: find.text(title),
          matching: find.byType(SetupValueRow),
        ),
      );
      return (row.value as Text).data;
    }

    for (final (name, size) in [
      ('mobile', const Size(400, 1800)),
      ('desktop', const Size(1400, 1800)),
    ]) {
      testWidgets('both rows are live and Off by default, $name', (
        tester,
      ) async {
        await open(tester, size: size);
        for (final title in ['Fade in when playing', 'Fade out when pausing']) {
          expect(valueOf(tester, title), 'Off', reason: title);
          expect(
            tester
                .widget<SetupValueRow>(
                  find.ancestor(
                    of: find.text(title),
                    matching: find.byType(SetupValueRow),
                  ),
                )
                .enabled,
            isTrue,
            reason: title,
          );
        }
      });
    }

    testWidgets('the fade-in slider steps through the lengths and saves', (
      tester,
    ) async {
      final h = await open(tester);
      await tester.tap(find.text('Fade in when playing'));
      await tester.pumpAndSettle();
      expect(find.byType(Slider), findsOneWidget);
      expect(bySliderValue('Off'), findsOneWidget);
      for (final (ms, label) in [
        (100, '100 ms'),
        (200, '200 ms'),
        (300, '300 ms'),
        (500, '500 ms'),
        (1000, '1 second'),
      ]) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pumpAndSettle();
        expect(bySliderValue(label), findsOneWidget, reason: label);
        expect(h.store.read('playback.fade_in_ms'), ms);
        expect(valueOf(tester, 'Fade in when playing'), label);
      }
      // The other row is untouched.
      expect(valueOf(tester, 'Fade out when pausing'), 'Off');
      expect(h.store.read('playback.fade_out_ms'), isNull);
    });

    testWidgets('the fade-out slider writes its own key', (tester) async {
      final h = await open(tester);
      await tester.tap(find.text('Fade out when pausing'));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.end);
      await tester.pumpAndSettle();
      expect(h.store.read('playback.fade_out_ms'), 1000);
      expect(valueOf(tester, 'Fade out when pausing'), '1 second');
      expect(h.store.read('playback.fade_in_ms'), isNull);

      // Back to Off.
      await tester.sendKeyEvent(LogicalKeyboardKey.home);
      await tester.pumpAndSettle();
      expect(h.store.read('playback.fade_out_ms'), 0);
      expect(valueOf(tester, 'Fade out when pausing'), 'Off');
    });

    testWidgets('dragging a fade slider saves once the user lets go', (
      tester,
    ) async {
      final h = await open(tester);
      await tester.tap(find.text('Fade in when playing'));
      await tester.pumpAndSettle();
      final slider = find.byType(Slider);
      final drag = await tester.startGesture(tester.getCenter(slider));
      await drag.moveTo(tester.getRect(slider).centerRight);
      await tester.pumpAndSettle();
      expect(h.store.read('playback.fade_in_ms'), isNull);
      await drag.up();
      await tester.pumpAndSettle();
      expect(h.store.read('playback.fade_in_ms'), 1000);
    });

    testWidgets('a stored length off the presets shows the nearest one', (
      tester,
    ) async {
      final h = await open(tester);
      await h.store.write('playback.fade_in_ms', 450);
      await h.store.write('playback.fade_out_ms', 'x');
      await tester.pumpAndSettle();
      expect(valueOf(tester, 'Fade in when playing'), '500 ms');
      expect(valueOf(tester, 'Fade out when pausing'), 'Off');
    });
  });

  group('Pause at zero', () {
    const title = 'Pause when volume reaches 0';
    const resume = 'Resume when volume increases';
    for (final size in [tall, const Size(1400, 1800)]) {
      testWidgets('defaults, order and dependent row at ${size.width}', (
        tester,
      ) async {
        final h = await open(tester, size: size);
        double top(String text) => tester.getTopLeft(find.text(text)).dy;
        expect(top('Fade out when pausing'), lessThan(top(title)));
        expect(top(title), lessThan(top(resume)));
        expect(top(resume), lessThan(top('Previous button')));
        expect(find.text('Also when muted.'), findsOneWidget);
        expect(find.text('5 minutes'), findsOneWidget);
        await tester.tap(find.text(title));
        await tester.pumpAndSettle();
        expect(h.store.read('playback.pause_at_silence'), false);
        expect(find.text(resume), findsNothing);
        await tester.tap(find.text(title));
        await tester.pumpAndSettle();
        expect(h.store.read('playback.pause_at_silence'), true);
        expect(find.text(resume), findsOneWidget);
      });

      testWidgets('resume slider saves each stop at ${size.width}', (
        tester,
      ) async {
        final h = await open(tester, size: size);
        await tester.tap(find.text(resume));
        await tester.pumpAndSettle();
        expect(find.byType(Slider), findsOneWidget);
        expect(bySliderValue('5 minutes'), findsOneWidget);
        for (final (minutes, label) in [
          (0, 'Never'),
          (1, '1 minute'),
          (2, '2 minutes'),
          (5, '5 minutes'),
          (10, '10 minutes'),
          (15, '15 minutes'),
          (30, '30 minutes'),
          (60, '1 hour'),
          (-1, 'Always'),
        ]) {
          await tester.sendKeyEvent(
            minutes == 0
                ? LogicalKeyboardKey.home
                : LogicalKeyboardKey.arrowRight,
          );
          await tester.pumpAndSettle();
          expect(bySliderValue(label), findsOneWidget, reason: label);
          expect(h.store.read('playback.resume_after_silence_min'), minutes);
        }
      });
    }
  });

  group('Previous button', () {
    testWidgets('default value, then the picker writes the key', (
      tester,
    ) async {
      final h = await open(tester);
      expect(find.text('Always go to the previous track'), findsOneWidget);
      await tester.tap(find.text('Previous button'));
      await tester.pumpAndSettle();
      expect(find.text('Default'), findsOneWidget);
      await tester.tap(find.text('Restart after 3 seconds'));
      await tester.pumpAndSettle();
      expect(h.store.read('playback.previous_button'), 'restartAfter3s');
      expect(find.text('Restart after 3 seconds'), findsOneWidget);
      expect(find.text('Always go to the previous track'), findsNothing);
    });

    testWidgets('an unknown stored value reads as the default', (tester) async {
      final h = await open(tester);
      await h.store.write('playback.previous_button', 'nope');
      await tester.pumpAndSettle();
      expect(find.text('Always go to the previous track'), findsOneWidget);
    });
  });

  group('Listen rule', () {
    testWidgets('value line follows the stored rule', (tester) async {
      final h = await open(tester);
      expect(find.text('4 minutes or 50 %'), findsOneWidget);
      await h.store.write(_listenKey, {'afterMs': 0, 'percent': 100});
      await tester.pumpAndSettle();
      expect(find.text('Listen to the end'), findsOneWidget);
      await h.store.write(_listenKey, {'afterMs': 0, 'percent': 50});
      await tester.pumpAndSettle();
      expect(find.text('50 % of the track'), findsOneWidget);
      await h.store.write(_listenKey, {'afterMs': 90000, 'percent': 100});
      await tester.pumpAndSettle();
      expect(find.text('1 min 30 s or the whole track'), findsOneWidget);
      await h.store.write(_listenKey, {'afterMs': 600000, 'percent': 75});
      await tester.pumpAndSettle();
      expect(find.text('10 minutes or 75 %'), findsOneWidget);
    });

    testWidgets('a bad stored rule reads as the default', (tester) async {
      final h = await open(tester);
      await h.store.write(_listenKey, {'afterMs': 'x'});
      await tester.pumpAndSettle();
      expect(find.text('4 minutes or 50 %'), findsOneWidget);
    });

    testWidgets('the sheet shows both sliders; each keeps the other', (
      tester,
    ) async {
      final h = await open(tester);
      await tester.tap(find.text('Count a listen after').first);
      await tester.pumpAndSettle();
      expect(
        find.text(
          'A track counts as a listen when it reaches whichever '
          'comes first. Default: 4 minutes or 50 %.',
        ),
        findsOneWidget,
      );
      expect(find.byType(Slider), findsNWidgets(2));
      expect(bySliderValue('After 4 minutes of listening'), findsOneWidget);
      expect(bySliderValue('or after 50 % of the track'), findsOneWidget);

      // Focus is on the first (time) slider: one stop right = 5 minutes.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(h.store.read(_listenKey), {'afterMs': 300000, 'percent': 50});
      // Home = "Not used".
      await tester.sendKeyEvent(LogicalKeyboardKey.home);
      await tester.pumpAndSettle();
      expect(h.store.read(_listenKey), {'afterMs': 0, 'percent': 50});

      // Move the percent slider: the time part stays 0.
      await tester.tap(find.byType(Slider).last);
      await tester.pumpAndSettle();
      final stored = h.store.read(_listenKey)! as Map;
      expect(stored['afterMs'], 0);
    });

    testWidgets('hidden while history is off, back when it is on', (
      tester,
    ) async {
      final h = await open(tester);
      expect(_listenRow(), findsOneWidget);
      await tester.tap(find.text('Record listening history'));
      await tester.pumpAndSettle();
      expect(h.store.read('playback.history_enabled'), false);
      expect(find.text('Count a listen after'), findsNothing);
      expect(find.textContaining('Turn on Record'), findsNothing);
      expect(
        find.textContaining('Listening history you already have is kept'),
        findsOneWidget,
      );
      expect(find.byType(Slider), findsNothing);
      // On again: the row is back.
      await tester.tap(find.text('Record listening history'));
      await tester.pumpAndSettle();
      expect(h.store.read('playback.history_enabled'), true);
      expect(_row(tester).enabled, isTrue);
    });
  });

  group('Own volume', () {
    const title = "Hilody's own volume";

    KSwitchRow ownRow(WidgetTester tester) => tester.widget<KSwitchRow>(
      find.ancestor(of: find.text(title), matching: find.byType(KSwitchRow)),
    );

    testWidgets('absent where the system has no volume of its own', (
      tester,
    ) async {
      await open(tester);
      expect(find.text(title), findsNothing);
      await open(tester, size: const Size(1400, 1800));
      expect(find.text(title), findsNothing);
    });

    for (final (name, size) in [
      ('mobile', const Size(400, 1800)),
      ('desktop', const Size(1400, 1800)),
    ]) {
      testWidgets('first row of the sound block with its line, $name', (
        tester,
      ) async {
        await pumpSettings(
          tester,
          location: SettingsPaths.playback,
          size: size,
          overrides: [systemAudioProvider.overrideWithValue(FakeSystemAudio())],
        );
        expect(find.text(title), findsOneWidget);
        expect(
          find.text(
            'Finer control, and other apps\' volume stays as it is. The '
            "phone's volume buttons still change the system volume.",
          ),
          findsOneWidget,
        );
        expect(find.byIcon(KIcons.ownVolume), findsOneWidget);
        expect(ownRow(tester).value, isFalse);
        double top(String text) => tester.getTopLeft(find.text(text)).dy;
        expect(top('Sound'), lessThan(top(title)));
        expect(top(title), lessThan(top('ReplayGain')));
        if (size.width > 1000) {
          expect(top(title), lessThan(top('Output device')));
        }
        expect(
          find.text('Coming soon'),
          findsNWidgets(size.width > 1000 ? 3 : 2),
        );
      });
    }

    testWidgets('the switch sets the setting and the engine level follows', (
      tester,
    ) async {
      final h = (await tester.runAsync(
        () => Harness.create(systemVolume: true),
      ))!;
      addTearDown(() => tester.runAsync(h.close));
      await tester.runAsync(() async {
        await h.play();
        await h.c.setVolume(40);
        await h.settle();
      });
      await pumpSettings(
        tester,
        location: SettingsPaths.playback,
        size: const Size(400, 1800),
        store: h.settings,
        overrides: [
          systemAudioProvider.overrideWithValue(FakeSystemAudio()),
          playerControllerProvider.overrideWithValue(h.c),
        ],
      );
      List<String> volumes() =>
          h.engine.commands.where((c) => c.startsWith('volume:')).toList();
      h.engine.commands.clear();
      await tester.runAsync(() async {
        await tester.tap(find.text(title));
        await h.settle();
      });
      await tester.pumpAndSettle();
      expect(h.settings.read('playback.own_volume'), isTrue);
      expect(volumes(), ['volume:40'], reason: 'the own level is back on');
      expect(ownRow(tester).value, isTrue);
      await tester.runAsync(() async {
        await tester.tap(find.text(title));
        await h.settle();
      });
      await tester.pumpAndSettle();
      expect(h.settings.read('playback.own_volume'), isFalse);
      expect(volumes().last, 'volume:100', reason: 'the system level rules');
      expect(ownRow(tester).value, isFalse);
    });

    testWidgets('building the page creates no player', (tester) async {
      await pumpSettings(
        tester,
        location: SettingsPaths.playback,
        size: const Size(400, 1800),
        overrides: [
          systemAudioProvider.overrideWithValue(FakeSystemAudio()),
          playerControllerProvider.overrideWith(
            (ref) => throw StateError('the player must not be created'),
          ),
        ],
      );
      expect(find.text(title), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('back arrow leads to the root', (tester) async {
    final h = await open(tester);
    await tester.tap(byIconButton('Back'));
    await tester.pumpAndSettle();
    expect(
      h.router.routerDelegate.currentConfiguration.last.matchedLocation,
      SettingsPaths.root,
    );
  });
}
