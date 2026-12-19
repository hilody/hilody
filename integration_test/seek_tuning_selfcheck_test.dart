import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/rendering.dart' show OffsetLayer, RenderParagraph;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/media/domain/play_context.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/domain/seek_bar_options.dart';
import 'package:hilody/src/playback/domain/seek_bar_style.dart';
import 'package:hilody/src/playback/domain/seek_style_choice.dart';
import 'package:hilody/src/playback/domain/seek_style_tuning.dart';
import 'package:hilody/src/playback/state/now_playing_panel.dart';
import 'package:hilody/src/playback/state/playback_position_provider.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/state/seek_bar_style_provider.dart';
import 'package:hilody/src/playback/ui/mini_player.dart';
import 'package:hilody/src/router/state/router_provider.dart';
import 'package:hilody/src/screens/now_playing/ui/desktop/desktop_now_playing.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:hilody/src/screens/now_playing/ui/now_playing_seek_slot.dart';
import 'package:hilody/src/screens/settings/settings_routes.dart';
import 'package:hilody/src/screens/settings/state/appearance_settings.dart';
import 'package:hilody/src/screens/settings/state/display_settings.dart';
import 'package:hilody/src/screens/settings/ui/appearance/seek_bar_preview_card.dart'
    show SeekDemoBar;
import 'package:hilody/src/screens/settings/ui/appearance/seek_bar_style_labels.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:path_provider/path_provider.dart'
    show getExternalStorageDirectory;

import 'support/fixtures.dart';
import 'support/harness.dart';

const _p = 'SEEKTUNING-CHECK';

