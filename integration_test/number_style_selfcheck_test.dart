import 'dart:io';
import 'dart:ui' show Size;

import 'package:flutter/widgets.dart' show Scrollable, SizedBox;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kanaru/src/platform/state/platform_providers.dart';
import 'package:kanaru/src/platform/state/settings_providers.dart';
import 'package:kanaru/src/playback/domain/repeat_mode.dart';
import 'package:kanaru/src/playback/state/playback_providers.dart';
import 'package:kanaru/src/playback/state/playback_settings_providers.dart';
import 'package:kanaru/src/router/state/router_provider.dart';
import 'package:kanaru/src/screens/settings/state/appearance_settings.dart';
import 'package:kanaru/src/screens/settings/state/display_settings.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart' show Brightness;

import 'support/harness.dart';
import 'support/library_rows_fixtures.dart';
import 'support/library_rows_playing.dart' show startQueue;
import 'support/library_rows_plays.dart';
import 'support/library_rows_rig.dart' as lib;
import 'support/number_style_library_steps.dart';
import 'support/number_style_online_steps.dart';
import 'support/number_style_picker_steps.dart';
import 'support/number_style_restart.dart';
import 'support/online_rows_rig.dart';
import 'support/online_rows_shots.dart';

/// Self-check of the "Number style" setting (`library.number_style`: on the
/// cover, or a number column without covers). Linux only.
///
/// Online (scripted source, hermetic; each view and theme): the style comes
/// from the setting through the app root's own `AppNumberStyleScope` widget
/// (the rig builds its own app around it, so only the real-app steps below
/// and the widget test of `KanaruApp` prove the root itself); the ranked list, the flat ranked tab, the
/// album and playlist pages in column style, the artist page without
/// numbers in both styles.
///
/// Real app (fixtures `row_*.flac` of `tool/make_fixtures.sh`, light and
/// dark): Settings > Library row and value, the picker as a sheet (412 x 915)
/// and as a 344 wide panel, one card per row at 100 % and 200 % text, the
/// arrow keys, the choice by tapping a card, the library album page and Most
/// played in column style (a playing and a paused row, the column width at
/// 200 %), an album page scrolled on desktop while the style changes through
/// the setting, and the stored value read back from the file by a new store, container and
/// tree after the app tree is gone.
///
/// Pictures: `numstyle-linux-<light|dark>-<state>.png` (real app) and
/// `numstyle-online-linux-<light|dark>-<mobile|desktop>-<state>.png` in
/// `$SHOT_DIR` (without it `/tmp/kanaru-it-shots`). The setting, the theme,
/// repeat mode, the text size, the plays seeded for Most played and the
/// window are put back at the end, also after a failure. The queue is
/// replaced and paused (the replaced queue goes into the saved queues).
///
/// Run (build lock for the compile only, device lock for the run):
/// ```
/// .claude/scripts/it-prepare.sh <ref> linux number_style_selfcheck_test.dart
/// SHOT_DIR=<dir> .claude/scripts/it-run.sh --timeout 1800 <artifact dir>
/// ```
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  // The hermetic tests first: the real app is started last and torn down.
  for (final view in const [rowsMobile, rowsDesktop]) {
    for (final b in const [Brightness.light, Brightness.dark]) {
      testWidgets(
        'online lists follow the setting, ${view.name} ${rowsThemeName(b)}',
        skip: Platform.isAndroid,
        timeout: const Timeout(Duration(minutes: 10)),
        (tester) => withRowsRig(
          tester,
          view,
          b,
          (rig) => onlineStyleStates(
            tester,
            rig,
            RowsShots(tester, view, b, prefix: 'numstyle-online'),
          ),
          styleFromSetting: true,
        ),
      );
    }
  }

  testWidgets(
    'number style: row, picker, library pages, stored value',
    skip: Platform.isAndroid,
    timeout: const Timeout(Duration(minutes: 28)),
    _realApp,
  );
}

const _desktop = Size(1400, 900);
const _mobile = Size(412, 915);

Future<void> _window(WidgetTester tester, Size size) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  await tester.pump(const Duration(milliseconds: 300));
}

