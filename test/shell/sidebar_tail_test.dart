import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/domain/sleep_timer_state.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/screens/settings/state/appearance_settings.dart';
import 'package:hilody/src/shell/ui/mobile_sidebar.dart';
import 'package:hilody/src/shell/ui/sidebar_bottom_fade.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../playback/ui/sleep_timer/sleep_timer_modal_host.dart'
    show runningEndOf, runningMinutes, runningTracks;
import 'support/sidebar_host.dart';

/// A tooltip by its message (`find.byTooltip` looks in semantics, where the
/// sidebar's tooltips are not).
Finder _byTip(String message) => find.byWidgetPredicate(
  (w) => w is Tooltip && w.message == message,
  description: 'Tooltip "$message"',
);

Finder _sleepRow([String label = 'Hẹn giờ ngủ']) => navRowLabelled(label);
Finder _themeRow() => navRowLabelled('Chủ đề');
Finder _settingsRow() => navRowLabelled('Settings');

KNavRow _row(Finder f) => f.evaluate().single.widget as KNavRow;

/// The rows of the sidebar as (top, height), in tree order.
List<(double, double)> _geometry(WidgetTester tester) => [
  for (final e in navRows.evaluate())
    (
      tester.getTopLeft(find.byElementPredicate((x) => x == e)).dy,
      tester.getSize(find.byElementPredicate((x) => x == e)).height,
    ),
];

void _jump(WidgetTester tester, double? to) {
  final position = tester
      .state<ScrollableState>(find.byType(Scrollable))
      .position;
  position.jumpTo(to ?? position.maxScrollExtent);
}

/// Whether a song is loaded, which a test can flip while a dialog is open.
class _HasSong extends Notifier<bool> {
  @override
  bool build() => true;
  void set(bool v) => state = v;
}

final _hasSong = NotifierProvider<_HasSong, bool>(_HasSong.new);

