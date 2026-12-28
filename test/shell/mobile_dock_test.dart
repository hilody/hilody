import 'dart:async';

import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/shell/ui/dock_geometry.dart';
import 'package:hilody/src/shell/ui/mobile_dock.dart';
import 'package:hilody/src/router/state/router_provider.dart';
import 'package:hilody/src/screens/settings/state/appearance_settings.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/app_harness.dart';
import '../support/bottom_bar_finders.dart';
import '../support/nav_fixture.dart';

const _sel = Key('selection');
const _mini = Key('mini');
const _bar = Key('bar');
const _strip = Key('strip');
const _button = Key('button');

/// Sets the window size and the system insets (the view's padding).
void _view(
  WidgetTester tester, {
  Size size = const Size(400, 800),
  double left = 0,
  double top = 0,
  double right = 0,
  double bottom = 0,
}) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  final pad = FakeViewPadding(
    left: left,
    top: top,
    right: right,
    bottom: bottom,
  );
  tester.view.padding = pad;
  tester.view.viewPadding = pad;
  addTearDown(tester.view.reset);
}

/// A scaffold with a [MobileDock] of plain boxes; [body] fills the page.
Widget _dockHost({
  bool selection = false,
  bool mini = false,
  bool bar = false,
  bool hidden = false,
  double top = 0,
  Widget? body,
  Widget? selectionChild,
  Widget? button,
  Widget? miniChild,
  Widget? barChild,
  TextDirection direction = TextDirection.ltr,
}) => MaterialApp(
  builder: (_, child) =>
      Directionality(textDirection: direction, child: child!),
  home: Scaffold(
    extendBody: true,
    body: body ?? const SizedBox.expand(),
    bottomNavigationBar: MobileDock(
      hidden: hidden,
      topInset: top,
      miniPlayerHeight: 72,
      selection:
          selectionChild ??
          (selection ? const SizedBox(key: _sel, height: 56) : null),
      miniPlayer: mini
          ? miniChild ?? const SizedBox(key: _mini, height: 72)
          : null,
      bottomBar: bar ? barChild ?? const SizedBox(key: _bar, height: 56) : null,
      minimised: button,
    ),
  ),
);

Rect _rect(WidgetTester tester, Key key) => tester.getRect(find.byKey(key));

const _round = SizedBox(key: _button);

/// Keeps its state only as long as its element lives.
class _Kept extends StatefulWidget {
  const _Kept({super.key, this.height});

  final double? height;

  @override
  State<_Kept> createState() => _KeptState();
}

class _KeptState extends State<_Kept> {
  @override
  Widget build(BuildContext context) => SizedBox(height: widget.height);
}

