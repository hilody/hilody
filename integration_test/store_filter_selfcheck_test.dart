import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/material.dart' show Text, Widget;
import 'package:flutter/rendering.dart' show OffsetLayer;
import 'package:flutter/widgets.dart' show Offset, Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/router/state/router_provider.dart';
import 'package:hilody/src/screens/plugins/plugin_paths.dart';
import 'package:hilody/src/screens/plugins/store/store_filter_body.dart';
import 'package:hilody/src/screens/plugins/store/store_page.dart';
import 'package:hilody_ui/hilody_ui.dart' show KChip, KIconButton;
import 'package:material_ui/material_ui.dart' show FilledButton, TextButton;
import 'package:path_provider/path_provider.dart'
    show getExternalStorageDirectory;

import 'support/harness.dart';

/// Self-check of the Kho plugin Lọc badge: a dot (no count) when the filter
/// differs from the default, the matching semantics label, and the panel's
/// reset button. Works on Linux (1400x900) and Android.
/// Screenshots go to `$SHOT_DIR` as `sfb-<platform>-<state>.png`; logs carry
/// the prefix `SFB-CHECK`. The filter is reset to the default at the end.
///
/// ```
/// .claude/scripts/it-prepare.sh <ref> <linux|android> store_filter_selfcheck_test.dart
/// SHOT_DIR=<dir> .claude/scripts/it-run.sh <artifact dir>
/// ```
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('store filter button shows a dot, not a count', (tester) async {
    final platform = Platform.isAndroid ? 'android' : 'linux';
    if (!Platform.isAndroid) {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1400, 900);
      addTearDown(tester.view.reset);
    }
    final semantics = tester.ensureSemantics();

    final app = await startHilody(tester);
    final container = app.container;

    final shotRoot = Platform.environment['SHOT_DIR'];
    Future<void> shot(String state) async {
      final name = 'sfb-$platform-$state';
      try {
        final view = tester.binding.renderViews.first;
        final layer = view.debugLayer! as OffsetLayer;
        final data = await tester.runAsync(() async {
          final image = await layer.toImage(
            Offset.zero & (view.size * tester.view.devicePixelRatio),
          );
          debugPrint(
            'SFB-CHECK shot $name size ${image.width}x${image.height}',
          );
          return image.toByteData(format: ui.ImageByteFormat.png);
        });
        final png = data!.buffer.asUint8List();
        if (Platform.isAndroid) {
          final base = await tester.runAsync(getExternalStorageDirectory);
          if (base == null) {
            debugPrint('SFB-CHECK screenshot $name FAILED: no files dir');
            return;
          }
          final dir = Directory('${base.path}/sfb-shots')
            ..createSync(recursive: true);
          final file = File('${dir.path}/$name.png')..writeAsBytesSync(png);
          debugPrint('SFB-CHECK shot $name ${file.path}');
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
        debugPrint('SFB-CHECK screenshot $name FAILED: $e');
      }
    }

    Future<void> settle() async {
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    container.read(routerProvider).go(PluginPaths.store);
    await app.pumpUntil(
      () => find.byType(StorePage).evaluate().isNotEmpty,
      what: 'the plugin store page',
    );
    await settle();
    final l10n = AppLocalizations.of(tester.element(find.byType(StorePage)));

    final filterButton = find.byWidgetPredicate(
      (w) => w is KIconButton && w.tooltip == l10n.pluginsFilterTooltip,
    );
    final dot = find.descendant(
      of: filterButton,
      matching: find.byKey(KIconButton.badgeDotKey),
    );
    final body = find.byType(StoreFilterBody);
    final resetButton = find.widgetWithText(
      TextButton,
      l10n.pluginsFilterClearAll,
    );
    final doneButton = find.widgetWithText(
      FilledButton,
      l10n.pluginsFilterDone,
    );

    String label() => tester.getSemantics(filterButton.first).label;
    bool resetEnabled() => tester.widget<TextButton>(resetButton).enabled;

    Future<void> openPanel() async {
      await tester.tap(filterButton.first);
      await app.pumpUntil(
        () => body.evaluate().isNotEmpty,
        what: 'the filter panel to open',
      );
      await settle();
      expect(body, findsOneWidget, reason: 'the filter panel is open');
    }

    Future<void> closePanel() async {
      await tester.tap(doneButton);
      await app.pumpUntil(
        () => body.evaluate().isEmpty,
        what: 'the filter panel to close',
      );
      await settle();
      expect(body, findsNothing, reason: 'the filter panel is closed');
    }

    Future<void> tapKind(String text) async {
      final chip = find.descendant(
        of: body,
        matching: find.widgetWithText(KChip, text),
      );
      await app.pumpUntil(
        () => chip.evaluate().length == 1,
        what: 'kind chip "$text"',
      );
      await tester.tap(chip);
      await settle();
    }

    Future<void> resetViaPanel() async {
      await openPanel();
      if (resetEnabled()) await tester.tap(resetButton);
      await settle();
      await closePanel();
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

    final plain = l10n.pluginsFilterTooltip;
    final differs = '$plain, ${l10n.pluginsFilterDiffersLabel}';

    try {
      // 1. default
      await step('1', () async {
        debugPrint(
          'SFB-CHECK default label "${label()}" dot ${dot.evaluate().isNotEmpty}',
        );
        expect(label(), plain);
        expect(dot, findsNothing);
        await shot('default');
      });
      // 2. panel at the default: D6 Tất cả chip is first and selected.
      await step('2', () async {
        await openPanel();
        final allChip = find.descendant(
          of: body,
          matching: find.widgetWithText(KChip, l10n.pluginsFilterKindAll),
        );
        expect(
          allChip,
          findsOneWidget,
          reason: 'D6: Tất cả chip must appear in Lọc › Loại',
        );
        final chips = [
          for (final e
              in find
                  .descendant(of: body, matching: find.byType(KChip))
                  .evaluate())
            e.widget as KChip,
        ];
        expect(
          chips.first.label,
          isA<Text>().having((t) => t.data, 'data', l10n.pluginsFilterKindAll),
          reason: 'D6: Tất cả chip must be first',
        );
        expect(
          chips.first.selected,
          isTrue,
          reason: 'D6: Tất cả chip must be selected by default',
        );
        debugPrint('SFB-CHECK panel-default reset enabled ${resetEnabled()}');
        expect(find.text(l10n.pluginsFilterClearAll), findsOneWidget);
        expect(resetEnabled(), isFalse);
        await shot('panel-default');
      });
      // 3. select three functional kinds (turns Tất cả off)
      await step('3', () async {
        await tapKind(l10n.pluginsKindLyrics);
        await tapKind(l10n.pluginsKindTranslate);
        await tapKind(l10n.pluginsKindStreaming);
        final allChip = tester.widget<KChip>(
          find.descendant(
            of: body,
            matching: find.widgetWithText(KChip, l10n.pluginsFilterKindAll),
          ),
        );
        expect(
          allChip.selected,
          isFalse,
          reason: 'D6: selecting a kind turns Tất cả off',
        );
        debugPrint('SFB-CHECK panel-selected3 reset enabled ${resetEnabled()}');
        expect(resetEnabled(), isTrue);
        await shot('panel-unchecked3');
      });
      // 4. close: dot, label, no digit
      await step('4', () async {
        await closePanel();
        final digits = find.descendant(
          of: filterButton,
          matching: find.byWidgetPredicate(
            (Widget w) => w is Text && RegExp(r'\d').hasMatch(w.data ?? ''),
          ),
        );
        debugPrint(
          'SFB-CHECK badge-dot label "${label()}" dot '
          '${dot.evaluate().isNotEmpty} digits ${digits.evaluate().length}',
        );
        expect(label(), differs);
        expect(dot, findsOneWidget);
        expect(digits, findsNothing);
        await shot('badge-dot');
      });
      // 5. reset from the panel
      await step('5', () async {
        await openPanel();
        await tester.tap(resetButton);
        await settle();
        await closePanel();
        debugPrint(
          'SFB-CHECK reset label "${label()}" dot ${dot.evaluate().isNotEmpty}',
        );
        expect(dot, findsNothing);
        expect(label(), plain);
        await shot('reset');
      });
      // 6. selecting a single kind turns Tất cả off and lights the dot;
      //    tapping Tất cả restores default and clears the dot.
      await step('6', () async {
        await openPanel();
        await tapKind(l10n.pluginsKindAiChat);
        await closePanel();
        debugPrint(
          'SFB-CHECK kind-chip label "${label()}" dot '
          '${dot.evaluate().isNotEmpty}',
        );
        expect(dot, findsOneWidget);
        expect(label(), differs);
        await shot('kind-chip');

        await openPanel();
        await tapKind(l10n.pluginsFilterKindAll);
        expect(resetEnabled(), isFalse);
        await closePanel();
        expect(dot, findsNothing);
        expect(label(), plain);
        await shot('all-chip-cleared');
      });
    } finally {
      // Back to the default filter, also when a step failed. Never mask the
      // original failure: a restore error is only logged.
      try {
        if (body.evaluate().isNotEmpty && doneButton.evaluate().isNotEmpty) {
          await closePanel();
        }
        if (dot.evaluate().isNotEmpty) {
          await resetViaPanel();
        }
        debugPrint('SFB-CHECK restored, dot ${dot.evaluate().isNotEmpty}');
      } on Object catch (e) {
        debugPrint('SFB-CHECK restore failed: $e');
      }
      // Dispose before the test body ends: the framework checks for a live
      // handle before addTearDown callbacks run.
      try {
        semantics.dispose();
      } on Object catch (e) {
        debugPrint('SFB-CHECK semantics dispose failed: $e');
      }
    }
  }, timeout: const Timeout(Duration(minutes: 5)));
}
