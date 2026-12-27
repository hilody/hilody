import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/rendering.dart' show OffsetLayer;
import 'package:flutter/widgets.dart'
    show MediaQuery, Navigator, Offset, Rect, Scrollable, Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/playback/domain/seek_bar_style.dart';
import 'package:hilody/src/playback/domain/seek_style_choice.dart';
import 'package:hilody/src/playback/state/seek_bar_style_provider.dart';
import 'package:hilody/src/playback/state/seek_skin_random_provider.dart';
import 'package:hilody/src/playback/ui/sleep_timer/sleep_timer_custom_view.dart';
import 'package:hilody/src/playback/ui/sleep_timer/sleep_timer_modal.dart';
import 'package:hilody/src/router/state/router_provider.dart';
import 'package:hilody/src/screens/settings/settings_routes.dart';
import 'package:hilody/src/screens/settings/state/display_settings.dart';
import 'package:hilody/src/screens/settings/ui/appearance/seek_bar_tuning.dart';
import 'package:hilody_ui/hilody_ui.dart'
    show KDisclosureHead, KSeekStyleCard, KSegmented;
import 'package:material_ui/material_ui.dart' show Scaffold;
import 'package:path_provider/path_provider.dart'
    show getExternalStorageDirectory;

import 'support/harness.dart';