void _buttonRows() {
  for (final width in [320.0, 360.0, 393.0, 700.0]) {
    for (final direction in TextDirection.values) {
      final ltr = direction == TextDirection.ltr;
      double endGap(Rect r) => ltr ? width - r.right : r.left;
      double startGap(Rect r) => ltr ? r.left : width - r.right;

      testWidgets('button beside the lowest block, $width ${direction.name}', (
        tester,
      ) async {
        _view(tester, size: Size(width, 800));
        final narrow = width < 600;
        await tester.pumpWidget(
          _dockHost(
            mini: true,
            bar: narrow,
            button: _round,
            barChild: const SizedBox(key: _bar, height: 60),
            direction: direction,
          ),
        );
        final button = _rect(tester, _button);
        final block = _rect(tester, narrow ? _bar : _mini);
        expect(button.size, const Size(56, 56));
        expect(endGap(button), 16);
        expect(startGap(block), 16);
        // 8 between the two.
        expect(startGap(button) - (startGap(block) + block.width), 8);
        if (narrow) {
          expect(block.height, 60);
          expect(button.center.dy, block.center.dy);
          expect(800 - block.bottom, 8);
          // The mini player keeps the whole row.
          expect(_rect(tester, _mini).width, width - 32);
          expect(block.top - _rect(tester, _mini).bottom, 8);
        } else {
          expect(block.height, 72);
          expect(button.bottom, block.bottom);
          expect(800 - block.bottom, 8);
        }
      });

      testWidgets('a lone button, $width ${direction.name}', (tester) async {
        _view(tester, size: Size(width, 800));
        var taps = 0;
        await tester.pumpWidget(
          _dockHost(
            button: _round,
            direction: direction,
            body: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => taps++,
              child: const SizedBox.expand(),
            ),
          ),
        );
        final button = _rect(tester, _button);
        final row = width < 600 ? 60.0 : 56.0;
        expect(button.size, const Size(56, 56));
        expect(endGap(button), 16);
        expect(800 - button.center.dy, 8 + row / 2);
        expect(tester.getSize(find.byType(MobileDock)).height, row + 8);
        // Beside it, the row is the page's.
        await tester.tapAt(
          Offset(ltr ? button.left - 4 : button.right + 4, button.center.dy),
        );
        await tester.tapAt(Offset(width / 2, button.center.dy));
        expect(taps, 2);
      });
    }

    if (width < 600) {
      testWidgets('the button adds no height to a bar, $width', (tester) async {
        _view(tester, size: Size(width, 800));
        Future<double> height({Widget? button}) async {
          await tester.pumpWidget(
            _dockHost(
              mini: true,
              bar: true,
              button: button,
              barChild: const SizedBox(key: _bar, height: 60),
            ),
          );
          return tester.getSize(find.byType(MobileDock)).height;
        }

        expect(await height(button: _round), await height());
      });
    }
  }

  testWidgets('at 700 the mini player keeps its state as the button comes and '
      'goes', (tester) async {
    _view(tester, size: const Size(700, 800));
    Future<State> pump({Widget? button}) async {
      await tester.pumpWidget(
        _dockHost(
          mini: true,
          button: button,
          miniChild: const _Kept(key: _mini, height: 72),
        ),
      );
      return tester.state(find.byKey(_mini));
    }

    final state = await pump();
    expect(await pump(button: _round), same(state));
    expect(await pump(), same(state));
  });

  for (final width in [400.0, 700.0]) {
    testWidgets('at $width the bar and the button keep their state as a song '
        'starts and ends', (tester) async {
      _view(tester, size: Size(width, 800));
      final keys = [_button, if (width < 600) _bar];
      Future<List<State>> pump({required bool song}) async {
        await tester.pumpWidget(
          _dockHost(
            mini: song,
            bar: width < 600,
            button: const _Kept(key: _button),
            barChild: const _Kept(key: _bar, height: 60),
          ),
        );
        return [for (final k in keys) tester.state(find.byKey(k))];
      }

      final before = await pump(song: false);
      expect(await pump(song: true), before);
      expect(await pump(song: false), before);
    });
  }

  for (final size in [const Size(360, 640), const Size(800, 360)]) {
    testWidgets('$size, selection expanded, button, text 200 %: the button is '
        'whole', (tester) async {
      _view(tester, size: size, top: 24);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildHilodyTheme(brightness: Brightness.light),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: Scaffold(
            extendBody: true,
            body: const SizedBox.expand(),
            bottomNavigationBar: MobileDock(
              topInset: 24,
              miniPlayerHeight: 72,
              selection: KSelectionPanel(
                expanded: true,
                bodyHeight: 460,
                header: const SizedBox(height: 56, key: _sel),
                body: ListView(children: const [SizedBox(height: 900)]),
              ),
              miniPlayer: const SizedBox(key: _mini),
              bottomBar: size.width < 600
                  ? const SizedBox(key: _bar, height: 60)
                  : null,
              minimised: _round,
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      final dock = tester.getRect(find.byType(MobileDock));
      final button = _rect(tester, _button);
      expect(button.size, const Size(56, 56));
      expect(button.top, greaterThanOrEqualTo(dock.top));
      expect(button.bottom, lessThanOrEqualTo(dock.bottom));
      expect(_rect(tester, _sel).bottom, lessThanOrEqualTo(button.top));
    });
  }

  testWidgets('folded: the mini player takes taps where it dropped, the '
      'button leaves with the bar', (tester) async {
    _view(tester);
    var taps = 0;
    var buttonTaps = 0;
    final progress = ValueNotifier(1.0);
    addTearDown(progress.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: KDockFold(
          progress: progress,
          folded: true,
          distance: 68,
          unfold: () {},
          child: Scaffold(
            extendBody: true,
            body: const SizedBox.expand(),
            bottomNavigationBar: MobileDock(
              miniPlayerHeight: 72,
              miniPlayer: GestureDetector(
                key: _mini,
                behavior: HitTestBehavior.opaque,
                onTap: () => taps++,
              ),
              bottomBar: const SizedBox(height: 60),
              minimised: GestureDetector(
                key: _button,
                behavior: HitTestBehavior.opaque,
                onTap: () => buttonTaps++,
              ),
            ),
          ),
        ),
      ),
    );
    // Down by the bar and the gap under it, and out of reach.
    final button = _rect(tester, _button);
    expect(button.top, 800 - 8 - 60 + 2 + 68);
    await tester.tapAt(button.topCenter + const Offset(0, 1));
    expect(buttonTaps, 0);
    await tester.tapAt(_rect(tester, _mini).bottomCenter - const Offset(0, 4));
    expect(taps, 1);
  });

  for (final stays in [false, true]) {
    testWidgets('a returning dock: the button rises unless it stays ($stays)', (
      tester,
    ) async {
      _view(tester);
      final arrival = AnimationController(vsync: tester);
      addTearDown(arrival.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            extendBody: true,
            body: const SizedBox.expand(),
            bottomNavigationBar: MobileDock(
              arrival: arrival,
              minimised: _round,
              minimisedStays: stays,
              bottomBar: const SizedBox(key: _bar, height: 60),
            ),
          ),
        ),
      );
      final start = _rect(tester, _button);
      final barStart = _rect(tester, _bar);
      final fade = tester.widget<FadeTransition>(
        find
            .ancestor(
              of: find.byKey(_button),
              matching: find.byType(FadeTransition),
            )
            .first,
      );
      expect(fade.opacity.value, stays ? 1 : 0);
      arrival.value = 1;
      await tester.pump();
      // Half of the row and the gap under it.
      expect(barStart.top - _rect(tester, _bar).top, 34);
      expect(start.top - _rect(tester, _button).top, stays ? 0 : 34);
    });
  }
}

