import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/rendering.dart' show OffsetLayer;
import 'package:flutter/widgets.dart' show MediaQuery, Offset, Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kanaru/l10n/gen/app_localizations.dart';
import 'package:kanaru/src/library/ui/history/history_locations.dart';
import 'package:kanaru/src/playback/state/playback_settings_providers.dart';
import 'package:kanaru/src/router/state/router_provider.dart';
import 'package:kanaru/src/screens/settings/state/display_settings.dart';
import 'package:kanaru_ui/kanaru_ui.dart' show KInlineNotice, KSpace;
import 'package:material_ui/material_ui.dart' show TextButton;
import 'package:path_provider/path_provider.dart'
    show getExternalStorageDirectory;

import 'support/harness.dart';

/// Self-check of where a [KInlineNotice] puts its action: the History page's
/// "recording is off" strip with its "Bật" action, at text scale 1.0 and 2.0.
/// Linux (1400x900): inline on the first line at 1.0. Phone: inline when the
/// message fits one line, else stacked and end-aligned (the measure decides).
/// At scale 2.0 both are stacked and end-aligned.
/// Screenshots go to `$SHOT_DIR` (Android: files dir `inb-shots`) as
/// `inb-<platform>-<state>.png`; logs carry the prefix `INB-CHECK`.
/// Recording and text scale are restored at the end.
///
/// ```
/// .claude/scripts/it-prepare.sh <ref> <linux|android> inline_notice_selfcheck_test.dart
/// SHOT_DIR=<dir> .claude/scripts/it-run.sh <artifact dir>
/// ```
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('inline notice action placement', (tester) async {
    final isAndroid = Platform.isAndroid;
    final platform = isAndroid ? 'android' : 'linux';
    if (!isAndroid) {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1400, 900);
      addTearDown(tester.view.reset);
    }

    final app = await startKanaru(tester);
    final container = app.container;

    final shotRoot = Platform.environment['SHOT_DIR'];
    Future<void> shot(String state) async {
      final name = 'inb-$platform-$state';
      try {
        final view = tester.binding.renderViews.first;
        final layer = view.debugLayer! as OffsetLayer;
        final data = await tester.runAsync(() async {
          final image = await layer.toImage(
            Offset.zero & (view.size * tester.view.devicePixelRatio),
          );
          debugPrint(
            'INB-CHECK shot $name size ${image.width}x${image.height}',
          );
          return image.toByteData(format: ui.ImageByteFormat.png);
        });
        final png = data!.buffer.asUint8List();
        if (isAndroid) {
          final base = await tester.runAsync(getExternalStorageDirectory);
          if (base == null) {
            debugPrint('INB-CHECK screenshot $name FAILED: no files dir');
            return;
          }
          final dir = Directory('${base.path}/inb-shots')
            ..createSync(recursive: true);
          final file = File('${dir.path}/$name.png')..writeAsBytesSync(png);
          debugPrint('INB-CHECK shot $name ${file.path}');
          return;
        }
        final dir = Directory(
          shotRoot == null || shotRoot.isEmpty
              ? '/tmp/kanaru-it-shots'
              : shotRoot,
        )..createSync(recursive: true);
        File('${dir.path}/$name.png').writeAsBytesSync(png);
      } on Object catch (e) {
        // A screenshot is for the eye only: never fail the test for it.
        debugPrint('INB-CHECK screenshot $name FAILED: $e');
      }
    }

    // Runs one step; on failure takes `fail-<name>` then rethrows the
    // original error, so the shot shows what was on screen.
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

    final wasTextScale = container.read(appTextScaleProvider);
    final wasRecording = container.read(historyEnabledProvider);
    final notice = find.byType(KInlineNotice);

    /// Measures the notice: logs and asserts the action placement.
    /// [mustStack]: the action has to sit under the message.
    /// [mustInline]: it has to sit on the message's first line.
    Future<void> measure(
      String state, {
      bool mustStack = false,
      bool mustInline = false,
    }) async {
      final l10n = AppLocalizations.of(tester.element(notice));
      final message = tester.getRect(find.text(l10n.historyRecordingOff));
      final actionFinder = find.widgetWithText(
        TextButton,
        l10n.historyRecordingOn,
      );
      expect(actionFinder, findsOneWidget, reason: 'the Bật action');
      final action = tester.getRect(actionFinder);
      final strip = tester.getRect(notice);
      // The strip's end padding when it has an action is KSpace.x2.
      final contentRight = strip.right - KSpace.x2;
      final inline = action.top < message.bottom;
      final endAligned = (action.right - contentRight).abs() < 2;
      final scale = MediaQuery.textScalerOf(tester.element(notice)).scale(14);
      debugPrint(
        'INB-CHECK $state scale=${(scale / 14).toStringAsFixed(2)} inline=$inline endAligned=$endAligned '
        'message=$message action=$action strip=$strip '
        'contentRight=$contentRight',
      );
      await shot(state);
      if (mustStack) {
        expect(inline, isFalse, reason: '$state: action stacked under text');
      }
      if (mustInline) {
        expect(inline, isTrue, reason: '$state: action inline on first line');
      }
      if (inline) {
        // Inline: the action overlaps the first text line vertically.
        expect(
          action.bottom > message.top && action.top < message.bottom,
          isTrue,
          reason: '$state: inline action overlaps the first line',
        );
      } else {
        expect(
          action.top >= message.bottom,
          isTrue,
          reason: '$state: stacked action starts below the message',
        );
        expect(
          endAligned,
          isTrue,
          reason: '$state: stacked action is end-aligned',
        );
      }
    }

    try {
      await step('setup', () async {
        await container.read(historyEnabledProvider.notifier).set(false);
        container.read(routerProvider).go(HistoryLocations.history);
        await app.pumpUntil(
          () => notice.evaluate().isNotEmpty,
          what: 'the recording-off notice on the History page',
        );
        await settle();
      });

      await step('history-100', () async {
        await measure('history-100', mustInline: !isAndroid);
      });

      await step('history-200', () async {
        // The app setting snaps 200 to 150 and a system-only change does not
        // re-notify MediaQuery, so change both: 1.4 x 1.5 = 2.1, capped at 2.0.
        tester.platformDispatcher.textScaleFactorTestValue = 1.4;
        await container.read(appTextScaleProvider.notifier).set(150);
        await app.pumpUntil(
          () =>
              notice.evaluate().isNotEmpty &&
              MediaQuery.textScalerOf(tester.element(notice)).scale(14) >= 27.9,
          what: 'the notice at 200 % text scale',
        );
        await settle();
        await measure('history-200', mustStack: true);
      });
    } finally {
      // Restore everything; never mask the original failure.
      try {
        tester.platformDispatcher.clearTextScaleFactorTestValue();
        await container.read(appTextScaleProvider.notifier).set(wasTextScale);
        debugPrint('INB-CHECK restored text scale $wasTextScale');
      } on Object catch (e) {
        debugPrint('INB-CHECK restore text scale failed: $e');
      }
      try {
        await container.read(historyEnabledProvider.notifier).set(wasRecording);
        await settle();
        debugPrint('INB-CHECK restored, recording $wasRecording');
      } on Object catch (e) {
        debugPrint('INB-CHECK restore recording failed: $e');
      }
    }
  }, timeout: const Timeout(Duration(minutes: 5)));
}
