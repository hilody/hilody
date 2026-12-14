import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/l10n/gen/app_localizations.dart';
import 'package:kanaru/l10n/gen/app_localizations_en.dart';
import 'package:kanaru/src/playback/ui/sound/now_playing_sound_bar.dart';
import 'package:kanaru/src/playback/ui/sound/sound_density.dart';
import 'package:kanaru/src/playback/ui/sound/sound_speed_binding.dart';
import 'package:kanaru/src/playback/ui/sound/sound_speed_field.dart';
import 'package:kanaru/src/playback/ui/sound/speed_pill.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/kanaru_ui_finders.dart';
import 'sound_test_host.dart';

class _LongEnglish extends AppLocalizationsEn {
  @override
  String playbackOtherSongsSpeed(String speed) =>
      'All other songs in your library and upcoming queue will still play at $speed';
}

class _LongDelegate extends LocalizationsDelegate<AppLocalizations> {
  const _LongDelegate();
  @override
  bool isSupported(Locale locale) => true;
  @override
  Future<AppLocalizations> load(Locale locale) async => _LongEnglish();
  @override
  bool shouldReload(_LongDelegate old) => false;
}

void main() {
  const label = 'Only for this song';
  for (final locked in [false, true]) {
    testWidgets(locked ? 'locked speed omits switch' : 'no song omits switch', (
      tester,
    ) async {
      await pumpSound(
        tester,
        SoundSpeedBinding(lockedReason: locked ? 'Radio' : null),
        play: locked,
      );
      expect(find.byType(KSwitchRow), findsNothing);
      expect(find.text('Radio'), locked ? findsOneWidget : findsNothing);
    });
  }

  testWidgets(
    'open controls, bar and pill follow own and general speed both ways',
    (tester) async {
      final opening = ValueNotifier(0);
      addTearDown(opening.dispose);
      final focus = FocusNode();
      addTearDown(focus.dispose);
      final host = await pumpSound(
        tester,
        Column(
          children: [
            const NowPlayingSoundBar(),
            SpeedPill(focusNode: focus, onOpen: (_) {}),
            ValueListenableBuilder(
              valueListenable: opening,
              builder: (_, value, _) => SoundSpeedBinding(key: ValueKey(value)),
            ),
          ],
        ),
        locale: 'vi',
      );
      const title = 'Chỉ cho bài này';
      await host.tap(tester, find.widgetWithText(KChip, '1,25'));
      // Reopen the controls on the same song after setting the general speed.
      opening.value++;
      await tester.pumpAndSettle();
      await host.tap(tester, find.widgetWithText(KChip, '1,50'));
      await host.tap(tester, find.text(title));
      void check(bool own) {
        expect(byToggledState(title, on: own), findsOneWidget);
        expect(
          find.text('Các bài khác: 1,25×'),
          own ? findsOneWidget : findsNothing,
        );
        final speed = own ? '1,50×' : '1,25×';
        for (final type in [NowPlayingSoundBar, SpeedPill, SoundSpeedField]) {
          expect(
            find.descendant(of: find.byType(type), matching: find.text(speed)),
            findsOneWidget,
          );
        }
      }

      check(true);
      await host.run(tester, host.h.c.next);
      check(false);
      await host.run(tester, host.h.c.previous);
      check(true);
      opening.value++;
      await tester.pumpAndSettle();
      await host.tap(tester, find.text(title));
      check(false);
      await host.tap(tester, find.text(title));
      expect(byToggledState('Các bài khác: 1,25×'), findsOneWidget);
      expect(host.h.engine.heardSpeed, 1.25);
    },
  );

  testWidgets('changing song starts a new general speed snapshot', (
    tester,
  ) async {
    final host = await pumpSound(tester, const SoundSpeedBinding());
    await host.tap(tester, find.widgetWithText(KChip, '1.25'));
    await host.run(tester, host.h.c.next);
    await host.tap(tester, find.widgetWithText(KChip, '1.50'));
    await host.tap(tester, find.text(label));
    expect(byToggledState('Other songs: 1.25×'), findsOneWidget);
    expect(host.h.engine.heardSpeed, 1.5);
    await host.run(tester, host.h.c.previous);
    expect(host.h.engine.heardSpeed, 1.25);
  });

  for (final action in ['drag', 'hold', 'typing']) {
    testWidgets('entry change discards $action without a speed command', (
      tester,
    ) async {
      final host = await pumpSound(tester, const SoundSpeedBinding());
      TestGesture? gesture;
      if (action == 'typing') {
        await tester.tap(find.byType(SoundSpeedField));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), '1.75');
      } else {
        if (action == 'drag') {
          final box = tester.getRect(find.byType(KSlider));
          gesture = await tester.startGesture(box.center);
          await gesture.moveTo(box.centerRight - const Offset(2, 0));
        } else {
          gesture = await tester.startGesture(
            tester.getCenter(find.byType(KHoldRepeat).last),
          );
        }
        await tester.pump(const Duration(milliseconds: 700));
        expect(sliderOf(tester).value, greaterThan(1));
      }
      final base = host.h.engine.speeds.length;
      await host.run(tester, host.h.c.next);
      await host.run(tester, () async => gesture?.up());
      expect(find.byType(TextField), findsNothing);
      expect(sliderOf(tester).value, 1);
      expect(host.h.engine.speeds.skip(base), isEmpty);
    });
  }

  for (final density in [SoundDensity.sheet, SoundDensity.panel]) {
    for (final editFirst in [false, true]) {
      testWidgets('song speed editFirst=$editFirst dense=${density.dense}', (
        tester,
      ) async {
        final host = await pumpSound(
          tester,
          SoundDensityScope(density: density, child: const SoundSpeedBinding()),
          locale: 'vi',
        );
        const title = 'Chỉ cho bài này';
        final chip = find.widgetWithText(KChip, '1,50');
        if (editFirst) await host.tap(tester, chip);
        await host.tap(tester, find.text(title));
        if (!editFirst) await host.tap(tester, chip);
        expect(byToggledState(title), findsOneWidget);
        expect(host.h.engine.heardSpeed, 1.5);
        expect(find.text('Các bài khác: 1,00×'), findsOneWidget);
        await host.run(tester, host.h.c.next);
        expect(host.h.engine.heardSpeed, 1);
      });
    }

    testWidgets('long English state wraps at 200% (dense: ${density.dense})', (
      tester,
    ) async {
      final host = await pumpSound(
        tester,
        Builder(
          builder: (context) => Localizations.override(
            context: context,
            delegates: const [_LongDelegate()],
            child: SoundDensityScope(
              density: density,
              child: const SoundSpeedBinding(),
            ),
          ),
        ),
        size: const Size(360, 900),
        textScale: 2,
      );
      await tester.ensureVisible(find.text(label));
      await host.tap(tester, find.text(label));
      await tester.ensureVisible(find.byType(KSwitchRow));
      await tester.pumpAndSettle();
      final line = _LongEnglish().playbackOtherSongsSpeed('1.00×');
      expect(byToggledState(line), findsOneWidget);
      expect(tester.getSize(find.text(line)).height, greaterThan(32));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Tab from the last chip focuses the switch, Space toggles', (
    tester,
  ) async {
    final host = await pumpSound(tester, const SoundSpeedBinding());
    for (
      var i = 0;
      i < 15 && !Focus.of(tester.element(find.text('2.00'))).hasFocus;
      i++
    ) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    expect(Focus.of(tester.element(find.text('2.00'))).hasFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(Focus.of(tester.element(find.text(label))).hasFocus, isTrue);
    await host.run(tester, () async {
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
    });
    expect(byToggledState(label), findsOneWidget);
  });
}
