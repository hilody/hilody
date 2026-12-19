import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show OffsetLayer;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/media/domain/play_context.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/domain/seek_bar_style.dart';
import 'package:hilody/src/playback/domain/seek_paint.dart';
import 'package:hilody/src/playback/domain/seek_style_choice.dart';
import 'package:hilody/src/playback/state/now_playing_panel.dart';
import 'package:hilody/src/playback/state/playback_position_provider.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/state/seek_bar_style_provider.dart';
import 'package:hilody/src/playback/ui/mini_player.dart';
import 'package:hilody/src/router/state/router_provider.dart';
import 'package:hilody/src/screens/now_playing/ui/desktop/desktop_now_playing.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/lyrics_screen.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/lyrics_screen_header.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:hilody/src/screens/now_playing/ui/now_playing_seek_slot.dart';
import 'package:hilody/src/screens/settings/settings_routes.dart';
import 'package:hilody/src/screens/settings/state/appearance_settings.dart';
import 'package:hilody/src/screens/settings/state/display_settings.dart';
import 'package:hilody/src/screens/settings/ui/appearance/seek_bar_colour_labels.dart';
import 'package:hilody/src/screens/settings/ui/appearance/seek_bar_colour_section.dart';
import 'package:hilody/src/screens/settings/ui/appearance/seek_bar_style_labels.dart';
import 'package:hilody_ui/hilody_ui.dart'
    show KColorField, KIconButton, KIcons, KWaveformSeekBar, KWaveformStatus;
import 'package:path_provider/path_provider.dart'
    show getExternalStorageDirectory;

import 'support/fixtures.dart';
import 'support/harness.dart';
import 'support/open_lyrics_screen.dart';

const _p = 'SEEKCOLOUR-CHECK';

const _purple = SeekBoxCustom(0xFF7B2CBF);
const _orange = SeekBoxCustom(0xFFFF9800);