Future<void> _realApp(WidgetTester tester) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = _desktop;
  addTearDown(tester.view.reset);
  final semantics = tester.ensureSemantics();
  final app = await startKanaru(tester);
  final r = lib.RowsRig(tester, app, platform: 'linux', shotPrefix: 'numstyle');
  final container = app.container;
  final player = container.read(playerControllerProvider);
  final store = container.read(settingsStoreProvider);
  final settingsFile = File(
    '${container.read(appPathsProvider).configDir.path}/settings.json',
  );
  // What to put back: the raw stored value (null = not stored).
  final style0 = store.read(numberStyleSetting.key);
  final theme0 = container.read(themeChoiceProvider);
  final repeat0 = container.read(repeatSettingProvider);
  var seeded = false;

  /// Puts back what the run changed, every step even when an earlier one
  /// throws, then rethrows the first error. [keepStyle]: the stored style is
  /// left for the read-back, which puts it back itself.
  Future<void> restore({required bool keepStyle}) async {
    Object? first;
    StackTrace? firstTrace;
    Future<void> step(Future<void> Function() body) async {
      try {
        await body();
      } on Object catch (e, st) {
        r.log('restore step failed: $e');
        first ??= e;
        firstTrace ??= st;
      }
    }

    r.selection.clear();
    await step(r.unpinTextScale);
    await step(() async {
      await player.pause();
      await tester.pump(const Duration(milliseconds: 500));
    });
    if (seeded) {
      await step(() async {
        await removeSeededPlays(container, r);
        seeded = false;
      });
    }
    if (!keepStyle) {
      await step(() => store.write(numberStyleSetting.key, style0));
    }
    await step(() => container.read(themeChoiceProvider.notifier).set(theme0));
    await step(() => player.setRepeat(repeat0));
    await step(() async {
      container.read(routerProvider).go('/library/songs');
      await tester.pump(const Duration(milliseconds: 300));
    });
    await step(store.flush);
    if (first != null) Error.throwWithStackTrace(first!, firstTrace!);
  }

  try {
    try {
      await _body(tester, r, onSeeded: () => seeded = true);
      await restore(keepStyle: true);
    } on Object catch (e, st) {
      try {
        await restore(keepStyle: false);
      } on Object catch (cleanup) {
        r.log('cleanup failed after the test failed: $cleanup');
      }
      Error.throwWithStackTrace(e, st);
    }
    try {
      expect(
        storedNumberStyle(settingsFile),
        'column',
        reason: 'the file value',
      );
      final brightness = r.theme == 'dark' ? Brightness.dark : Brightness.light;
      // Let the pages and the player settle before the tree goes: a late
      // callback must not fail the read-back.
      await r.settle();
      // The app is gone from here on: the value is read back by a new store.
      await tester.pumpWidget(const SizedBox());
      await _readBack(tester, r, settingsFile, style0, brightness);
    } on Object catch (e, st) {
      // The old store still works without the tree: put the style back.
      try {
        await store.write(numberStyleSetting.key, style0);
        await store.flush();
      } on Object catch (cleanup) {
        r.log('cleanup failed after the test failed: $cleanup');
      }
      Error.throwWithStackTrace(e, st);
    }
  } finally {
    semantics.dispose();
  }
}

