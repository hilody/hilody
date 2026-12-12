import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/gestures.dart' show HitTestResult, PointerDeviceKind;
import 'package:flutter/rendering.dart' show OffsetLayer, RenderBox;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart'
    show DefaultTextStyle, Icon, Offset, Rect, RichText, Size, Text;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kanaru/l10n/gen/app_localizations.dart';
import 'package:kanaru/src/media/domain/play_context.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/playback/domain/repeat_mode.dart';
import 'package:kanaru/src/playback/state/now_playing_panel.dart';
import 'package:kanaru/src/playback/state/playback_providers.dart';
import 'package:kanaru/src/playback/ui/mini_player.dart';
import 'package:kanaru/src/router/state/router_provider.dart';
import 'package:kanaru/src/playback/ui/repeat_button.dart';
import 'package:kanaru/src/screens/now_playing/ui/desktop/desktop_now_playing.dart';
import 'package:kanaru/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:kanaru_ui/kanaru_ui.dart'
    show KCheckMark, KIcons, KRepeatIcon, KToggleIconButton, SelectionRow;
import 'package:material_ui/material_ui.dart' show Material, Scaffold;
import 'package:path_provider/path_provider.dart'
    show getExternalStorageDirectory;

import 'support/fixtures.dart';
import 'support/harness.dart';