/// Self-check of the shared seek bar colour (the Màu section of Cài đặt ›
/// Giao diện › Thanh tua, its colour dialog, and the colour in Now Playing,
/// the lyrics screen and the flat / squiggle looks).
///
/// Linux runs the desktop shell at 1400x900, then the mobile shell at 412x915;
/// Android runs at the phone's size. Screenshots go to `$SHOT_DIR` as
/// `seekcolour-<platform>-<state>.png` (Android: the app's external files dir,
/// `seekcolour-shots/`); every log line has the prefix `SEEKCOLOUR-CHECK`.
/// Every setting it changes (`playback.seek_bar_paint`, style, theme, text
/// scale) is put back. The wheel and real keyboard typing are not driven: the
/// code is entered through the text input of the test.
///
/// ```
/// .claude/scripts/it-prepare.sh <ref> <linux|android> seek_colour_selfcheck_test.dart
/// SHOT_DIR=<dir> .claude/scripts/it-run.sh <artifact dir>
/// ```
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('shared seek bar colour: section, dialog, wiring', (
    tester,
  ) async {
    final platform = Platform.isAndroid ? 'android' : 'linux';
    if (!Platform.isAndroid) {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1400, 900);
    }
    addTearDown(() {
      tester.view.reset();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });

    final app = await startHilody(tester);
    final container = app.container;
    final player = container.read(playerControllerProvider);

    final paint0 = container.read(seekPaintProvider);
    final style0 = container.read(seekStyleChoiceProvider);
    final tuning0 = container.read(seekStyleTuningProvider);
    final theme0 = container.read(themeChoiceProvider);
    final textScale0 = container.read(appTextScaleProvider);
    debugPrint('$_p before: $paint0 $style0 $theme0 text=$textScale0');

    // What did not hold; the test fails with this list at the end, after the
    // settings are back, so one drift does not hide the others.
    final problems = <String>[];
    void check(bool ok, String what) {
      if (!ok) {
        problems.add(what);
        debugPrint('$_p PROBLEM $what');
      }
    }

    final shotRoot = Platform.environment['SHOT_DIR'];
    OffsetLayer layer() =>
        tester.binding.renderViews.first.debugLayer! as OffsetLayer;

    Future<void> shot(String state) async {
      final name = 'seekcolour-$platform-$state';
      try {
        final view = tester.binding.renderViews.first;
        final data = await tester.runAsync(() async {
          final image = await layer().toImage(
            Offset.zero & (view.size * tester.view.devicePixelRatio),
          );
          return image.toByteData(format: ui.ImageByteFormat.png);
        });
        final png = data!.buffer.asUint8List();
        if (Platform.isAndroid) {
          final base = await tester.runAsync(getExternalStorageDirectory);
          if (base == null) {
            debugPrint('$_p screenshot $name FAILED: no files dir');
            return;
          }
          final dir = Directory('${base.path}/seekcolour-shots')
            ..createSync(recursive: true);
          final file = File('${dir.path}/$name.png')..writeAsBytesSync(png);
          debugPrint('$_p shot $name ${file.path}');
          return;
        }
        final dir = Directory(
          shotRoot == null || shotRoot.isEmpty
              ? '/tmp/hilody-it-shots'
              : shotRoot,
        )..createSync(recursive: true);
        File('${dir.path}/$name.png').writeAsBytesSync(png);
        debugPrint('$_p shot $name');
      } on Object catch (e) {
        // A screenshot is for the eye only: never fail the test for it.
        debugPrint('$_p screenshot $name FAILED: $e');
      }
    }

    /// Raw pixels of [finder]'s rect, to tell whether it was repainted.
    Future<List<int>> pixels(Finder finder) async {
      final r = tester.getRect(finder.first);
      final dpr = tester.view.devicePixelRatio;
      final data = await tester.runAsync(() async {
        final image = await layer().toImage(
          Rect.fromLTRB(
            r.left * dpr,
            r.top * dpr,
            r.right * dpr,
            r.bottom * dpr,
          ),
        );
        return image.toByteData(format: ui.ImageByteFormat.rawRgba);
      });
      return data!.buffer.asUint8List();
    }

    bool same(List<int> a, List<int> b) {
      if (a.length != b.length) return false;
      for (var i = 0; i < a.length; i++) {
        if (a[i] != b[i]) return false;
      }
      return true;
    }

    Future<void> settle() async {
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    void drainErrors(String label) {
      Object? e;
      while ((e = tester.takeException()) != null) {
        check(
          false,
          '$label: framework error: ${e.toString().split('\n').first}',
        );
      }
    }

    AppLocalizations l10n() =>
        AppLocalizations.of(tester.element(find.byType(Navigator).first));

    /// 200 % needs the system factor and the app setting together (see
    /// `plans/00000000000-device-checks-owed.md` § 14).
    Future<void> setView(Size? size, double scale) async {
      if (size != null) tester.view.physicalSize = size;
      final big = scale > 1.5;
      tester.platformDispatcher.textScaleFactorTestValue = big ? 1.4 : scale;
      await container
          .read(appTextScaleProvider.notifier)
          .set(big ? 150 : textScale0);
      await settle();
      final nav = find.byType(Navigator).first;
      await app.pumpUntil(
        () {
          final px = MediaQuery.textScalerOf(tester.element(nav)).scale(14);
          return big ? px >= 27.9 : px <= 14 * 1.5 + 0.1;
        },
        what: 'the text scaler to reach ${big ? '200 %' : 'the base scale'}',
        timeout: const Duration(seconds: 10),
      );
      await settle();
    }

    Future<void> setPaint(SeekPaint p) async {
      await container.read(seekPaintProvider.notifier).set(p);
      await settle();
    }

    Future<void> useStyle(SeekBarStyle style, Finder scope) async {
      await container
          .read(seekStyleChoiceProvider.notifier)
          .set(BuiltinSeekStyle(style));
      await settle();
      if (waveSeekBarStyles.contains(style)) {
        final bar = find.descendant(
          of: scope,
          matching: find.byType(KWaveformSeekBar),
        );
        await app.pumpUntil(
          () =>
              bar.evaluate().isNotEmpty &&
              tester.widget<KWaveformSeekBar>(bar.first).status ==
                  KWaveformStatus.ready,
          what: 'the waveform to be ready for $style',
          timeout: const Duration(seconds: 90),
        );
        await settle();
      }
    }

    // Finders by type name: the colour dialog's widgets are not exported.
    Finder named(String type) =>
        find.byWidgetPredicate((w) => w.runtimeType.toString() == type);
    final section = find.byType(SeekBarColourSection);
    final fields = find.descendant(
      of: section,
      matching: find.byType(KColorField),
    );
    final resetBtn = find.descendant(
      of: section,
      matching: find.byWidgetPredicate(
        (w) => w is KIconButton && w.icon == KIcons.reset,
      ),
    );
    final codeField = named('KHexColorField');
    final tiles = named('KColorPickerTile');

    Future<void> openSettings() async {
      container.read(routerProvider).go(SettingsPaths.seekBar);
      await settle();
      await settle();
      // The page is a lazy list: at 200 % the section starts off screen.
      if (section.evaluate().isEmpty) {
        await tester.scrollUntilVisible(
          section,
          300,
          scrollable: find.byType(Scrollable).first,
          maxScrolls: 80,
        );
      }
      await app.pumpUntil(
        () => section.evaluate().isNotEmpty,
        what: 'the Màu section',
      );
      await tester.ensureVisible(section);
      await settle();
    }

    Future<void> showSection() async {
      await tester.ensureVisible(section);
      await settle();
    }

    /// One state of the section: boxes, ↺, the source line of each box.
    Future<void> paintState(
      String prefix,
      String name,
      SeekPaint p, {
      required int boxes,
      required bool reset,
      SeekBarStyle? style,
    }) async {
      if (style != null) {
        await container
            .read(seekStyleChoiceProvider.notifier)
            .set(BuiltinSeekStyle(style));
      }
      await setPaint(p);
      await showSection();
      final n = fields.evaluate().length;
      final sources = [
        for (var i = 0; i < n; i++)
          '${tester.widget<KColorField>(fields.at(i)).label}='
              '${tester.widget<KColorField>(fields.at(i)).source}',
      ];
      final hasReset = resetBtn.evaluate().isNotEmpty;
      debugPrint('$_p state $prefix-$name boxes=$n reset=$hasReset $sources');
      check(n == boxes, '$prefix-$name: $n boxes, want $boxes');
      check(
        hasReset == reset,
        '$prefix-$name: reset shown=$hasReset, want $reset',
      );
      for (var i = 0; i < n; i++) {
        final v = i == 0 ? p.a : p.b;
        final src = tester.widget<KColorField>(fields.at(i)).source;
        final want = switch (v) {
          SeekBoxApp() => l10n().settingsSeekBarColourFromApp,
          SeekBoxCustom(:final argb) => formatHexColor(argb),
        };
        check(src == want, '$prefix-$name box $i source "$src", want "$want"');
      }
      drainErrors('$prefix-$name');
      await shot('$prefix-$name');
    }

    Future<void> openDialog(int box) async {
      await tester.ensureVisible(fields.at(box));
      await settle();
      await tester.tap(fields.at(box));
      await app.pumpUntil(
        () => codeField.evaluate().isNotEmpty,
        what: 'the colour dialog',
      );
      await settle();
    }

    Future<void> typeCode(String code) async {
      await tester.enterText(
        find.descendant(of: codeField, matching: named('TextField')),
        code,
      );
      await settle();
    }

    bool dialogOpen() => codeField.evaluate().isNotEmpty;

    Future<void> waitClosed(String what) async {
      try {
        await app.pumpUntil(
          () => !dialogOpen(),
          what: 'the dialog to close ($what)',
          timeout: const Duration(seconds: 4),
        );
      } on TestFailure {
        check(false, 'dialog did not close: $what');
      }
      await settle();
    }

    /// Every way into and out of the colour dialog on box A of the default
    /// paint, with the assertions of the spec.
    Future<void> dialogFlows(String prefix) async {
      final labels = seekColourPickerLabels(l10n());
      await setPaint(SeekPaint.defaults);
      await showSection();

      await openDialog(0);
      final tileCount = tiles.evaluate().length;
      final wheel = named('ColorPicker').evaluate().isNotEmpty;
      debugPrint(
        '$_p dialog $prefix: tiles=$tileCount wheel=$wheel '
        'code=${codeField.evaluate().isNotEmpty} '
        'appTile=${find.text(labels.app).evaluate().isNotEmpty} '
        'coverTiles=${find.text(labels.cover).evaluate().isNotEmpty}',
      );
      check(tileCount >= 1, '$prefix dialog: no Màu app tile');
      check(wheel, '$prefix dialog: no colour wheel');
      check(
        find.text(labels.app).evaluate().isNotEmpty,
        '$prefix dialog: Màu app tile has no label',
      );
      drainErrors('$prefix-dialog');
      await shot('$prefix-dialog-app');

      await typeCode('7B2CBF');
      await shot('$prefix-dialog-typed');
      await typeCode('7B2');
      check(
        find.text(labels.codeIncomplete).evaluate().isNotEmpty,
        '$prefix dialog: no error line for a partial code',
      );
      await shot('$prefix-dialog-partial');
      // A partial code leaves the draft at the last full code: Chọn picks it.
      await tester.tap(find.text(labels.choose));
      await waitClosed('typed 7B2CBF then partial + Chọn');
      check(
        container.read(seekPaintProvider).a == _purple,
        '$prefix: partial code after a full one did not keep 7B2CBF',
      );
      await setPaint(SeekPaint.defaults);
      await showSection();
      // A partial code alone leaves the opened colour (Màu app) unchanged.
      await openDialog(0);
      await typeCode('7B2');
      await tester.tap(find.text(labels.choose));
      await waitClosed('partial + Chọn');
      check(
        container.read(seekPaintProvider) == SeekPaint.defaults,
        '$prefix: a partial code alone + Chọn changed the paint',
      );

      Future<void> closeBy(String how, Future<void> Function() act) async {
        await openDialog(0);
        await typeCode('7B2CBF');
        await act();
        await waitClosed(how);
        check(
          container.read(seekPaintProvider) == SeekPaint.defaults,
          '$prefix: $how changed the paint',
        );
      }

      await closeBy('Huỷ', () => tester.tap(find.text(labels.cancel)));
      await closeBy(
        'Esc',
        () => tester.sendKeyEvent(LogicalKeyboardKey.escape),
      );
      await closeBy('scrim tap', () => tester.tapAt(const Offset(4, 4)));

      // Enter in a full code = Chọn.
      await openDialog(0);
      await typeCode('7B2CBF');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await waitClosed('Enter');
      check(
        container.read(seekPaintProvider).a == _purple,
        '$prefix: Enter did not pick 7B2CBF: ${container.read(seekPaintProvider)}',
      );
      await showSection();
      await shot('$prefix-after-enter');

      // Reopens as picked; the Màu app tile then goes back to the app colour.
      await openDialog(0);
      await shot('$prefix-dialog-custom');
      await tester.tap(tiles.first);
      await settle();
      await tester.tap(find.text(labels.choose));
      await waitClosed('Màu app tile + Chọn');
      check(
        container.read(seekPaintProvider).a is SeekBoxApp,
        '$prefix: Màu app tile did not reset the box',
      );
      await setPaint(SeekPaint.defaults);
    }

    /// Every colour state of Bản 15, the ↺ with Hoàn tác, the dialog flows.
    Future<void> sectionChecks(String prefix) async {
      await openSettings();
      await container
          .read(seekStyleChoiceProvider.notifier)
          .set(const BuiltinSeekStyle(SeekBarStyle.bars));
      await paintState(
        prefix,
        'solid-app',
        SeekPaint.defaults,
        boxes: 1,
        reset: false,
      );
      await paintState(
        prefix,
        'solid-custom',
        const SeekPaint(a: _purple),
        boxes: 1,
        reset: true,
      );
      await paintState(
        prefix,
        'gradient-app-app',
        const SeekPaint(mode: SeekPaintMode.gradient),
        boxes: 2,
        reset: true,
      );
      await paintState(
        prefix,
        'gradient-app-custom',
        const SeekPaint(mode: SeekPaintMode.gradient, b: _orange),
        boxes: 2,
        reset: true,
      );
      await paintState(
        prefix,
        'height-custom-app',
        const SeekPaint(mode: SeekPaintMode.height, a: _purple),
        boxes: 2,
        reset: true,
      );
      for (final (name, style) in [
        ('squiggle', SeekBarStyle.squiggle),
        ('flat', SeekBarStyle.flat),
      ]) {
        await paintState(
          prefix,
          'height-desc-$name',
          const SeekPaint(mode: SeekPaintMode.height, a: _purple),
          boxes: 2,
          reset: true,
          style: style,
        );
        final desc = l10n().settingsSeekBarFillHeightFlat(
          seekBarStyleTitle(l10n(), style),
        );
        check(
          find.textContaining(desc).evaluate().isNotEmpty,
          '$prefix: no "has no height" line for $name',
        );
      }
      await container
          .read(seekStyleChoiceProvider.notifier)
          .set(const BuiltinSeekStyle(SeekBarStyle.bars));

      // ↺ puts it back; Hoàn tác brings the old paint back.
      const before = SeekPaint(
        mode: SeekPaintMode.gradient,
        a: _purple,
        b: _orange,
      );
      await setPaint(before);
      await showSection();
      await tester.tap(resetBtn);
      await settle();
      check(
        container.read(seekPaintProvider).isDefault,
        '$prefix: reset did not restore the defaults',
      );
      check(
        resetBtn.evaluate().isEmpty,
        '$prefix: the reset button stays on the defaults',
      );
      await shot('$prefix-reset-snackbar');
      await tester.tap(find.text(l10n().settingsSeekBarColourUndo));
      await settle();
      check(
        container.read(seekPaintProvider) == before,
        '$prefix: Hoàn tác did not bring the paint back',
      );
      await showSection();
      await shot('$prefix-undo');

      await dialogFlows(prefix);

      // Light and dark: a gradient with one picked colour, and the dialog.
      for (final choice in [ThemeChoice.light, ThemeChoice.dark]) {
        await container.read(themeChoiceProvider.notifier).set(choice);
        await settle();
        await paintState(
          prefix,
          'gradient-custom-${choice.name}',
          const SeekPaint(mode: SeekPaintMode.gradient, a: _purple),
          boxes: 2,
          reset: true,
        );
        await openDialog(0);
        await shot('$prefix-dialog-${choice.name}');
        await tester.tap(find.text(seekColourPickerLabels(l10n()).cancel));
        await waitClosed('theme ${choice.name}');
      }
      await container.read(themeChoiceProvider.notifier).set(theme0);
      await settle();
    }

    /// Boxes in one row at 100 %, stacked at 200 %.
    Future<void> stackCheck(String prefix, {required bool stacked}) async {
      await setPaint(const SeekPaint(mode: SeekPaintMode.gradient, a: _purple));
      await showSection();
      final a = tester.getRect(fields.at(0));
      final b = tester.getRect(fields.at(1));
      final isStacked = b.top >= a.bottom - 0.5 && (b.left - a.left).abs() < 1;
      debugPrint('$_p stack $prefix: a=$a b=$b stacked=$isStacked');
      check(isStacked == stacked, '$prefix: stacked=$isStacked, want $stacked');
      if (!stacked) {
        check(
          (a.height - b.height).abs() < 0.5,
          '$prefix: paired boxes differ in height ${a.height} vs ${b.height}',
        );
      }
      drainErrors(prefix);
      await shot(prefix);
    }

    /// The same band under [scope] with the default and a custom paint: it
    /// must be repainted. Returns nothing; the shots show the looks.
    const gradient = SeekPaint(
      mode: SeekPaintMode.gradient,
      a: _purple,
      b: _orange,
    );
    Future<void> npWiring(String prefix, Finder scope) async {
      final slot = find.descendant(
        of: scope,
        matching: find.byType(NowPlayingSeekSlot),
      );
      await useStyle(SeekBarStyle.bars, scope);
      await setPaint(SeekPaint.defaults);
      final plain = await pixels(slot);
      await setPaint(gradient);
      final coloured = await pixels(slot);
      check(
        !same(plain, coloured),
        '$prefix: bars band did not change with a custom gradient',
      );
      for (final (name, style) in [
        ('bars', SeekBarStyle.bars),
        ('mirror', SeekBarStyle.mirror),
        ('squiggle', SeekBarStyle.squiggle),
        ('flat', SeekBarStyle.flat),
      ]) {
        await useStyle(style, scope);
        await shot('$prefix-gradient-$name');
      }
      await useStyle(SeekBarStyle.bars, scope);
      await setPaint(const SeekPaint(mode: SeekPaintMode.height, a: _purple));
      await shot('$prefix-height-bars');
      await setPaint(gradient);
      drainErrors(prefix);
    }

    Future<void> closeLyrics(Finder lyrics) async {
      await tester.tap(
        find
            .descendant(
              of: find.byType(LyricsScreenHeader),
              matching: find.byType(KIconButton),
            )
            .first,
      );
      await app.pumpUntil(
        () => lyrics.evaluate().isEmpty,
        what: 'the lyrics screen to close',
      );
      await settle();
    }

    Future<void> openLyrics() async {
      await openLyricsScreen(tester, app);
      await settle();
    }

    /// Mobile shell: the mini player stays as it is, Now Playing and the
    /// lyrics screen follow the colour; then the 200 % text states.
    Future<void> mobilePhase(String prefix, Size? size) async {
      await setView(size, 1);
      await sectionChecks(prefix);
      await openSettings();
      await stackCheck('$prefix-boxes-100', stacked: false);

      container.read(routerProvider).go('/library/songs');
      await settle();
      final mini = find.byType(MiniPlayer).hitTestable();
      await app.pumpUntil(
        () => mini.evaluate().isNotEmpty,
        what: 'the mini player',
      );
      await setPaint(SeekPaint.defaults);
      final miniPlain = await pixels(mini);
      await setPaint(gradient);
      final miniColoured = await pixels(mini);
      check(
        same(miniPlain, miniColoured),
        '$prefix: the mini player changed with a custom gradient',
      );
      await shot('$prefix-miniplayer-gradient');

      await tester.tap(mini.first);
      final page = find.byType(MobileNowPlaying);
      await app.pumpUntil(
        () => page.evaluate().isNotEmpty,
        what: 'the mobile Now Playing page',
      );
      await settle();
      await npWiring('$prefix-np', page);

      await openLyrics();
      final lyrics = find.byType(LyricsScreen);
      await useStyle(SeekBarStyle.bars, lyrics);
      await shot('$prefix-lyrics-bars');
      await useStyle(SeekBarStyle.squiggle, lyrics);
      await shot('$prefix-lyrics-squiggle');
      await useStyle(SeekBarStyle.bars, lyrics);
      await closeLyrics(lyrics);

      // 200 % text: stacked boxes, dialog, Now Playing.
      await setView(size, 2);
      await openSettings();
      await stackCheck('$prefix-boxes-200', stacked: true);
      await openDialog(0);
      drainErrors('$prefix-dialog-200');
      await shot('$prefix-dialog-200');
      await tester.tap(find.text(seekColourPickerLabels(l10n()).cancel));
      await waitClosed('200 %');
      await app.pumpUntil(
        () => find.byType(Navigator).evaluate().isNotEmpty,
        what: 'navigator',
      );
      container.read(routerProvider).go('/library/songs');
      await settle();
      await tester.tap(find.byType(MiniPlayer).hitTestable().first);
      await app.pumpUntil(
        () => page.evaluate().isNotEmpty,
        what: 'the mobile Now Playing page at 200 %',
      );
      await settle();
      await shot('$prefix-np-200');
      drainErrors('$prefix-np-200');
      await openLyrics();
      await shot('$prefix-lyrics-200');
      drainErrors('$prefix-lyrics-200');
      await closeLyrics(lyrics);
      await setView(size, 1);
    }

    try {
      await container
          .read(seekStyleChoiceProvider.notifier)
          .set(const BuiltinSeekStyle(SeekBarStyle.bars));
      // A fixture track only: the phone's own library is never played.
      final ids = await app.trackIdsByTitle();
      final id = TrackId(ids[fixtureTracks.first.title]!);
      await player.playTracks([
        id,
      ], context: const PlayContext(PlayContextKind.songs));
      await app.pumpUntil(
        () => container.read(nowPlayingProvider).value?.trackId == id,
        what: 'the fixture track to be playing',
        listen: [nowPlayingProvider],
      );
      await player.pause();
      final posSub = container.listen(playbackPositionProvider, (_, _) {});
      final Duration fixtureDuration;
      try {
        await app.pumpUntil(
          () =>
              container.read(playbackPositionProvider).value?.duration != null,
          what: 'the duration of the fixture track',
        );
        fixtureDuration = container
            .read(playbackPositionProvider)
            .value!
            .duration!;
      } finally {
        posSub.close();
      }
      await player.seek(fixtureDuration ~/ 4);
      await settle();
      debugPrint(
        '$_p note: no fixture track lacks a waveform, so the ★ fallback track '
        'is covered by the Lượn / Thanh phẳng looks only',
      );

      if (Platform.isAndroid) {
        await mobilePhase('android', null);
      } else {
        // Desktop: settings, then the Now Playing panel.
        await sectionChecks('desktop');
        await openSettings();
        await stackCheck('desktop-boxes-100', stacked: false);
        container.read(routerProvider).go('/library/songs');
        await settle();
        container.read(nowPlayingPanelProvider.notifier).open();
        final panel = find.byType(DesktopNowPlaying);
        await app.pumpUntil(
          () => panel.evaluate().isNotEmpty,
          what: 'the desktop Now Playing panel',
        );
        await settle();
        await npWiring('desktop-np', panel);
        container.read(nowPlayingPanelProvider.notifier).close();
        await settle();
        await mobilePhase('mobile412', const Size(412, 915));
      }
    } finally {
      // Put every changed setting back, also when an assertion failed.
      tester.platformDispatcher.clearTextScaleFactorTestValue();
      await container.read(appTextScaleProvider.notifier).set(textScale0);
      await container.read(themeChoiceProvider.notifier).set(theme0);
      await container.read(seekStyleTuningProvider.notifier).set(tuning0);
      await container.read(seekStyleChoiceProvider.notifier).set(style0);
      await container.read(seekPaintProvider.notifier).set(paint0);
      if (container.read(isPlayingProvider)) await player.pause();
      await settle();
      debugPrint('$_p restored: $paint0 $style0 $theme0 text=$textScale0');
    }
    expect(problems, isEmpty, reason: problems.join('\n'));
  }, timeout: const Timeout(Duration(minutes: 25)));
}