/// Self-check of how [KSegmented] stacks at text scale 100 % and 200 %:
/// the sleep timer's custom view and the seek bar's Tuỳ chỉnh block.
/// Android (touch shell): stacked at 200 %. Linux 1400x900 (desktop): one row
/// at both scales. Text scale is set through the app setting and restored.
/// Screenshots go to `$SHOT_DIR` (Android: files dir `seg-shots`) as
/// `seg-<platform>-<state>.png`; logs carry the prefix `SEG-CHECK`.
///
/// ```bash
/// ART=$(../.claude/scripts/it-prepare.sh <ref> <linux|android> segmented_selfcheck_test.dart)
/// SHOT_DIR=<dir> ../.claude/scripts/it-run.sh "$ART"
/// ```
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('segmented control stacking at large text', (tester) async {
    final isAndroid = Platform.isAndroid;
    final platform = isAndroid ? 'android' : 'linux';
    if (!isAndroid) {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1400, 900);
      addTearDown(tester.view.reset);
    }

    final app = await startHilody(tester);
    final container = app.container;

    final shotRoot = Platform.environment['SHOT_DIR'];
    Future<void> shot(String state) async {
      final name = 'seg-$platform-$state';
      try {
        final view = tester.binding.renderViews.first;
        final layer = view.debugLayer! as OffsetLayer;
        final data = await tester.runAsync(() async {
          final image = await layer.toImage(
            Offset.zero & (view.size * tester.view.devicePixelRatio),
          );
          return image.toByteData(format: ui.ImageByteFormat.png);
        });
        final png = data!.buffer.asUint8List();
        if (isAndroid) {
          final base = await tester.runAsync(getExternalStorageDirectory);
          if (base == null) {
            debugPrint('SEG-CHECK screenshot $name FAILED: no files dir');
            return;
          }
          final dir = Directory('${base.path}/seg-shots')
            ..createSync(recursive: true);
          final file = File('${dir.path}/$name.png')..writeAsBytesSync(png);
          debugPrint('SEG-CHECK shot $name ${file.path}');
          return;
        }
        final dir = Directory(
          shotRoot == null || shotRoot.isEmpty
              ? '/tmp/hilody-it-shots'
              : shotRoot,
        )..createSync(recursive: true);
        File('${dir.path}/$name.png').writeAsBytesSync(png);
      } on Object catch (e) {
        // A screenshot is for the eye only: never fail the test for it.
        debugPrint('SEG-CHECK screenshot $name FAILED: $e');
      }
    }

    Future<void> step(String name, Future<void> Function() run) async {
      try {
        await run();
      } on Object {
        await shot('fail-$name');
        rethrow;
      }
    }

    Future<void> settle() async {
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    Future<void> setScale(int percent) async {
      final big = percent >= 200;
      if (big) {
        // The app setting snaps 200 to 150 and a system-only change does not
        // re-notify MediaQuery, so change both: 1.4 x 1.5 = 2.1, capped at 2.0.
        tester.platformDispatcher.textScaleFactorTestValue = 1.4;
        await container.read(appTextScaleProvider.notifier).set(150);
      } else {
        tester.platformDispatcher.clearTextScaleFactorTestValue();
        await container.read(appTextScaleProvider.notifier).set(percent);
      }
      final anchor = find.byType(Scaffold);
      await app.pumpUntil(() {
        if (anchor.evaluate().isEmpty) return false;
        final scaled = MediaQuery.textScalerOf(anchor.evaluate().first)
            .scale(14);
        return big ? scaled >= 27.9 : scaled < 20;
      }, what: 'text scale $percent %');
      await settle();
    }

    /// Logs every [KSegmented] under [root]; returns whether each is stacked.
    List<bool> measure(String state, Finder root) {
      final results = <bool>[];
      final all = find.descendant(
        of: root,
        matching: find.byWidgetPredicate((w) => w is KSegmented),
      );
      expect(all, findsWidgets, reason: '$state: a KSegmented is on screen');
      var i = 0;
      for (final element in all.evaluate()) {
        final seg = element.widget as KSegmented<dynamic>;
        final rects = <Rect>[];
        for (final s in seg.segments) {
          final label = find.descendant(
            of: find.byElementPredicate((e) => e == element),
            matching: find.text(s.label),
          );
          rects.add(tester.getRect(label.first));
        }
        final stacked = rects.length > 1 && rects[1].top >= rects[0].bottom - 1;
        debugPrint('SEG-CHECK $state#$i stacked=$stacked rects=$rects');
        results.add(stacked);
        i++;
      }
      return results;
    }

    Future<void> closeFrom(Finder f) async {
      final nav = Navigator.of(f.evaluate().first);
      await nav.maybePop();
      await app.pumpUntil(() => f.evaluate().isEmpty, what: 'modal to close');
      await settle();
    }

    void verify(String state, List<bool> stacked, {required bool is200}) {
      if (!isAndroid) {
        expect(
          stacked.any((s) => s),
          isFalse,
          reason: '$state: desktop keeps one row',
        );
      } else if (is200) {
        expect(stacked.every((s) => s), isTrue, reason: '$state: stacked');
      } else {
        debugPrint('SEG-CHECK $state android 100 % not asserted: $stacked');
      }
    }

    final originalScale = container.read(appTextScaleProvider);
    final originalStyle = container.read(seekStyleChoiceProvider);
    final originalRandom = container.read(seekSkinRandomProvider);
    final originalBeforeRandom = container.read(seekSkinBeforeRandomProvider);
    Object? primaryError;
    try {
      // Ensure a built-in style is selected so tapping the selected card opens
      // the options of a built-in style.
      await container.read(seekRandomStateProvider.notifier).setEnabled(false);
      await container
          .read(seekStyleChoiceProvider.notifier)
          .set(const BuiltinSeekStyle(SeekBarStyle.bars));
      for (final percent in [100, 200]) {
        final tag = '$percent';
        final is200 = percent == 200;
        await step('scale-$tag', () => setScale(percent));

        await step('sleep-$tag', () async {
          final context = find.byType(Scaffold).evaluate().first;
          showSleepTimer(context);
          final l10n = AppLocalizations.of(context);
          final custom = find.text(l10n.sleepTimerCustomTitle);
          await app.pumpUntil(
            () => custom.evaluate().isNotEmpty,
            what: 'sleep timer tiles',
          );
          await settle();
          await tester.ensureVisible(custom.first);
          await tester.tap(custom.first);
          final view = find.byType(SleepTimerCustomView);
          await app.pumpUntil(
            () => view.evaluate().isNotEmpty,
            what: 'sleep timer custom view',
          );
          await settle();
          final stacked = measure('sleep-$tag', view);
          await shot('sleep-$tag');
          verify('sleep-$tag', stacked, is200: is200);
          await closeFrom(view);
        });

        await step('seekbar-$tag', () async {
          container.read(routerProvider).go(SettingsPaths.seekBar);
          final first = find.byType(Scaffold);
          await app.pumpUntil(
            () => first.evaluate().isNotEmpty,
            what: 'seek bar settings page',
          );
          await settle();
          // A second tap on the chosen card opens its options.
          final button = find.byWidgetPredicate(
            (w) => w is KSeekStyleCard && w.selected,
          );
          await app.pumpUntil(
            () => button.evaluate().isNotEmpty,
            what: 'the chosen style card',
          );
          if (find.byType(Scrollable).evaluate().isNotEmpty) {
            await tester.ensureVisible(button.first);
            await settle();
          }
          await tester.tap(button.first);
          final block = find.byType(SeekTuneSection);
          await app.pumpUntil(
            () => find
                .descendant(
                  of: block,
                  matching: find.byWidgetPredicate((w) => w is KSegmented),
                )
                .evaluate()
                .isNotEmpty,
            what: 'the seek bar options',
          );
          await settle();
          final stacked = measure('seekbar-$tag', block);
          await shot('seekbar-$tag');
          verify('seekbar-$tag', stacked, is200: is200);
          // Leave it closed: the next scale taps the card again.
          await tester.ensureVisible(find.byType(KDisclosureHead));
          await settle();
          await tester.tap(find.byType(KDisclosureHead));
          await settle();
        });
      }
    } on Object catch (e) {
      primaryError = e;
      rethrow;
    } finally {
      final errors = <String>[];
      final restoreSteps = <({String name, Future<void> Function() run})>[
        (
          name: 'clearTextScaleFactorTestValue',
          run: () async =>
              tester.platformDispatcher.clearTextScaleFactorTestValue(),
        ),
        (
          name: 'appTextScaleProvider',
          run: () =>
              container.read(appTextScaleProvider.notifier).set(originalScale),
        ),
        (
          name: 'seekSkinRandomProvider',
          run: () => container
              .read(seekSkinRandomProvider.notifier)
              .set(originalRandom),
        ),
        (
          name: 'seekSkinBeforeRandomProvider',
          run: () => container
              .read(seekSkinBeforeRandomProvider.notifier)
              .set(originalBeforeRandom),
        ),
        (
          name: 'seekStyleChoiceProvider',
          run: () => container
              .read(seekStyleChoiceProvider.notifier)
              .set(originalStyle),
        ),
        (name: 'settle', run: settle),
      ];
      for (final step in restoreSteps) {
        try {
          await step.run();
        } on Object catch (e) {
          errors.add('${step.name}: $e');
        }
      }
      if (errors.isNotEmpty) {
        final primaryNote = primaryError == null
            ? ''
            : ' (primary test failure: $primaryError)';
        final summary =
            'SEG-CHECK restore FAILED (${errors.length}): '
            '${errors.join('; ')}$primaryNote';
        debugPrint(summary);
        throw TestFailure(summary);
      }
      debugPrint('SEG-CHECK restored text scale $originalScale');
    }
  }, timeout: const Timeout(Duration(minutes: 6)));
}