void main() {
  group('bottom fade', () {
    SidebarBottomFadeState fade(WidgetTester t) =>
        t.state(find.byType(SidebarBottomFade));

    for (final expanded in [true, false]) {
      testWidgets('while there is more below, expanded: $expanded', (t) async {
        await pumpSidebar(t, expanded: expanded);
        await t.pump();
        expect(fade(t).fading, isTrue);
        final list = t.state<ScrollableState>(find.byType(Scrollable).first);
        list.position.jumpTo(list.position.maxScrollExtent);
        await t.pump();
        await t.pump();
        expect(fade(t).fading, isFalse);
      });
    }

    testWidgets('none when everything fits', (t) async {
      await pumpSidebar(t, height: 1400);
      await t.pump();
      expect(fade(t).fading, isFalse);
    });

    // Without a screen reader: with one, Flutter asks for frames itself.
    testWidgets('two scrolls in one frame: the last one counts', (t) async {
      await pumpSidebar(t, height: 500);
      await t.pump();
      _jump(t, null);
      await t.pump();
      await t.pump();
      final end = t
          .state<ScrollableState>(find.byType(Scrollable))
          .position
          .maxScrollExtent;
      _jump(t, end - 4);
      _jump(t, end);
      await t.pump();
      await t.pump();
      expect(fade(t).fading, isFalse);
    }, semanticsEnabled: false);

    testWidgets('fades after the window gets short', (t) async {
      await pumpSidebar(t, height: 1400);
      await t.pumpAndSettle();
      t.view.physicalSize = Size(t.view.physicalSize.width, 500);
      await t.pump();
      // Only draws if the sidebar asked for a frame.
      await t.pump();
      await t.pump();
      expect(fade(t).fading, isTrue);
    }, semanticsEnabled: false);

    testWidgets('keyboard focus stays above the fade', (t) async {
      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTraditional;
      addTearDown(
        () => FocusManager.instance.highlightStrategy =
            FocusHighlightStrategy.automatic,
      );
      await pumpSidebar(t);
      final bottom = t.getRect(find.byType(SidebarBottomFade)).bottom;
      var scrolled = false;
      for (var i = 0; i < 14; i++) {
        await t.sendKeyEvent(LogicalKeyboardKey.tab);
        await t.pumpAndSettle();
        final box =
            FocusManager.instance.primaryFocus!.context!.findRenderObject()!
                as RenderBox;
        final end = box.localToGlobal(Offset(0, box.size.height)).dy;
        scrolled = scrolled || scrollOffset(t) > 0;
        if (fade(t).fading) {
          expect(end, lessThanOrEqualTo(bottom - SidebarBottomFade.height));
        }
      }
      expect(scrolled, isTrue);
    });
  });

  group('layout', () {
    testWidgets('a tall window: the spare height goes before the tail', (
      tester,
    ) async {
      await pumpSidebar(tester, height: 1400);
      expect(tester.takeException(), isNull);
      expect(
        tester
            .state<ScrollableState>(find.byType(Scrollable))
            .position
            .maxScrollExtent,
        0,
      );
      // Settings stops 8 dp padding + the 4 dp gap above the bottom edge.
      expect(tester.getBottomLeft(_settingsRow()).dy, closeTo(1400 - 12, 0.5));
      final theme = tester.getTopLeft(_themeRow()).dy;
      final sleep = tester.getTopLeft(_sleepRow()).dy;
      final settings = tester.getTopLeft(_settingsRow()).dy;
      expect(theme, lessThan(sleep));
      expect(sleep, lessThan(settings));
      // A gap between the last nav item and the tail.
      final last = tester.getBottomLeft(navRowLabelled('Item i11')).dy;
      expect(theme - last, greaterThan(200));
    });

    testWidgets('a short window scrolls the whole list, last row at the end', (
      tester,
    ) async {
      await pumpSidebar(tester, height: 500);
      final position = tester
          .state<ScrollableState>(find.byType(Scrollable))
          .position;
      expect(position.maxScrollExtent, greaterThan(0));
      _jump(tester, null);
      await tester.pump();
      expect(position.pixels, position.maxScrollExtent);
      expect(tester.getBottomLeft(_settingsRow()).dy, closeTo(500 - 12, 0.5));
      // Nothing is pinned: the first row went up with the scroll.
      expect(tester.getTopLeft(navRowLabelled('Item i0')).dy, lessThan(0));
    });

    testWidgets('mobile: three icon buttons, no layout error, scrolls', (
      tester,
    ) async {
      await pumpSidebar(tester, mobile: true, height: 500);
      expect(tester.takeException(), isNull);
      expect(find.byType(KSegmented<ThemeChoice>), findsOneWidget);
      expect(find.text('Hilody'), findsOneWidget);
      expect(
        tester
            .state<ScrollableState>(find.byType(Scrollable))
            .position
            .maxScrollExtent,
        greaterThan(0),
      );
    });

    testWidgets('mobile theme buttons keep their size at 200 % text', (
      tester,
    ) async {
      await pumpSidebar(tester, mobile: true, height: 1400);
      final normal = tester.getSize(find.byType(KSegmented<ThemeChoice>));
      await pumpSidebar(tester, mobile: true, height: 1400, textScale: 2);
      expect(tester.getSize(find.byType(KSegmented<ThemeChoice>)), normal);
    });

    testWidgets('mobile bottom inset: the last row stops above it', (
      tester,
    ) async {
      await pumpSidebar(
        tester,
        mobile: true,
        height: 500,
        padding: const FakeViewPadding(bottom: 34),
      );
      _jump(tester, null);
      await tester.pump();
      expect(
        tester.getBottomLeft(_settingsRow()).dy,
        closeTo(500 - 34 - 12, 0.5),
      );
    });

    testWidgets('mobile 3-button bar: no row is drawn or tapped under it', (
      tester,
    ) async {
      await pumpSidebar(
        tester,
        mobile: true,
        height: 500,
        padding: const FakeViewPadding(bottom: 48),
      );
      // The list is longer than the screen, and its viewport ends above the
      // bar, so what is under the bar is neither painted nor hit.
      expect(
        tester
            .state<ScrollableState>(find.byType(Scrollable))
            .position
            .maxScrollExtent,
        greaterThan(0),
      );
      expect(
        tester.getRect(find.byType(SingleChildScrollView)).bottom,
        500 - 48,
      );
      _jump(tester, null);
      await tester.pump();
      expect(
        tester.getBottomLeft(_settingsRow()).dy,
        closeTo(500 - 48 - 12, 0.5),
      );
    });

    testWidgets(
      'mobile left inset 47: content stays 256 wide, rows move over',
      (tester) async {
        await pumpSidebar(
          tester,
          mobile: true,
          height: 1400,
          padding: const FakeViewPadding(left: 47, top: 24),
        );
        final sidebar = find.byType(MobileSidebar);
        expect(tester.getSize(sidebar).width, 303);
        expect(
          tester.getTopLeft(navRowLabelled('Item i0')).dx,
          closeTo(47 + 12, 0.5),
        );
        expect(tester.getSize(navRowLabelled('Item i0')).width, 256 - 24);
      },
    );
  });

  group('scroll offset', () {
    testWidgets('desktop keeps it over a page change and a rail change', (
      tester,
    ) async {
      final rig = await pumpSidebar(tester, height: 500);
      _jump(tester, 150);
      await tester.pump();
      final before = scrollOffset(tester);
      expect(before, 150);
      rig.selectedId.value = 'i5';
      await tester.pump();
      expect(scrollOffset(tester), before);
      rig.expanded.value = false;
      await tester.pumpAndSettle();
      expect(scrollOffset(tester), before);
      rig.expanded.value = true;
      await tester.pumpAndSettle();
      expect(scrollOffset(tester), before);
    });
  });

  group('tooltip placement', () {
    const dimmed = 'Hẹn giờ ngủ, chưa có bài đang phát';

    for (final width in [360.0, 412.0]) {
      testWidgets('phone $width wide: the dimmed sleep row tip stays on '
          'screen', (tester) async {
        await pumpSidebar(
          tester,
          mobile: true,
          width: width,
          height: 1400,
          hasTrack: false,
        );
        await tester.longPress(_sleepRow());
        await tester.pump(const Duration(milliseconds: 100));
        final tip = find.text(dimmed);
        expect(tip, findsOneWidget);
        final rect = tester.getRect(tip);
        expect(rect.left, greaterThanOrEqualTo(0));
        expect(rect.right, lessThanOrEqualTo(width));
      });
    }

    testWidgets('desktop rail: the tip sits right of the icon', (tester) async {
      await pumpSidebar(tester, expanded: false, width: 1200, height: 1400);
      final target = tester.getRect(navRowLabelled('Item i0'));
      await tester.longPress(navRowLabelled('Item i0'));
      await tester.pump(const Duration(milliseconds: 100));
      final tipRect = tester.getRect(find.text('Item i0'));
      expect(tipRect.left, greaterThan(target.center.dx));
    });
  });

  group('scrollbar', () {
    testWidgets('desktop platform: none under the sidebar, still scrolls', (
      tester,
    ) async {
      await pumpSidebar(tester, width: 1200, height: 600);
      final position = tester
          .state<ScrollableState>(find.byType(Scrollable))
          .position;
      expect(position.maxScrollExtent, greaterThan(0));
      expect(find.byType(Scrollbar), findsNothing);
      expect(find.byType(RawScrollbar), findsNothing);
      await tester.drag(find.byType(Scrollable), const Offset(0, -100));
      await tester.pump();
      expect(position.pixels, greaterThan(0));
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
  });

  group('rail change', () {
    for (final scale in [1.0, 2.0]) {
      for (final toRail in [true, false]) {
        testWidgets('rows match the settled layout at 0, 50 and 100 ms '
            '(${toRail ? 'to rail' : 'to full'}, text $scale, timer running)', (
          tester,
        ) async {
          final rig = await pumpSidebar(
            tester,
            height: 1800,
            textScale: scale,
            expanded: !toRail,
            timer: runningMinutes(),
          );
          // The layout it is going to have, settled.
          rig.expanded.value = toRail;
          await tester.pumpAndSettle();
          final target = _geometry(tester);
          rig.expanded.value = !toRail;
          await tester.pumpAndSettle();
          expect(_geometry(tester), isNot(target));

          rig.expanded.value = toRail;
          await tester.pump();
          for (final ms in [0, 50, 50]) {
            if (ms > 0) await tester.pump(Duration(milliseconds: ms));
            expect(tester.takeException(), isNull);
            final now = _geometry(tester);
            expect(now.length, target.length);
            for (var i = 0; i < now.length; i++) {
              expect(now[i].$1, closeTo(target[i].$1, 0.01), reason: 'top $i');
              expect(now[i].$2, closeTo(target[i].$2, 0.01), reason: 'h $i');
            }
          }
          await tester.pumpAndSettle();
        });
      }
    }

    testWidgets('reduced motion: the width changes within one frame', (
      tester,
    ) async {
      final rig = await pumpSidebar(tester, reduceMotion: true);
      rig.expanded.value = false;
      await tester.pump();
      expect(tester.getSize(find.byKey(const ValueKey('sidebar'))).width, 72);
      rig.expanded.value = true;
      await tester.pump();
      expect(tester.getSize(find.byKey(const ValueKey('sidebar'))).width, 240);
    });
  });

  group('sleep timer row', () {
    final cases = <String, ({dynamic state, String value})>{
      'minutes': (state: runningMinutes(), value: '23:41'),
      'tracks': (state: runningTracks(), value: '3 bài'),
      'end of track': (
        state: runningEndOf(SleepTimerMode.endOfTrack),
        value: 'Bài',
      ),
      'end of album': (
        state: runningEndOf(SleepTimerMode.endOfAlbum),
        value: 'Album',
      ),
      'end of queue, unknown count': (
        state: runningEndOf(SleepTimerMode.endOfQueue),
        value: 'Cuối hàng',
      ),
    };
    for (final MapEntry(:key, :value) in cases.entries) {
      testWidgets('running, $key: filled dotted glyph and "${value.value}"', (
        tester,
      ) async {
        await pumpSidebar(tester, timer: value.state);
        final row = _row(_sleepRow());
        expect(row.value, value.value);
        expect(row.active, isTrue);
        expect(row.held, isFalse);
        expect(row.glyph, isA<KDotIcon>());
        expect(row.onTap, isNotNull);
      });
    }

    testWidgets('end of queue shows the songs left, else "Cuối hàng"', (
      tester,
    ) async {
      await pumpSidebar(
        tester,
        timer: runningEndOf(SleepTimerMode.endOfQueue),
        queue: (left: 7, total: 9),
      );
      expect(_row(_sleepRow()).value, '7 bài');
    });

    testWidgets('off: icon and name, no value', (tester) async {
      await pumpSidebar(tester);
      final row = _row(_sleepRow());
      expect(row.value, isNull);
      expect(row.glyph, isNull);
      expect(row.active, isFalse);
      expect(row.onTap, isNotNull);
    });

    testWidgets('counting held: marked held', (tester) async {
      await pumpSidebar(tester, timer: runningMinutes(held: true));
      final row = _row(_sleepRow());
      expect(row.held, isTrue);
      expect((row.glyph! as KDotIcon).held, isTrue);
    });

    testWidgets('it ends while the sidebar is open: the row goes quiet', (
      tester,
    ) async {
      final rig = await pumpSidebar(tester, timer: runningMinutes());
      expect(_row(_sleepRow()).value, '23:41');
      rig.timer.set(const SleepTimerState.off());
      await tester.pump();
      expect(_row(_sleepRow()).value, isNull);
      expect(_row(_sleepRow()).glyph, isNull);
    });

    testWidgets('no song, no timer: dimmed, says why, cannot be pressed', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpSidebar(tester, hasTrack: false);
      expect(_row(_sleepRow()).onTap, isNull);
      expect(
        tester.getSemantics(_sleepRow()).label,
        'Hẹn giờ ngủ, chưa có bài đang phát',
      );
      expect(_byTip('Hẹn giờ ngủ, chưa có bài đang phát'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('no song but a running timer: pressable, to turn it off', (
      tester,
    ) async {
      await pumpSidebar(tester, hasTrack: false, timer: runningMinutes());
      expect(_row(_sleepRow()).onTap, isNotNull);
      expect(_row(_sleepRow()).value, '23:41');
    });

    testWidgets('rail: icon only, tooltip names the timer', (tester) async {
      await pumpSidebar(tester, expanded: false, timer: runningMinutes());
      expect(find.text('23:41'), findsNothing);
      expect(_byTip('Hẹn giờ ngủ: còn 23:41'), findsOneWidget);
    });

    testWidgets('the spoken text holds within a minute and changes after', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final rig = await pumpSidebar(tester, timer: runningMinutes());
      String spoken() => tester.getSemantics(_sleepRow()).label;
      final first = spoken();
      expect(first, contains('24 phút'));
      rig.timer.set(
        runningMinutes(remaining: const Duration(minutes: 23, seconds: 5)),
      );
      await tester.pump();
      expect(spoken(), first);
      rig.timer.set(
        runningMinutes(remaining: const Duration(minutes: 22, seconds: 50)),
      );
      await tester.pump();
      expect(spoken(), isNot(first));
      handle.dispose();
    });
  });

  group('text size and language', () {
    for (final scale in [1.3, 2.0]) {
      for (final locale in [const Locale('vi'), const Locale('en')]) {
        testWidgets('${locale.languageCode} at $scale: value whole, apart from '
            'the name', (tester) async {
          await pumpSidebar(
            tester,
            height: 1800,
            textScale: scale,
            locale: locale,
            timer: runningTracks(left: 12),
          );
          expect(tester.takeException(), isNull);
          final row = _sleepRow(
            locale.languageCode == 'en' ? 'Sleep timer' : 'Hẹn giờ ngủ',
          );
          final value = find.descendant(
            of: row,
            matching: find.textContaining('12'),
          );
          final label = find.descendant(
            of: row,
            matching: find.byWidgetPredicate(
              (w) => w is Text && w.data == _row(row).label,
            ),
          );
          final rowRect = tester.getRect(row);
          final v = tester.getRect(value);
          final l = tester.getRect(label);
          expect(rowRect.height, greaterThanOrEqualTo(48));
          expect(
            rowRect.contains(v.topLeft) && rowRect.contains(v.bottomRight),
            isTrue,
            reason: 'value inside the row',
          );
          expect(l.overlaps(v), isFalse);
          // The text itself is not cut: it is not ellipsized or clipped.
          final text = tester.widget<Text>(value);
          expect(text.overflow, isNull);
          expect(text.maxLines, isNull);
        });
      }
    }
  });

  group('theme', () {
    testWidgets('desktop: the row shows the choice and cycles on a press', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final rig = await pumpSidebar(tester, height: 1400);
      expect(_row(_themeRow()).value, 'Theo hệ thống');
      expect(
        tester.getSemantics(_themeRow()).label,
        'Chủ đề: Theo hệ thống · bấm để đổi sang Sáng',
      );
      final seen = <ThemeChoice>[];
      for (var i = 0; i < 3; i++) {
        await tester.tap(_themeRow());
        await tester.pump();
        seen.add(rig.container.read(themeChoiceProvider));
      }
      expect(seen, [ThemeChoice.light, ThemeChoice.dark, ThemeChoice.system]);
      handle.dispose();
    });

    testWidgets('desktop rail: icon only, the same spoken name', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpSidebar(tester, expanded: false);
      expect(find.text('Theo hệ thống'), findsNothing);
      expect(
        tester.getSemantics(_themeRow()).label,
        'Chủ đề: Theo hệ thống · bấm để đổi sang Sáng',
      );
      handle.dispose();
    });

    testWidgets('mobile: a button picks at once, order system, light, dark', (
      tester,
    ) async {
      final rig = await pumpSidebar(tester, mobile: true, height: 1400);
      final tips = [
        for (final t in tester.widgetList<Tooltip>(
          find.descendant(
            of: find.byType(KSegmented<ThemeChoice>),
            matching: find.byType(Tooltip),
          ),
        ))
          t.message,
      ];
      expect(tips, ['Theo hệ thống', 'Sáng', 'Tối']);
      await tester.tap(_byTip('Tối'));
      await tester.pump();
      expect(rig.container.read(themeChoiceProvider), ThemeChoice.dark);
      final seg = tester.widget<KSegmented<ThemeChoice>>(
        find.byType(KSegmented<ThemeChoice>),
      );
      expect(seg.value, ThemeChoice.dark);
    });

    testWidgets('a pick keeps the scroll offset and the keyboard focus', (
      tester,
    ) async {
      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTraditional;
      final rig = await pumpSidebar(tester, mobile: true, height: 500);
      _jump(tester, null);
      await tester.pump();
      final offset = scrollOffset(tester);
      // Tab until a segment has focus.
      for (var i = 0; i < 40; i++) {
        final label = FocusManager.instance.primaryFocus?.debugLabel ?? '';
        if (label.startsWith('KSegmented')) break;
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      final focused = FocusManager.instance.primaryFocus!;
      expect(focused.debugLabel, startsWith('KSegmented'));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(
        rig.container.read(themeChoiceProvider),
        isNot(ThemeChoice.system),
      );
      expect(scrollOffset(tester), offset);
      expect(
        FocusManager.instance.primaryFocus?.debugLabel,
        startsWith('KSegmented'),
      );
      expect(find.byType(KSegmented<ThemeChoice>), findsOneWidget);
    });

    testWidgets('the Settings picker keeps its own order', (tester) async {
      expect(ThemeChoice.values, [
        ThemeChoice.system,
        ThemeChoice.dark,
        ThemeChoice.light,
      ]);
    });
  });

  group('keyboard', () {
    testWidgets('Tab walks every row to Theme, Sleep timer, Settings; one '
        'ring; the row scrolls into view', (tester) async {
      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTraditional;
      await pumpSidebar(tester, height: 500);
      final seen = <String>[];
      for (var i = 0; i < 15; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        final context = FocusManager.instance.primaryFocus!.context!;
        final row = context.findAncestorWidgetOfExactType<KNavRow>()!;
        seen.add(row.label);
        final rings = tester
            .widgetList<KFocusRing>(find.byType(KFocusRing))
            .where((r) => r.visible);
        expect(rings.length, 1, reason: row.label);
        final rect = tester.getRect(
          find.byElementPredicate((e) => e == context),
        );
        expect(rect.bottom, lessThanOrEqualTo(500.5), reason: row.label);
        expect(rect.top, greaterThanOrEqualTo(-0.5), reason: row.label);
      }
      expect(seen, [
        for (var i = 0; i < 12; i++) 'Item i$i',
        'Chủ đề',
        'Hẹn giờ ngủ',
        'Settings',
      ]);
    });
  });

  group('focus after the sleep dialog (desktop)', () {
    testWidgets('comes back to the row', (tester) async {
      await pumpSidebar(tester, width: 1280, height: 1400);
      await tester.tap(_sleepRow());
      await tester.pumpAndSettle();
      expect(find.textContaining('45 phút'), findsWidgets);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.textContaining('45 phút'), findsNothing);
      expect(FocusManager.instance.primaryFocus, _row(_sleepRow()).focusNode);
    });

    testWidgets('goes to Settings when the row went dim meanwhile', (
      tester,
    ) async {
      final rig = await pumpSidebar(
        tester,
        width: 1280,
        height: 1400,
        hasTrackOverride: hasCurrentTrackProvider.overrideWith(
          (ref) => ref.watch(_hasSong),
        ),
      );
      await tester.tap(_sleepRow());
      await tester.pumpAndSettle();
      expect(find.textContaining('45 phút'), findsWidgets);
      // The song goes: the dialog has nothing to set and closes, the row dims.
      rig.container.read(_hasSong.notifier).set(false);
      await tester.pumpAndSettle();
      expect(_row(_sleepRow()).onTap, isNull);
      expect(find.textContaining('45 phút'), findsNothing);
      expect(
        FocusManager.instance.primaryFocus,
        _row(_settingsRow()).focusNode,
      );
    });
  });

  group('focus survives a change of tooltip', () {
    int rings() => tester0
        .widgetList<KFocusRing>(find.byType(KFocusRing))
        .where((r) => r.visible)
        .length;

    testWidgets('a nav row keeps keyboard focus from full to rail and back', (
      tester,
    ) async {
      tester0 = tester;
      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTraditional;
      final rig = await pumpSidebar(tester, height: 1400);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final node = FocusManager.instance.primaryFocus!;
      expect(
        node.context!.findAncestorWidgetOfExactType<KNavRow>()!.label,
        'Item i0',
      );
      expect(rings(), 1);
      rig.expanded.value = false;
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus, same(node));
      expect(rings(), 1);
      rig.expanded.value = true;
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus, same(node));
      expect(rings(), 1);
    });

    testWidgets('the sleep row keeps focus on a rail change, loses it only '
        'when it becomes disabled', (tester) async {
      tester0 = tester;
      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTraditional;
      final rig = await pumpSidebar(
        tester,
        height: 1400,
        hasTrackOverride: hasCurrentTrackProvider.overrideWith(
          (ref) => ref.watch(_hasSong),
        ),
      );
      // Tab to the sleep row: twelve items, then the theme row, then it.
      for (var i = 0; i < 14; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      final node = _row(_sleepRow()).focusNode!;
      expect(FocusManager.instance.primaryFocus, same(node));
      expect(rings(), 1);
      rig.expanded.value = false;
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus, same(node));
      rig.expanded.value = true;
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus, same(node));
      expect(rings(), 1);

      rig.container.read(_hasSong.notifier).set(false);
      await tester.pumpAndSettle();
      expect(_row(_sleepRow()).onTap, isNull);
      expect(FocusManager.instance.primaryFocus, isNot(same(node)));
      rig.container.read(_hasSong.notifier).set(true);
      await tester.pumpAndSettle();
      expect(_row(_sleepRow()).onTap, isNotNull);
      expect(tester.takeException(), isNull);
    });
  });
}

late WidgetTester tester0;