/// Self-check of per-style seek bar tuning (Cài đặt › Giao diện › Thanh tua):
/// the style cards with the passive ★ and ⚙, the "Dùng ★" row and picker, the
/// sheet of every built-in style (one ↺ in the header with Hoàn tác, Nét, ★ switch),
/// the Xem trước footer and notices, and the flat bar's Chấm / Đoạn strokes in
/// Now Playing (press, hover, mini player unchanged).
///
/// Linux runs the desktop shell at 1400x900, then the mobile shell at 412x915
/// (text 100 % and 200 %); Android runs at the phone's size. Screenshots go to
/// `$SHOT_DIR` as `seektuning-<platform>-<state>.png` (Android: the app's
/// external files dir, `seektuning-shots/`); every log line has the prefix
/// `SEEKTUNING-CHECK`. Every setting it changes (`playback.seek_bar_tuning`,
/// style, fallback, paint, theme, text scale) is put back.
///
/// ```
/// .claude/scripts/it-prepare.sh <ref> <linux|android> seek_tuning_selfcheck_test.dart
/// SHOT_DIR=<dir> .claude/scripts/it-run.sh <artifact dir>
/// ```
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('per-style seek bar tuning: page, sheets, picker, NP', (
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
      tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
    });

    final app = await startHilody(tester);
    final container = app.container;
    final player = container.read(playerControllerProvider);

    final paint0 = container.read(seekPaintProvider);
    final style0 = container.read(seekStyleChoiceProvider);
    final tuning0 = container.read(seekStyleTuningProvider);
    final fallback0 = container.read(seekBarFallbackProvider);
    final theme0 = container.read(themeChoiceProvider);
    final textScale0 = container.read(appTextScaleProvider);
    debugPrint(
      '$_p before: style=$style0 fallback=$fallback0 '
      'tuning=${tuning0.toJson()} paint=$paint0 theme=$theme0 '
      'text=$textScale0',
    );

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
      final name = 'seektuning-$platform-$state';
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
          final dir = Directory('${base.path}/seektuning-shots')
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

    /// Raw RGBA pixels of a logical [rect] of the window.
    Future<List<int>> pixelsOf(Rect rect) async {
      final dpr = tester.view.devicePixelRatio;
      final data = await tester.runAsync(() async {
        final image = await layer().toImage(
          Rect.fromLTRB(
            rect.left * dpr,
            rect.top * dpr,
            rect.right * dpr,
            rect.bottom * dpr,
          ),
        );
        return image.toByteData(format: ui.ImageByteFormat.rawRgba);
      });
      return data!.buffer.asUint8List();
    }

    Future<List<int>> pixels(Finder finder) =>
        pixelsOf(tester.getRect(finder.first));

    /// RGB of one logical point of the window.
    Future<List<int>> colourAt(Offset p) async {
      final px = await pixelsOf(Rect.fromLTWH(p.dx, p.dy, 1, 1));
      return px.sublist(0, 3);
    }

    int differing(List<int> a, List<int> b) {
      if (a.length != b.length) return -1;
      var n = 0;
      for (var i = 0; i < a.length; i++) {
        if (a[i] != b[i]) n++;
      }
      return n;
    }

    Future<void> settle() async {
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    /// Centres [finder] in its scrollable first (a mini player or a sheet edge
    /// can cover a widget that is only just visible), then taps it.
    Future<void> tapC(Finder finder) async {
      final target = finder.first;
      Scrollable.ensureVisible(
        tester.element(target),
        alignment: 0.5,
        duration: Duration.zero,
      );
      await tester.pump();
      await tester.tap(target);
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

    SeekStyleTuning tuning() => container.read(seekStyleTuningProvider);
    List<String> changed(SeekBarStyle s) =>
        tuning().changedKeys(s.name, seekOriginOf(s.name) ?? const {});

    Future<void> setTuning(SeekStyleTuning t) async {
      await container.read(seekStyleTuningProvider.notifier).set(t);
      await settle();
    }

    Future<void> setStyle(SeekBarStyle s) async {
      await container
          .read(seekStyleChoiceProvider.notifier)
          .set(BuiltinSeekStyle(s));
      await settle();
    }

    Future<void> setFallback(SeekBarFallback f) async {
      await container.read(seekBarFallbackProvider.notifier).set(f);
      await settle();
    }

    /// The page's own vertical scrollable: the widest one (on desktop the
    /// sidebar list comes first in the tree and is narrow).
    Finder pageScrollable() {
      Element? best;
      var bestWidth = -1.0;
      for (final e in find.byType(Scrollable).evaluate()) {
        final w = (e.renderObject! as RenderBox).size.width;
        if (w > bestWidth) {
          bestWidth = w;
          best = e;
        }
      }
      return find.byWidget(best!.widget);
    }

    /// Brings [finder] on screen, scrolling the lazy list when it is not built.
    Future<void> reveal(Finder finder, {Finder? within}) async {
      final scrollable = within == null
          ? pageScrollable()
          : find
                .descendant(of: within, matching: find.byType(Scrollable))
                .first;
      if (finder.evaluate().isEmpty) {
        // Start from the top, then scroll down: the list is lazy.
        await tester.drag(scrollable, const Offset(0, 4000));
        await settle();
        if (finder.evaluate().isEmpty) {
          await tester.scrollUntilVisible(
            finder,
            300,
            scrollable: scrollable,
            maxScrolls: 80,
          );
        }
      }
      await tester.ensureVisible(finder.first);
      await settle();
    }

    // ---- finders --------------------------------------------------------
    final cards = find.byType(KSeekStyleCard);
    final frame = find.byType(KCustomiseSheetFrame);
    Finder segRow(String title) => find.ancestor(
      of: find.text(title),
      matching: find.byWidgetPredicate(
        (w) => w.runtimeType.toString().startsWith('KSegmentedRow'),
      ),
    );
    // The sheet has no per-row reset any more: this must stay empty.
    Finder rowReset(String title) =>
        find.descendant(of: segRow(title), matching: find.byIcon(KIcons.reset));
    Finder pick(String row, String label) =>
        find.descendant(of: segRow(row), matching: find.text(label));

    Future<void> openPage() async {
      container.read(routerProvider).go(SettingsPaths.seekBar);
      await settle();
      await settle();
      await app.pumpUntil(
        () => cards.evaluate().isNotEmpty,
        what: 'the style cards',
      );
      await tester.ensureVisible(cards.first);
      await settle();
    }

    Future<void> openSheet(String state) async {
      await reveal(find.text(l10n().settingsSeekBarTune));
      await tapC(find.text(l10n().settingsSeekBarTune).first);
      await app.pumpUntil(
        () => frame.evaluate().isNotEmpty,
        what: 'the customise sheet ($state)',
      );
      await settle();
      drainErrors('open sheet $state');
    }

    Future<void> closeSheet() async {
      await tapC(
        find.byWidgetPredicate(
          (w) =>
              w is KIconButton &&
              w.tooltip == l10n().settingsSeekBarCustomiseClose,
        ),
      );
      await app.pumpUntil(
        () => frame.evaluate().isEmpty,
        what: 'the customise sheet to close',
      );
      await settle();
    }

    /// Which card is chosen / holds ★, from the card widgets.
    List<String> cardTitles(bool Function(KSeekStyleCard c) test) => [
      for (final w in tester.widgetList<KSeekStyleCard>(cards))
        if (test(w)) w.title,
    ];

    String name(SeekBarStyle s) => seekBarStyleTitle(l10n(), s);

    // The one ↺ in the sheet header, found by its tooltip.
    Finder headerReset(SeekBarStyle style) => find.byWidgetPredicate(
      (w) =>
          w is KIconButton &&
          w.tooltip == l10n().settingsSeekBarResetTooltip(name(style)),
      description: 'header reset',
    );
    bool headerResetOn(SeekBarStyle style) =>
        tester.widget<KIconButton>(headerReset(style)).onPressed != null;

    // ---- states ---------------------------------------------------------

    /// Cards: ★ on one card, ⚙ on the chosen one only, one chosen; a tap on
    /// another card moves only the choice.
    Future<void> cardsState(String prefix, {bool at200 = false}) async {
      await setTuning(SeekStyleTuning.empty);
      await setStyle(SeekBarStyle.bars);
      await setFallback(SeekBarFallback.flat);
      await openPage();
      final chosen = cardTitles((c) => c.selected);
      final stars = cardTitles((c) => c.fallback);
      final n = cards.evaluate().length;
      final gears = [
        for (var i = 0; i < n; i++)
          find
              .descendant(
                of: cards.at(i),
                matching: find.byIcon(KIcons.customise),
              )
              .evaluate()
              .length,
      ];
      final starIcons = [
        for (var i = 0; i < n; i++)
          find
              .descendant(
                of: cards.at(i),
                matching: find.byIcon(KIcons.fallbackStarFilled),
              )
              .evaluate()
              .length,
      ];
      debugPrint(
        '$_p cards $prefix: n=$n chosen=$chosen star=$stars gear=$gears '
        'starIcons=$starIcons',
      );
      check(n == SeekBarStyle.values.length, '$prefix: $n cards');
      check(
        chosen.length == 1 && chosen.single == name(SeekBarStyle.bars),
        '$prefix: chosen cards $chosen',
      );
      check(
        stars.length == 1 && stars.single == name(SeekBarStyle.flat),
        '$prefix: ★ cards $stars',
      );
      check(
        gears.where((g) => g > 0).length == 1 && gears.first == 1,
        '$prefix: ⚙ marks $gears (only the chosen card)',
      );
      check(
        starIcons.where((g) => g > 0).length == 1,
        '$prefix: ★ marks $starIcons',
      );
      // Title ellipsis, one line at every scale.
      for (var i = 0; i < n; i++) {
        final text = find.descendant(
          of: cards.at(i),
          matching: find.text(tester.widget<KSeekStyleCard>(cards.at(i)).title),
        );
        final paragraph = tester.renderObject<RenderParagraph>(text.first);
        debugPrint(
          '$_p card-title $prefix #$i "${paragraph.text.toPlainText()}" '
          'ellipsis=${paragraph.didExceedMaxLines} '
          'rect=${tester.getRect(cards.at(i))}',
        );
      }
      drainErrors('$prefix cards');
      await shot('$prefix-cards');

      // A tap on another card moves only the choice.
      await tester.ensureVisible(find.text(name(SeekBarStyle.squiggle)));
      await tapC(find.text(name(SeekBarStyle.squiggle)));
      await settle();
      check(
        container.read(seekStyleChoiceProvider) ==
            const BuiltinSeekStyle(SeekBarStyle.squiggle),
        '$prefix: tap on a card did not choose it',
      );
      check(
        container.read(seekBarFallbackProvider) == SeekBarFallback.flat,
        '$prefix: choosing a card moved ★',
      );
      check(
        cardTitles((c) => c.fallback).single == name(SeekBarStyle.flat),
        '$prefix: ★ card changed on choosing',
      );
      await shot('$prefix-cards-squiggle-chosen');
      await setStyle(SeekBarStyle.bars);
      if (!at200) {
        // Footer of Xem trước.
        await reveal(find.text(l10n().settingsSeekBarTune));
        final foot = find.textContaining(
          l10n().settingsSeekBarInUse,
          findRichText: true,
        );
        check(foot.evaluate().isNotEmpty, '$prefix: no "Đang dùng:" footer');
        check(
          find.text(l10n().settingsSeekBarTune).evaluate().isNotEmpty,
          '$prefix: no Tuỳ chỉnh button in the footer',
        );
      }
    }

    /// The reduce-motion notice, and a screen with the preview block.
    Future<void> noticeState(String prefix) async {
      await openPage();
      await tester.drag(pageScrollable(), const Offset(0, 2000));
      await settle();
      final notice = find.text(l10n().settingsSeekBarNoticeReduceMotion);
      check(notice.evaluate().isEmpty, '$prefix: reduce-motion notice w/o it');
      await shot('$prefix-preview-footer');
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      await settle();
      check(
        notice.evaluate().isNotEmpty,
        '$prefix: no reduce-motion notice with Giảm chuyển động on',
      );
      await shot('$prefix-notice-reduce-motion');
      tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
      await settle();
      check(notice.evaluate().isEmpty, '$prefix: notice stays after turn off');
      drainErrors('$prefix notices');
    }

    /// The ★ row and the picker; measures the edge of the 96 x 48 previews.
    Future<void> pickerState(String prefix) async {
      await setFallback(SeekBarFallback.flat);
      await openPage();
      final rowTitle = find.text(l10n().settingsSeekBarFallbackRowTitle);
      await reveal(rowTitle);
      check(
        find
            .text(
              l10n().settingsSeekBarFallbackRowValue(name(SeekBarStyle.flat)),
            )
            .evaluate()
            .isNotEmpty,
        '$prefix: row does not read "Dùng ★ Thanh phẳng"',
      );
      await shot('$prefix-fallback-row');
      await tapC(rowTitle);
      final pickerTitle = find.text(l10n().settingsSeekBarFallbackPickerTitle);
      await app.pumpUntil(
        () => pickerTitle.evaluate().isNotEmpty,
        what: 'the fallback picker',
      );
      await settle();
      final rows = find.byType(SelectionRow);
      // No plugins in this test: one row per built-in ★ style.
      check(
        rows.evaluate().length == SeekBarFallback.values.length,
        '$prefix: picker rows != ${SeekBarFallback.values.length}',
      );
      check(
        find
            .descendant(of: rows, matching: find.byType(KCheckMark))
            .evaluate()
            .isEmpty,
        '$prefix: picker rows show a check mark',
      );
      // The 96 x 48 picture of each row against the sheet behind it.
      final pics = find.byWidgetPredicate(
        (w) => w is SizedBox && w.width == 96 && w.height == 48,
      );
      for (var i = 0; i < pics.evaluate().length; i++) {
        final r = tester.getRect(pics.at(i));
        final inside = await colourAt(r.topLeft + const Offset(6, 3));
        final left = await colourAt(r.topLeft + const Offset(-5, 24));
        final above = await colourAt(r.topLeft + const Offset(48, -3));
        final edge = await colourAt(r.topLeft + const Offset(48, 0));
        int gap(List<int> a, List<int> b) =>
            [for (var k = 0; k < 3; k++) (a[k] - b[k]).abs()]
                .reduce((x, y) => x > y ? x : y);
        debugPrint(
          '$_p picker-edge $prefix #$i rect=$r inside=$inside left=$left '
          'above=$above edge=$edge gapEdgeOut=${gap(edge, above)} gapLeft=${gap(inside, left)} '
          'gapAbove=${gap(inside, above)}',
        );
      }
      drainErrors('$prefix picker');
      await shot('$prefix-fallback-picker');
      final before = container.read(seekStyleChoiceProvider);
      await tapC(
        find.descendant(
          of: rows,
          matching: find.text(name(SeekBarStyle.squiggle)),
        ),
      );
      await app.pumpUntil(
        () => pickerTitle.evaluate().isEmpty,
        what: 'the picker to close on a choice',
      );
      await settle();
      check(
        container.read(seekBarFallbackProvider) == SeekBarFallback.squiggle,
        '$prefix: picker did not move ★',
      );
      check(
        container.read(seekStyleChoiceProvider) == before,
        '$prefix: picker changed the chosen style',
      );
      await reveal(find.text(l10n().settingsSeekBarFallbackRowTitle));
      await shot('$prefix-fallback-moved');
      await setFallback(SeekBarFallback.flat);
    }

    /// One sheet: the header ↺ is dim at the origin, lit after an edit, resets
    /// the whole style with a toast and Hoàn tác; no row has a reset.
    Future<void> sheetState(
      String prefix,
      SeekBarStyle style,
      List<(String row, String label)> edits,
    ) async {
      await setTuning(SeekStyleTuning.empty);
      await setStyle(style);
      await openPage();
      await openSheet(style.name);
      final tag = '$prefix-sheet-${style.name}';
      check(
        find
            .text(l10n().settingsSeekBarCustomiseTitle(name(style)))
            .evaluate()
            .isNotEmpty,
        '$tag: no title "Tuỳ chỉnh · ${name(style)}"',
      );
      check(headerReset(style).evaluate().length == 1, '$tag: no header ↺');
      check(!headerResetOn(style), '$tag: header ↺ lit at the origin');
      for (final (row, _) in edits) {
        check(rowReset(row).evaluate().isEmpty, '$tag: ↺ on row "$row"');
      }
      await shot('$tag-default');

      // First edit: the header ↺ lights, no row gets one.
      await tapC(pick(edits.first.$1, edits.first.$2));
      await settle();
      check(changed(style).length == 1, '$tag: ${changed(style)} after 1 edit');
      check(headerResetOn(style), '$tag: header ↺ dim after an edit');
      check(rowReset(edits.first.$1).evaluate().isEmpty, '$tag: a row has a ↺');
      await shot('$tag-changed');

      // All edits, then the header ↺ with its toast.
      for (final (row, label) in edits) {
        await tapC(pick(row, label));
        await settle();
      }
      check(
        changed(style).length == edits.length,
        '$tag: ${changed(style)} after ${edits.length} edits',
      );
      final before = tuning();
      await shot('$tag-all-changed');
      await tapC(headerReset(style));
      await settle();
      check(changed(style).isEmpty, '$tag: reset left ${changed(style)}');
      check(!headerResetOn(style), '$tag: header ↺ lit after the reset');
      check(
        find
            .text(l10n().settingsSeekBarResetDone(name(style)))
            .evaluate()
            .isNotEmpty,
        '$tag: no toast after the reset',
      );
      final toast = find.text(l10n().settingsSeekBarResetDone(name(style)));
      if (toast.evaluate().isNotEmpty) {
        debugPrint(
          '$_p toast $tag rect=${tester.getRect(toast.first)} '
          'sheet=${tester.getRect(frame.first)}',
        );
      }
      await shot('$tag-reset-toast');
      // Hoàn tác puts the exact previous values back.
      await tapC(find.text(l10n().settingsSeekBarColourUndo));
      await settle();
      check(tuning() == before, '$tag: Hoàn tác did not restore the values');
      check(headerResetOn(style), '$tag: header ↺ dim after Hoàn tác');
      drainErrors(tag);
    }

    /// The ★ switch in the sheets of Lượn and Thanh phẳng.
    Future<void> starSwitchState(String prefix) async {
      for (final (style, holderFirst) in [
        (SeekBarStyle.flat, true),
        (SeekBarStyle.squiggle, false),
      ]) {
        await setFallback(SeekBarFallback.flat);
        await setStyle(style);
        await openPage();
        await openSheet('star-${style.name}');
        final tag = '$prefix-star-${style.name}';
        final sw = find.byType(KSwitchRow);
        await reveal(sw, within: frame);
        check(
          sw.evaluate().length == 1,
          '$tag: ${sw.evaluate().length} switches',
        );
        final row = tester.widget<KSwitchRow>(sw);
        check(row.value == holderFirst, '$tag: switch value ${row.value}');
        check(
          (row.onChanged == null) == holderFirst,
          '$tag: locked=${row.onChanged == null}, want $holderFirst',
        );
        await shot('$tag-before');
        if (!holderFirst) {
          await tapC(sw);
          await settle();
          check(
            container.read(seekBarFallbackProvider) == SeekBarFallback.squiggle,
            '$tag: switch did not move ★',
          );
          check(
            container.read(seekStyleChoiceProvider) == BuiltinSeekStyle(style),
            '$tag: switch changed the chosen style',
          );
          check(
            find
                .text(l10n().settingsSeekBarFallbackMoved(name(style)))
                .evaluate()
                .isNotEmpty,
            '$tag: no toast for the moved ★',
          );
          check(
            tester.widget<KSwitchRow>(sw).onChanged == null,
            '$tag: switch not locked once it holds ★',
          );
          await shot('$tag-after');
        }
        await closeSheet();
      }
      // The four wave styles have no ★ switch.
      for (final style in waveSeekBarStyles) {
        await setStyle(style);
        await openPage();
        await openSheet('noswitch-${style.name}');
        check(
          find.byType(KSwitchRow).evaluate().isEmpty,
          '$prefix: ${style.name} sheet has a ★ switch',
        );
        await closeSheet();
      }
      await setFallback(SeekBarFallback.flat);
    }

    /// Thanh phẳng Nét at thickness thin / mid / thick.
    Future<void> strokeState(String prefix) async {
      await setTuning(SeekStyleTuning.empty);
      await setStyle(SeekBarStyle.flat);
      await openPage();
      await openSheet('stroke');
      final thick = l10n().settingsSeekBarRowThickness;
      final stroke = l10n().settingsSeekBarRowStroke;
      final l = l10n();
      final thicknesses = [
        ('thin', l.settingsSeekBarOptThin, FlatThickness.thin),
        ('mid', l.settingsSeekBarOptMid, FlatThickness.mid),
        ('thick', l.settingsSeekBarOptThick, FlatThickness.thick),
      ];
      final strokes = [
        ('solid', l.settingsSeekBarOptSolid, FlatStroke.solid),
        ('dots', l.settingsSeekBarOptDots, FlatStroke.dots),
        ('dashes', l.settingsSeekBarOptDashes, FlatStroke.dashes),
      ];
      final bar = find.descendant(
        of: frame,
        matching: find.byType(SeekDemoBar),
      );
      for (final (tName, tLabel, tValue) in thicknesses) {
        await tapC(pick(thick, tLabel));
        await settle();
        for (final (sName, sLabel, sValue) in strokes) {
          await tapC(pick(stroke, sLabel));
          await settle();
          final o = flatOptionsOf(tuning(), SeekBarStyle.flat);
          check(
            o.thickness == tValue && o.stroke == sValue,
            '$prefix: flat options ${o.thickness}/${o.stroke}, '
            'want $tValue/$sValue',
          );
          debugPrint(
            '$_p stroke $prefix $tName/$sName bar=${tester.getRect(bar.first)}',
          );
          await shot('$prefix-flat-$tName-$sName');
        }
      }
      drainErrors('$prefix stroke');
      await tapC(headerReset(SeekBarStyle.flat));
      await settle();
      await closeSheet();
    }

    /// Now Playing with Thanh phẳng Chấm and Đoạn: mid song, press, hover.
    Future<void> npState(
      String prefix,
      Finder scope, {
      required bool hover,
    }) async {
      final slot = find.descendant(
        of: scope,
        matching: find.byType(NowPlayingSeekSlot),
      );
      await setStyle(SeekBarStyle.flat);
      final duration = container
          .read(playbackPositionProvider)
          .value!
          .duration!;
      await player.seek(duration ~/ 2);
      await settle();
      for (final (sName, value) in [
        ('solid', FlatStroke.solid),
        ('dots', FlatStroke.dots),
        ('dashes', FlatStroke.dashes),
      ]) {
        await setTuning(tuning().withValue('flat', 'stroke', value.name));
        await shot('$prefix-np-flat-$sName');
      }
      await setTuning(tuning().withValue('flat', 'stroke', 'dots'));
      final centre = tester.getCenter(slot.first);
      final at = <int>[0, 60, 120, 400];
      final frames = <List<int>>[];
      final rest = await pixels(slot);
      final gesture = await tester.startGesture(centre);
      var elapsed = 0;
      for (final t in at) {
        await tester.pump(Duration(milliseconds: t - elapsed));
        elapsed = t;
        frames.add(await pixels(slot));
        if (t == 60 || t == 400) await shot('$prefix-np-flat-dots-press-$t');
      }
      await gesture.up();
      await settle();
      debugPrint(
        '$_p press $prefix dots: bytes changed vs rest ${[for (final f in frames) differing(rest, f)]} at ms $at; between frames ${[for (var i = 1; i < frames.length; i++) differing(frames[i - 1], frames[i])]}',
      );
      check(
        differing(rest, frames.last) != 0,
        '$prefix: pressing the dotted flat bar changed nothing',
      );
      drainErrors('$prefix press');
      if (hover) {
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        final still = await pixels(slot);
        await mouse.moveTo(centre);
        await tester.pump(const Duration(milliseconds: 60));
        await shot('$prefix-np-flat-dots-hover-60');
        await settle();
        final hovered = await pixels(slot);
        debugPrint(
          '$_p hover $prefix dots: bytes changed ${differing(still, hovered)}',
        );
        await shot('$prefix-np-flat-dots-hover');
        await mouse.moveTo(Offset.zero);
        await settle();
        await mouse.removePointer();
      }
      await setTuning(tuning().withValue('flat', 'stroke', 'dashes'));
      await setTuning(tuning().withValue('flat', 'thickness', 'thick'));
      await shot('$prefix-np-flat-dashes-thick');
      await setTuning(tuning().withValue('flat', 'stroke', 'dots'));
      await shot('$prefix-np-flat-dots-thick');
      await setTuning(SeekStyleTuning.empty);
    }

    Future<void> mobilePhase(String prefix, Size? size) async {
      await setView(size, 1);
      await cardsState(prefix);
      await noticeState(prefix);
      await pickerState(prefix);
      await sheetState(prefix, SeekBarStyle.bars, [
        (l10n().settingsSeekBarRowDensity, l10n().settingsSeekBarOptDense),
        (l10n().settingsSeekBarRowRest, l10n().settingsSeekBarOptOutline),
      ]);
      await closeSheet();
      await starSwitchState(prefix);

      // Mini player: unchanged by a tuning change.
      container.read(routerProvider).go('/library/songs');
      await settle();
      final mini = find.byType(MiniPlayer).hitTestable();
      await app.pumpUntil(
        () => mini.evaluate().isNotEmpty,
        what: 'the mini player',
      );
      await setStyle(SeekBarStyle.flat);
      await setTuning(SeekStyleTuning.empty);
      final miniPlain = await pixels(mini);
      await setTuning(
        tuning()
            .withValue('flat', 'stroke', 'dots')
            .withValue('flat', 'thickness', 'thick'),
      );
      final miniTuned = await pixels(mini);
      check(
        differing(miniPlain, miniTuned) == 0,
        '$prefix: the mini player changed with a tuned flat bar',
      );
      await shot('$prefix-miniplayer-tuned');
      await setTuning(SeekStyleTuning.empty);
      await tapC(mini.first);
      final page = find.byType(MobileNowPlaying);
      await app.pumpUntil(
        () => page.evaluate().isNotEmpty,
        what: 'the mobile Now Playing page',
      );
      await settle();
      await npState(prefix, page, hover: false);
      container.read(routerProvider).go('/library/songs');
      await settle();
    }

    /// 200 % text at phone size: cards, ★ row, picker, flat sheet.
    Future<void> bigTextPhase(String prefix, Size? size) async {
      await setView(size, 2);
      final p = '$prefix-200';
      await cardsState(p, at200: true);
      await pickerState(p);
      await sheetState(p, SeekBarStyle.flat, [
        (l10n().settingsSeekBarRowThickness, l10n().settingsSeekBarOptThick),
        (l10n().settingsSeekBarRowStroke, l10n().settingsSeekBarOptDots),
      ]);
      await closeSheet();
      await starSwitchState(p);
      await setView(size, 1);
    }

    try {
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
      await app.pumpUntil(
        () => container.read(playbackPositionProvider).value?.duration != null,
        what: 'the duration of the fixture track',
        listen: [playbackPositionProvider],
      );
      await player.pause();
      debugPrint(
        '$_p note: no fixture track lacks a waveform: the no-waveform notice '
        'and the ★ replacing a wave style on a real track are not driven',
      );

      if (Platform.isAndroid) {
        await mobilePhase('android', null);
        await bigTextPhase('android', null);
      } else {
        // Desktop shell: page, sheets (side sheet), picker, Now Playing panel.
        await cardsState('desktop');
        await noticeState('desktop');
        await pickerState('desktop');
        for (final (style, edits) in [
          (
            SeekBarStyle.bars,
            [
              (
                l10n().settingsSeekBarRowDensity,
                l10n().settingsSeekBarOptDense,
              ),
              (l10n().settingsSeekBarRowRest, l10n().settingsSeekBarOptOutline),
            ],
          ),
          (
            SeekBarStyle.dots,
            [
              (
                l10n().settingsSeekBarRowDensity,
                l10n().settingsSeekBarOptLoose,
              ),
              (
                l10n().settingsSeekBarRowFeedback,
                l10n().settingsSeekBarOptLens,
              ),
            ],
          ),
          (
            SeekBarStyle.line,
            [
              (
                l10n().settingsSeekBarRowDensity,
                l10n().settingsSeekBarOptDense,
              ),
              (
                l10n().settingsSeekBarRowFeedback,
                l10n().settingsSeekBarOptJelly,
              ),
            ],
          ),
          (
            SeekBarStyle.mirror,
            [
              (
                l10n().settingsSeekBarRowDensity,
                l10n().settingsSeekBarOptLoose,
              ),
              (l10n().settingsSeekBarRowRest, l10n().settingsSeekBarOptHidden),
            ],
          ),
          (
            SeekBarStyle.squiggle,
            [
              (
                l10n().settingsSeekBarRowAmplitude,
                l10n().settingsSeekBarOptHigh,
              ),
              (
                l10n().settingsSeekBarRowWavelength,
                l10n().settingsSeekBarOptLong,
              ),
            ],
          ),
          (
            SeekBarStyle.flat,
            [
              (
                l10n().settingsSeekBarRowThickness,
                l10n().settingsSeekBarOptThick,
              ),
              (l10n().settingsSeekBarRowStroke, l10n().settingsSeekBarOptDots),
            ],
          ),
        ]) {
          await sheetState('desktop', style, edits);
          await closeSheet();
        }
        await starSwitchState('desktop');
        await strokeState('desktop');
        container.read(routerProvider).go('/library/songs');
        await settle();
        container.read(nowPlayingPanelProvider.notifier).open();
        final panel = find.byType(DesktopNowPlaying);
        await app.pumpUntil(
          () => panel.evaluate().isNotEmpty,
          what: 'the desktop Now Playing panel',
        );
        await settle();
        await npState('desktop', panel, hover: true);
        container.read(nowPlayingPanelProvider.notifier).close();
        await settle();
        await mobilePhase('mobile412', const Size(412, 915));
        await strokeState('mobile412');
        await bigTextPhase('mobile412', const Size(412, 915));
      }
      if (Platform.isAndroid) await strokeState('android');
    } finally {
      // Put every changed setting back, also when an assertion failed.
      tester.platformDispatcher.clearTextScaleFactorTestValue();
      tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
      await container.read(appTextScaleProvider.notifier).set(textScale0);
      await container.read(themeChoiceProvider.notifier).set(theme0);
      await container.read(seekStyleTuningProvider.notifier).set(tuning0);
      await container.read(seekBarFallbackProvider.notifier).set(fallback0);
      await container.read(seekStyleChoiceProvider.notifier).set(style0);
      await container.read(seekPaintProvider.notifier).set(paint0);
      if (container.read(isPlayingProvider)) await player.pause();
      await settle();
      debugPrint(
        '$_p restored: style=$style0 fallback=$fallback0 '
        'tuning=${tuning0.toJson()} paint=$paint0 theme=$theme0 '
        'text=$textScale0',
      );
    }
    expect(problems, isEmpty, reason: problems.join('\n'));
  }, timeout: const Timeout(Duration(minutes: 40)));
}