void main() {
  group('the minimised button', _buttonRows);

  group('inset to bottom gap', () {
    test('Android and other platforms: the inset, at least 8', () {
      for (final p in [
        TargetPlatform.android,
        TargetPlatform.linux,
        TargetPlatform.fuchsia,
      ]) {
        expect(dockBottomGap(p, 0), 8, reason: '$p');
        expect(dockBottomGap(p, 24), 24, reason: '$p');
        expect(dockBottomGap(p, 48), 48, reason: '$p');
      }
    });

    test('iOS: the inset capped at 20, at least 8', () {
      expect(dockBottomGap(TargetPlatform.iOS, 0), 8);
      expect(dockBottomGap(TargetPlatform.iOS, 12), 12);
      expect(dockBottomGap(TargetPlatform.iOS, 34), 20);
    });
  });

  group('gaps', () {
    for (final (sel, mini, bar) in [
      (false, false, true),
      (true, false, true),
      (false, true, true),
      (true, true, true),
    ]) {
      testWidgets('selection $sel, song $mini: 8 between blocks only', (
        tester,
      ) async {
        _view(tester);
        await tester.pumpWidget(
          _dockHost(selection: sel, mini: mini, bar: bar),
        );
        final shown = [if (sel) _sel, if (mini) _mini, if (bar) _bar];
        for (var i = 1; i < shown.length; i++) {
          expect(
            _rect(tester, shown[i]).top - _rect(tester, shown[i - 1]).bottom,
            8,
            reason: '$sel $mini block $i',
          );
        }
        // 8 from the bottom edge, 16 from the sides; nothing above the top
        // block (the dock is exactly as tall as its content).
        final last = _rect(tester, shown.last);
        expect(800 - last.bottom, 8);
        expect(last.left, 16);
        expect(400 - last.right, 16);
        final dock = tester.getRect(find.byType(MobileDock));
        expect(_rect(tester, shown.first).top, dock.top);
      });
    }

    testWidgets('stacked: a mini player card moved down onto the bar stays '
        'behind it', (tester) async {
      _view(tester);
      var barTaps = 0;
      var miniTaps = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            extendBody: true,
            body: const SizedBox.expand(),
            bottomNavigationBar: MobileDock(
              miniPlayerHeight: 72,
              // The card sits where the bar is: its own height and the gap.
              miniPlayer: Transform.translate(
                offset: const Offset(0, 72 + 8),
                child: GestureDetector(
                  key: _mini,
                  behavior: HitTestBehavior.opaque,
                  onTap: () => miniTaps++,
                  child: const SizedBox(height: 72),
                ),
              ),
              bottomBar: GestureDetector(
                key: _bar,
                behavior: HitTestBehavior.opaque,
                onTap: () => barTaps++,
                child: const SizedBox(height: 56),
              ),
            ),
          ),
        ),
      );
      final bar = _rect(tester, _bar);
      expect(
        tester.getRect(find.byKey(_mini)).overlaps(bar),
        isTrue,
        reason: 'the card really covers the bar',
      );
      await tester.tapAt(bar.center);
      expect(barTaps, 1);
      expect(miniTaps, 0);
    });

    testWidgets('no bar items: no bar and no gap for it', (tester) async {
      _view(tester);
      await tester.pumpWidget(_dockHost(mini: true));
      expect(find.byKey(_bar), findsNothing);
      expect(800 - _rect(tester, _mini).bottom, 8);
    });
  });

  testWidgets('selection, web page strip, mini player, bar: 8 between', (
    tester,
  ) async {
    _view(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          extendBody: true,
          body: const SizedBox.expand(),
          bottomNavigationBar: MobileDock(
            miniPlayerHeight: 72,
            selection: const SizedBox(key: _sel, height: 56),
            strip: const SizedBox(key: _strip),
            miniPlayer: const SizedBox(key: _mini),
            bottomBar: const SizedBox(key: _bar, height: 56),
          ),
        ),
      ),
    );
    final blocks = [_sel, _strip, _mini, _bar];
    for (var i = 1; i < blocks.length; i++) {
      expect(
        _rect(tester, blocks[i]).top - _rect(tester, blocks[i - 1]).bottom,
        8,
        reason: 'block $i',
      );
    }
    expect(_rect(tester, _strip).height, 48);
    expect(
      _rect(tester, _sel).top,
      tester.getRect(find.byType(MobileDock)).top,
    );
  });

  for (final size in [const Size(360, 640), const Size(800, 360)]) {
    testWidgets('$size, selection expanded, strip, text 200 %: the strip is '
        'not cut', (tester) async {
      _view(tester, size: size, top: 24);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildHilodyTheme(brightness: Brightness.light),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: Scaffold(
            extendBody: true,
            body: const SizedBox.expand(),
            bottomNavigationBar: MobileDock(
              topInset: 24,
              miniPlayerHeight: 72,
              selection: KSelectionPanel(
                expanded: true,
                bodyHeight: 460,
                header: const SizedBox(height: 56, key: _sel),
                body: ListView(children: const [SizedBox(height: 900)]),
              ),
              strip: const SizedBox(key: _strip),
              miniPlayer: const SizedBox(key: _mini),
              bottomBar: size.width < 600
                  ? const SizedBox(key: _bar, height: 56)
                  : null,
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      final dock = tester.getRect(find.byType(MobileDock));
      // Room kept above: status bar + header (56) + two-line SnackBar. 360
      // high, the blocks that are never cut (200) reach 3 dp into it.
      expect(
        dock.top,
        greaterThanOrEqualTo(size.height == 360 ? 160 : 24 + 56 + 83),
      );
      expect(dock.bottom, size.height);
      expect(_rect(tester, _strip).height, 48);
      expect(_rect(tester, _strip).top, greaterThanOrEqualTo(dock.top));
      expect(_rect(tester, _mini).top - _rect(tester, _strip).bottom, 8);
    });
  }

  group('system insets', () {
    testWidgets('left 47 and right 48 plus 16 at the sides', (tester) async {
      _view(tester, left: 47, right: 48);
      await tester.pumpWidget(_dockHost(mini: true, bar: true));
      for (final key in [_mini, _bar]) {
        final r = _rect(tester, key);
        expect(r.left, 63, reason: '$key');
        expect(400 - r.right, 64, reason: '$key');
      }
    });

    for (final inset in [0.0, 24.0, 48.0]) {
      testWidgets('bottom inset $inset on Android', (tester) async {
        _view(tester, bottom: inset);
        await tester.pumpWidget(_dockHost(bar: true));
        expect(800 - _rect(tester, _bar).bottom, inset < 8 ? 8 : inset);
      });
    }

    testWidgets('bottom inset 34 on iOS gives 20', (tester) async {
      _view(tester, bottom: 34);
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        await tester.pumpWidget(_dockHost(bar: true));
        expect(800 - _rect(tester, _bar).bottom, 20);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  });

  group('touches and the keyboard', () {
    testWidgets('a tap in a gap reaches the page below', (tester) async {
      _view(tester);
      var taps = 0;
      await tester.pumpWidget(
        _dockHost(
          mini: true,
          bar: true,
          body: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => taps++,
            child: const SizedBox.expand(),
          ),
        ),
      );
      final mini = _rect(tester, _mini);
      final bar = _rect(tester, _bar);
      // Between the two blocks, beside the bar, and under the bar.
      await tester.tapAt(Offset(200, (mini.bottom + bar.top) / 2));
      await tester.tapAt(Offset(3, bar.center.dy));
      await tester.tapAt(Offset(200, bar.bottom + 4));
      expect(taps, 3);
    });

    testWidgets('keyboard open: the dock is hidden and leaves no gap', (
      tester,
    ) async {
      _view(tester);
      await tester.pumpWidget(
        _dockHost(mini: true, bar: true, hidden: true, body: const _Probe()),
      );
      expect(find.byKey(_bar), findsNothing);
      expect(find.byKey(_bar, skipOffstage: false), findsOneWidget);
      expect(find.text('pad 0.0'), findsOneWidget);
    });

    testWidgets('the last list row ends above the dock', (tester) async {
      _view(tester, bottom: 24);
      await tester.pumpWidget(
        _dockHost(
          mini: true,
          bar: true,
          body: ListView(
            children: [
              for (var i = 0; i < 30; i++)
                SizedBox(height: 56, child: Text('row $i', key: Key('row$i'))),
            ],
          ),
        ),
      );
      await tester.drag(find.byType(ListView), const Offset(0, -5000));
      await tester.pumpAndSettle();
      final dockTop = _rect(tester, _mini).top;
      expect(
        tester.getRect(find.byKey(const Key('row29'))).bottom,
        lessThanOrEqualTo(dockTop),
      );
    });
  });

  testWidgets('873 x 393, panel expanded, song, SnackBar: fits, nothing cut', (
    tester,
  ) async {
    _view(tester, size: const Size(873, 393), top: 24);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildHilodyTheme(brightness: Brightness.light),
        home: Builder(
          builder: (context) => Scaffold(
            extendBody: true,
            body: Align(
              alignment: Alignment.topCenter,
              child: TextButton(
                onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('line one\nline two')),
                ),
                child: const Text('snack'),
              ),
            ),
            bottomNavigationBar: MobileDock(
              topInset: 24,
              miniPlayerHeight: 72,
              selection: KSelectionPanel(
                expanded: true,
                bodyHeight: 460,
                header: const SizedBox(height: 56, key: _sel),
                body: ListView(
                  children: [
                    for (var i = 0; i < 20; i++)
                      SizedBox(height: 56, child: Text('s$i')),
                  ],
                ),
              ),
              miniPlayer: const SizedBox(key: _mini, height: 72),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('snack'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
    final dock = tester.getRect(find.byType(MobileDock));
    // Room kept above the dock: status bar + header (56) + two-line SnackBar.
    expect(dock.top, greaterThanOrEqualTo(24 + 56 + 83));
    final snack = tester.getRect(find.byType(SnackBar));
    expect(snack.top, greaterThanOrEqualTo(24 + 56));
    expect(snack.bottom, lessThanOrEqualTo(dock.top));
    expect(_rect(tester, _sel).height, 56);
    expect(_rect(tester, _mini).bottom, lessThanOrEqualTo(393 - 8));
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  for (final bar in [true, false]) {
    testWidgets('a window too short for every block cuts the top, not the '
        'last block (${bar ? 'with' : 'without'} a bar)', (tester) async {
      _view(tester, size: const Size(400, 160), bottom: 48);
      await tester.pumpWidget(_dockHost(mini: true, selection: true, bar: bar));
      expect(tester.takeException(), isNull);
      final last = _rect(tester, bar ? _bar : _mini);
      expect(last.bottom, 160 - 48);
      expect(last.top, greaterThanOrEqualTo(0));
      final dock = tester.getRect(find.byType(MobileDock));
      expect(dock.top, greaterThanOrEqualTo(0));
      expect(dock.bottom, lessThanOrEqualTo(160));
    });
  }

  testWidgets('below 600 the bar does not move when a song starts or ends', (
    tester,
  ) async {
    _view(tester, size: const Size(599, 800));
    await tester.pumpWidget(_dockHost(bar: true));
    final before = _rect(tester, _bar);
    await tester.pumpWidget(_dockHost(bar: true, mini: true));
    expect(_rect(tester, _bar), before);
    await tester.pumpWidget(_dockHost(bar: true));
    expect(_rect(tester, _bar), before);
  });

  group('inside the shell', () {
    Future<ProviderContainer> pumpShell(
      WidgetTester tester, {
      bool song = false,
    }) => pumpHilodyApp(
      tester,
      extensions: [const NavFixture()],
      width: 400,
      height: 800,
      overrides: [if (song) hasCurrentTrackProvider.overrideWithValue(true)],
    );

    /// The visible SnackBar surface (without its margin).
    Rect snackSurface(WidgetTester tester) => tester.getRect(
      find
          .descendant(
            of: find.byType(SnackBar),
            matching: find.byType(Material),
          )
          .first,
    );

    Future<void> showSnack(WidgetTester tester) async {
      ScaffoldMessenger.of(tester.element(find.byType(Scaffold).first))
          .showSnackBar(const SnackBar(content: Text('hello')));
      await tester.pump(const Duration(milliseconds: 400));
    }

    testWidgets('a SnackBar sits exactly 8 above the dock', (tester) async {
      _view(tester, bottom: 24);
      await pumpShell(tester, song: true);
      await showSnack(tester);
      final dockTop = tester.getTopLeft(find.byType(MobileDock)).dy;
      // The dock's visible top block is the mini player.
      final miniTop = tester.getTopLeft(find.byType(KBottomBar)).dy - 8 - 72;
      expect(dockTop, closeTo(miniTop, 0.01));
      expect(dockTop - snackSurface(tester).bottom, closeTo(8, 0.01));
      await tester.pumpAndSettle(const Duration(seconds: 5));
    });

    testWidgets('a sheet opened from a page follows a later theme change', (
      tester,
    ) async {
      _view(tester);
      final c = await pumpShell(tester);
      await c.read(themeChoiceProvider.notifier).set(ThemeChoice.light);
      await tester.pumpAndSettle();
      final page = tester.element(find.byType(Scaffold).first);
      unawaited(
        showModalBottomSheet<void>(
          context: page,
          builder: (_) => const SizedBox(height: 100, child: Text('sheet')),
        ),
      );
      await tester.pumpAndSettle();
      final sheet = tester.element(find.text('sheet'));
      expect(Theme.of(sheet).brightness, Brightness.light);
      await c.read(themeChoiceProvider.notifier).set(ThemeChoice.dark);
      await tester.pumpAndSettle();
      expect(Theme.of(sheet).brightness, Brightness.dark);
      // The SnackBar gap is still the dock's.
      await showSnack(tester);
      final dockTop = tester.getTopLeft(find.byType(MobileDock)).dy;
      expect(dockTop - snackSurface(tester).bottom, closeTo(8, 0.01));
      await tester.pumpAndSettle(const Duration(seconds: 5));
    });

    testWidgets('a page pushed over the shell keeps the usual SnackBar place', (
      tester,
    ) async {
      _view(tester);
      final c = await pumpShell(tester);
      c.read(routerProvider).push('/gear');
      await tester.pumpAndSettle();
      expect(find.text('page /gear'), findsOneWidget);
      await showSnack(tester);
      // Material's own margin under a floating SnackBar.
      expect(800 - snackSurface(tester).bottom, closeTo(10, 0.01));
      await tester.pumpAndSettle(const Duration(seconds: 5));
    });

    for (final inset in [24.0, 48.0]) {
      testWidgets('a page below Settings keeps the system inset $inset', (
        tester,
      ) async {
        _view(tester, bottom: inset);
        final c = await pumpHilodyApp(tester, width: 400, height: 800);
        c.read(routerProvider).go('/settings/about');
        await tester.pumpAndSettle();
        expect(bottomBar(), findsNothing);
        expect(find.byType(MobileDock), findsNothing);
        final pad = MediaQuery.paddingOf(
          tester.element(find.byType(PageHeader)),
        ).bottom;
        expect(pad, inset);
      });
    }

    testWidgets('the page pad is the dock height; keyboard open drops it', (
      tester,
    ) async {
      _view(tester);
      await pumpShell(tester, song: true);
      double pad() =>
          MediaQuery.paddingOf(tester.element(find.text('page /'))).bottom;
      // 72 + 8 + 60 + 8.
      expect(pad(), 148);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      expect(bottomBar(), findsNothing);
      expect(pad(), 0);
      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.pumpAndSettle();
      expect(bottomBar(), findsOneWidget);
      expect(pad(), 148);
    });
  });
}

class _Probe extends StatelessWidget {
  const _Probe();

  @override
  Widget build(BuildContext context) =>
      Text('pad ${MediaQuery.paddingOf(context).bottom}');
}