Future<void> _body(
  WidgetTester tester,
  lib.RowsRig r, {
  required void Function() onSeeded,
}) async {
  final player = r.container.read(playerControllerProvider);
  final notifier = r.container.read(numberStyleProvider.notifier);
  final settingsFile = File(
    '${r.container.read(appPathsProvider).configDir.path}/settings.json',
  );
  await r.pinTextScale();
  await waitForRowFixtures(r);
  await player.setRepeat(RepeatMode.one);
  onSeeded();
  await seedPlays(r.container, r);
  await startQueue(r);

  for (final choice in [ThemeChoice.light, ThemeChoice.dark]) {
    await r.container.read(themeChoiceProvider.notifier).set(choice);
    r.theme = choice.name;
    await notifier.set(KRowNumberStyle.onCover);
    // The picker pictures show their bars at rest whatever plays; pause so
    // "while nothing plays" is true.
    await player.pause();
    await r.waitForPlaying(false);

    for (final (name, size) in [('mobile', _mobile), ('desktop', _desktop)]) {
      await _window(tester, size);
      await _pickerStates(r, name, size == _desktop);
    }

    // Choose "number column" by tapping its card (phone-sized window).
    await _window(tester, _mobile);
    await showNumberStyleRow(r);
    await openPicker(r);
    await chooseByCard(r, KRowNumberStyle.column);
    expect(r.container.read(numberStyleProvider), KRowNumberStyle.column);
    await r.container.read(settingsStoreProvider).flush();
    expect(
      storedNumberStyle(settingsFile),
      'column',
      reason: 'the choice is written to settings.json',
    );
    await expectRow(r, KRowNumberStyle.column);
    await r.shot('mobile-settings-row-column');

    await _window(tester, _desktop);
    await showNumberStyleRow(r);
    await openPicker(r);
    await expectPicker(r, KRowNumberStyle.column, panelWidth: 344);
    await r.shot('desktop-picker-column');
    await closePicker(r);

    // Pages in column style.
    await player.play();
    await r.waitForPlaying(true);
    await columnAlbumStates(r);
    await columnMostPlayedStates(r);
    await _window(tester, _mobile);
    await columnAlbumMobileStates(r);
    await _window(tester, _desktop);
    await switchWhileScrolledStates(r, _desktop);
  }
}

/// The row and the picker (default style chosen) in a window of the shell
/// [view]: 100 % and 200 % text.
Future<void> _pickerStates(lib.RowsRig r, String view, bool desktop) async {
  await showNumberStyleRow(r);
  await expectRow(r, KRowNumberStyle.onCover);
  await r.shot('$view-settings-row');
  await openPicker(r);
  final look100 = await expectPicker(
    r,
    KRowNumberStyle.onCover,
    panelWidth: desktop ? 344 : null,
  );
  expect(look100.oneColumn, isTrue, reason: 'one column at 100 %');
  // The resting look first: the arrow keys leave a focus ring on a card.
  await r.shot('$view-picker-on-cover');
  await expectArrowsKeepOpen(r, KRowNumberStyle.onCover);
  await closePicker(r);
  expect(
    r.container.read(numberStyleProvider),
    KRowNumberStyle.onCover,
    reason: 'Esc keeps the value',
  );

  await r.textScale200();
  try {
    await showNumberStyleRow(r);
    await openPicker(r);
    final look200 = await expectPicker(
      r,
      KRowNumberStyle.onCover,
      panelWidth: desktop ? 344 : null,
    );
    expect(look200.oneColumn, isTrue, reason: 'one column at 200 %');
    expect(
      look200.cardHeight,
      greaterThan(look100.cardHeight),
      reason: 'cards are taller at 200 %',
    );
    await r.shot('$view-picker-on-cover-200');
    // The second card can lie below the fold: bring it in and photograph it.
    await Scrollable.ensureVisible(
      r.tester.element(styleCard(r, KRowNumberStyle.column)),
    );
    await r.settle();
    await r.shot('$view-picker-on-cover-200-column');
    await closePicker(r);
  } finally {
    await r.resetTextScale();
  }
}

/// Reads the stored style from the file with a new store, container and tree
/// (nothing of the app that wrote it is alive), then puts the original value
/// back in the file, also when an expectation fails.
Future<void> _readBack(
  WidgetTester tester,
  lib.RowsRig r,
  File file,
  Object? style0,
  Brightness brightness,
) async {
  final reopened = await ReopenedSettings.open(tester, file);
  try {
    expect(reopened.style, KRowNumberStyle.column, reason: 'read from disk');
    await reopened.pumpRow(tester, brightness);
    expect(
      reopened.rowValue(tester),
      numberStyleName(reopened.l10n(tester), KRowNumberStyle.column),
    );
    expectNoErrors(tester, 'the reopened settings row');
    await r.shot('restart-row');
  } finally {
    try {
      await reopened.restore(tester, style0);
    } finally {
      await reopened.close(tester);
    }
  }
}