/// Self-check of the repeat menu next to the sort dropdown: same dense size,
/// no check marks. Works on the Linux desktop shell (window 1400x900) and on
/// the Android phone (mobile shell, the device's own size). Screenshots (the
/// app's own root layer) go to `$SHOT_DIR` (default `/tmp/kanaru-it/shots`) as
/// `repeat-<platform>-<state>.png` and `sort-<platform>.png`. Measurements are
/// printed with the prefix `REPEAT-CHECK`.
///
/// Run (build lock for the compile only, device lock for the run):
/// ```
/// .claude/scripts/it-prepare.sh <ref> <linux|android> repeat_menu_selfcheck_test.dart
/// SHOT_DIR=<dir> .claude/scripts/it-run.sh <artifact dir>
/// ```
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('repeat menu and sort dropdown share the dense size', (
    tester,
  ) async {
    final platform = Platform.isAndroid ? 'android' : 'linux';
    if (!Platform.isAndroid) {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1400, 900);
      addTearDown(tester.view.reset);
    }

    final app = await startKanaru(tester);
    final container = app.container;
    final player = container.read(playerControllerProvider);

    final shotRoot = Platform.environment['SHOT_DIR'];
    Future<void> shot(String name) async {
      try {
        final view = tester.binding.renderViews.first;
        final layer = view.debugLayer! as OffsetLayer;
        final data = await tester.runAsync(() async {
          // The root layer works in physical pixels: take all of them.
          final image = await layer.toImage(
            Offset.zero & (view.size * tester.view.devicePixelRatio),
          );
          debugPrint(
            'REPEAT-CHECK shot $name size ${image.width}x${image.height}',
          );
          return image.toByteData(format: ui.ImageByteFormat.png);
        });
        final png = data!.buffer.asUint8List();
        if (Platform.isAndroid) {
          // The app's external files dir: the tester pulls the PNGs with adb.
          final base = await tester.runAsync(getExternalStorageDirectory);
          if (base == null) {
            debugPrint('REPEAT-CHECK screenshot $name FAILED: no files dir');
            return;
          }
          final dir = Directory('${base.path}/repeat-shots')
            ..createSync(recursive: true);
          final file = File('${dir.path}/$name.png')..writeAsBytesSync(png);
          debugPrint('REPEAT-CHECK shot $name ${file.path}');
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
        debugPrint('REPEAT-CHECK screenshot $name FAILED: $e');
      }
    }

    Future<void> settle() async {
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    /// Logs the menu rect, each row's height, text size, glyph size and the
    /// distance of the menu to every window edge.
    Rect? buttonRect;
    void measure(String label) {
      final rows = find.byType(SelectionRow);
      final window = tester.view.physicalSize / tester.view.devicePixelRatio;
      Rect? menu;
      final lines = <String>[];
      for (var i = 0; i < rows.evaluate().length; i++) {
        final row = rows.at(i);
        final rect = tester.getRect(row);
        menu = menu == null ? rect : menu.expandToInclude(rect);
        final text = find.descendant(of: row, matching: find.byType(Text));
        final fontSize = text.evaluate().isEmpty
            ? null
            : DefaultTextStyle.of(tester.element(text.first)).style.fontSize;
        final glyph = find.descendant(
          of: row,
          matching: find.byWidgetPredicate(
            (w) => w is Icon || w is KRepeatIcon,
          ),
        );
        final glyphSize = glyph.evaluate().isEmpty
            ? null
            : tester.getSize(glyph.first);
        lines.add(
          'row $i: height ${rect.height}, top ${rect.top}, '
          'font $fontSize, glyph $glyphSize',
        );
      }
      debugPrint('REPEAT-CHECK [$label] window $window');
      if (buttonRect != null) {
        debugPrint('REPEAT-CHECK [$label] trigger button $buttonRect');
      }
      for (var i = 0; i < rows.evaluate().length; i++) {
        final row = rows.at(i);
        // The style the title is painted with (merged by Text into RichText).
        final paint = find.descendant(of: row, matching: find.byType(RichText));
        final weight = paint.evaluate().isEmpty
            ? null
            : tester.widget<RichText>(paint.first).text.style?.fontWeight;
        final marks = find
            .descendant(
              of: row,
              matching: find.byWidgetPredicate(
                (w) => w is KCheckMark || (w is Icon && w.icon == KIcons.check),
              ),
            )
            .evaluate()
            .length;
        debugPrint(
          'REPEAT-CHECK [$label] row $i selected '
          '${tester.widget<SelectionRow>(row).selected}, weight $weight, '
          'check marks $marks',
        );
      }
      // The visible surface: the nearest raised Material around the rows.
      final surfaces = find
          .ancestor(of: rows.first, matching: find.byType(Material))
          .evaluate()
          .where((e) => (e.widget as Material).elevation > 0);
      if (surfaces.isNotEmpty) {
        final r = tester.getRect(find.byWidget(surfaces.first.widget));
        debugPrint(
          'REPEAT-CHECK [$label] surface $r (width ${r.width}); to edges: '
          'left ${r.left}, right ${window.width - r.right}, '
          'bottom ${window.height - r.bottom}',
        );
      }
      if (menu != null) {
        debugPrint(
          'REPEAT-CHECK [$label] rows rect $menu '
          '(width ${menu.width}); to edges: left ${menu.left}, '
          'right ${window.width - menu.right}, '
          'bottom ${window.height - menu.bottom}',
        );
      }
      for (final l in lines) {
        debugPrint('REPEAT-CHECK [$label] $l');
      }
    }

    // A fixture track only: the phone's own library is never played.
    final ids = await app.trackIdsByTitle();
    final id = TrackId(ids[fixtureTracks.first.title]!);
    await player.playTracks([
      id,
    ], context: const PlayContext(PlayContextKind.songs));
    await app.pumpUntil(
      () => container.read(nowPlayingProvider).value?.trackId == id,
      what: 'the fixture track to be playing',
    );
    await player.pause();

    // Open Now Playing the way each shell does, then use only the repeat
    // button inside that page (the player bar has one too).
    final Finder page;
    if (Platform.isAndroid) {
      final mini = find.byType(MiniPlayer).hitTestable();
      await app.pumpUntil(
        () => mini.evaluate().isNotEmpty,
        what: 'the mini player',
      );
      await tester.tap(mini.first);
      page = find.byType(MobileNowPlaying);
    } else {
      container.read(nowPlayingPanelProvider.notifier).open();
      page = find.byType(DesktopNowPlaying);
    }
    final repeat = find.descendant(
      of: page,
      matching: find.byType(RepeatButton),
    );
    bool panelOpen() =>
        Platform.isAndroid || container.read(nowPlayingPanelProvider).covered;
    await app.pumpUntil(
      () =>
          panelOpen() &&
          page.evaluate().isNotEmpty &&
          repeat.hitTestable().evaluate().isNotEmpty,
      what: 'Now Playing with its repeat button',
    );
    await settle();

    /// Logs where the repeat buttons are and what a tap at the one in the page
    /// would hit.
    void diagnose(String when) {
      final view = tester.view;
      final root = tester.binding.renderViews.first.size;
      final panel = container.read(nowPlayingPanelProvider);
      debugPrint(
        'REPEAT-CHECK diag [$when] view ${view.physicalSize} '
        'dpr ${view.devicePixelRatio}, root $root, panel open ${panel.open} '
        'covered ${panel.covered}, uri '
        '${container.read(routerProvider).routeInformationProvider.value.uri}',
      );
      final all = find.byType(RepeatButton);
      final inPage = repeat.evaluate().toSet();
      debugPrint(
        'REPEAT-CHECK diag [$when] RepeatButtons ${all.evaluate().length}, '
        'in page ${inPage.length}',
      );
      for (final e in all.evaluate()) {
        final box = e.renderObject! as RenderBox;
        final rect = box.localToGlobal(Offset.zero) & box.size;
        debugPrint(
          'REPEAT-CHECK diag [$when]   button $rect '
          'inPage ${inPage.contains(e)}, hitTestable '
          '${find.byWidget(e.widget).hitTestable().evaluate().isNotEmpty}',
        );
        final result = HitTestResult();
        tester.binding.hitTestInView(result, rect.center, view.viewId);
        final path = result.path
            .take(8)
            .map((h) => '${h.target.runtimeType}')
            .join(' > ');
        debugPrint('REPEAT-CHECK diag [$when]   hit at ${rect.center}: $path');
      }
      for (final e
          in find
              .descendant(
                of: find.byType(RepeatButton),
                matching: find.byType(KToggleIconButton),
              )
              .evaluate()) {
        final w = e.widget as KToggleIconButton;
        debugPrint(
          'REPEAT-CHECK diag [$when]   toggle enabled ${w.onPressed != null}',
        );
      }
    }

    diagnose('after open');

    /// Desktop Now Playing closes on a location change: say so when it did
    /// and open it again, so a closed page is told apart from a test bug.
    Future<void> ensureOpen(String state) async {
      if (Platform.isAndroid ||
          container.read(nowPlayingPanelProvider).covered) {
        return;
      }
      debugPrint(
        'REPEAT-CHECK [$state] Now Playing was closed by the app at '
        '${container.read(routerProvider).routeInformationProvider.value.uri}',
      );
      container.read(nowPlayingPanelProvider.notifier).open();
      await app.pumpUntil(
        () =>
            container.read(nowPlayingPanelProvider).covered &&
            repeat.hitTestable().evaluate().isNotEmpty,
        what: 'Now Playing to open again',
      );
      await settle();
    }

    // Desktop Now Playing hides its header after 3 s without pointer moves
    // (the Repeat button is in the track column, which stays): move a mouse
    // over the page like a user just before each tap, so the screenshots show
    // the header too. The menu opens upwards from the button there.
    TestGesture? mouse;
    var pointerAdded = false;
    Future<void> poke(Finder target) async {
      if (Platform.isAndroid) return;
      final g = mouse ??= await tester.createGesture(
        kind: PointerDeviceKind.mouse,
      );
      if (!pointerAdded) {
        await g.addPointer(location: Offset.zero);
        pointerAdded = true;
      }
      for (var attempt = 0; attempt < 3; attempt++) {
        // A key press and a mouse move both show the header (the page's key
        // handler and its hover region); do both, then let the fade-in end.
        await tester.sendKeyEvent(LogicalKeyboardKey.shiftLeft);
        await g.moveTo(tester.getCenter(page));
        await g.moveTo(tester.getCenter(target));
        await tester.pump(const Duration(milliseconds: 250));
        if (target.hitTestable().evaluate().isNotEmpty) return;
        debugPrint('REPEAT-CHECK poke attempt $attempt did not reveal it');
      }
    }

    /// Taps (or, with [hold], long-presses) [target] at its centre, or fails
    /// with the diagnostics when it is not there or not hit-testable (never
    /// `.first` on an empty finder).
    Future<void> tapGuarded(
      Finder target,
      String what, {
      bool hold = false,
    }) async {
      final hittable = target.hitTestable();
      if (hittable.evaluate().isEmpty) {
        diagnose('before tap $what');
        throw TestFailure('$what is not hit-testable; see REPEAT-CHECK diag');
      }
      if (hold) {
        await tester.longPress(hittable.first);
      } else {
        await tester.tap(hittable.first);
      }
    }

    Future<void> openRepeat(String state) async {
      await ensureOpen(state);
      await poke(repeat);
      if (repeat.hitTestable().evaluate().isNotEmpty) {
        buttonRect = tester.getRect(repeat.hitTestable().first);
      }
      // A tap steps the mode; a hold opens the menu.
      await tapGuarded(repeat, 'the repeat button ($state)', hold: true);
      await settle();
      expect(
        find.byType(SelectionRow),
        findsNWidgets(5),
        reason: 'repeat menu has five rows ($state)',
      );
      measure('repeat-$state');
      await shot('repeat-$platform-$state');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle();
      expect(find.byType(SelectionRow), findsNothing, reason: 'menu closed');
    }

    await player.setRepeat(RepeatMode.off);
    await settle();
    await openRepeat('off');
    await player.setRepeat(RepeatMode.one);
    await settle();
    await openRepeat('one');
    await player.setRepeatTimes(3);
    await settle();
    await openRepeat('counted3');
    await player.setRepeatTimes(0);
    await player.setRepeat(RepeatMode.all);
    await settle();
    await openRepeat('all');
    await player.setRepeat(RepeatMode.allShuffled);
    await settle();
    await openRepeat('allShuffled');
    await player.setRepeatTimes(0);
    await player.setRepeat(RepeatMode.off);

    // Sort dropdown of the Songs tab, for the size comparison.
    if (Platform.isAndroid) {
      // The phone's Now Playing is a pushed page: close it like Back does.
      await tester.binding.handlePopRoute();
    } else {
      container.read(nowPlayingPanelProvider.notifier).close();
    }
    await app.pumpUntil(
      () =>
          page.evaluate().isEmpty || !page.hitTestable().evaluate().isNotEmpty,
      what: 'Now Playing to close',
    );
    await settle();
    final sort = find
        .byTooltip(
          AppLocalizations.of(tester.element(find.byType(Scaffold).first))
              .libraryOrderTooltip,
        )
        .hitTestable();
    await app.pumpUntil(
      () => sort.evaluate().isNotEmpty,
      what: 'the sort button of the Songs tab',
    );
    buttonRect = tester.getRect(sort.first);
    await tapGuarded(sort, 'the sort button');
    await settle();
    expect(
      find.byType(SelectionRow),
      findsWidgets,
      reason: 'sort dropdown rows',
    );
    measure('sort');
    await shot('sort-$platform');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle();
    await mouse?.removePointer();
  }, timeout: const Timeout(Duration(minutes: 4)));
}
