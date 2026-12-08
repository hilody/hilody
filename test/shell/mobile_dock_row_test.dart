import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/playback/ui/mini_player.dart';
import 'package:kanaru/src/shell/ui/dock_geometry.dart';
import 'package:kanaru/src/shell/ui/mobile_dock.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../playback/support/ui_host.dart';

const _sel = Key('selection');
const _mini = Key('mini');
const _bar = Key('bar');

/// Sets the window size and the system insets.
void _view(
  WidgetTester tester, {
  required Size size,
  double left = 0,
  double right = 0,
  double bottom = 0,
  double top = 0,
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

/// Counts how often its state is created, to prove a block is not rebuilt
/// from scratch when the layout changes.
class _Probe extends StatefulWidget {
  const _Probe({super.key, required this.height, required this.created});

  final double height;
  final List<Object> created;

  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> {
  @override
  void initState() {
    super.initState();
    widget.created.add(this);
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: widget.height,
    child: const ColoredBox(color: Colors.red),
  );
}

Widget _host({
  required bool mini,
  bool bar = true,
  bool selection = false,
  List<Object>? miniCreated,
  List<Object>? barCreated,
  double top = 0,
}) => MaterialApp(
  home: Scaffold(
    extendBody: true,
    body: const SizedBox.expand(),
    bottomNavigationBar: MobileDock(
      topInset: top,
      miniPlayerHeight: 72,
      miniPlayerChromeWidth: MiniPlayer.chromeWidth,
      selection: selection ? const SizedBox(key: _sel, height: 56) : null,
      miniPlayer: mini
          ? _Probe(key: _mini, height: 72, created: miniCreated ?? [])
          : null,
      bottomBar: bar
          ? _Probe(key: _bar, height: 56, created: barCreated ?? [])
          : null,
    ),
  ),
);

Rect _rect(WidgetTester tester, Key key) => tester.getRect(find.byKey(key));

void main() {
  group('width and gap rules', () {
    test('wide from 600 after the side insets', () {
      expect(dockIsWide(599, 0, 0), isFalse);
      expect(dockIsWide(600, 0, 0), isTrue);
      expect(dockIsWide(640, 47, 47), isFalse);
      expect(dockIsWide(873, 47, 48), isTrue);
    });

    test('bar width: as wide as the text room allows, 270 to 360', () {
      const chrome = 170.0;
      // A 600 wide row: 600 - 8 - 170 - 120.
      expect(dockBarWidth(600, chrome), 302);
      expect(dockBarWidth(300, chrome), dockBarMinWidth);
      expect(dockBarWidth(1000, chrome), dockBarMaxWidth);
    });

    test('the mini player chrome is padding, cover, gap, Play and Next', () {
      expect(MiniPlayer.chromeWidth, 8 + 56 + 12 + 48 + 40 + 6);
    });
  });

  group('one row from 600', () {
    for (final (width, side) in [
      (599.0, false),
      (600.0, false),
      (667.0, false),
      (873.0, false),
      (1199.0, false),
      (599.0, true),
      (640.0, true),
      (667.0, true),
      (873.0, true),
      (1199.0, true),
    ]) {
      final left = side ? 47.0 : 0.0;
      final right = side ? 48.0 : 0.0;
      final wide = width - left - right >= 600;
      for (final song in [true, false]) {
        testWidgets('$width wide, insets $left/$right, song $song: '
            '${wide ? 'one row' : 'stacked'}', (tester) async {
          _view(tester, size: Size(width, 393), left: left, right: right);
          await tester.pumpWidget(_host(mini: song));
          expect(tester.takeException(), isNull);
          final bar = _rect(tester, _bar);
          final inLeft = left + 16;
          final inRight = width - right - 16;
          if (!wide) {
            expect(bar.left, inLeft);
            expect(bar.right, inRight);
            expect(bar.height, 56);
            expect(393 - bar.bottom, 8);
            if (song) {
              final mini = _rect(tester, _mini);
              expect(mini.left, inLeft);
              expect(mini.right, inRight);
              expect(bar.top - mini.bottom, 8);
            }
          } else if (song) {
            final mini = _rect(tester, _mini);
            expect(mini.top, bar.top);
            expect(mini.height, 72);
            expect(bar.height, 72);
            expect(mini.left, inLeft);
            expect(bar.right, inRight);
            expect(bar.left - mini.right, 8);
            expect(bar.width, inInclusiveRange(270, 360));
            expect(393 - bar.bottom, 8);
          } else {
            expect(bar.size, const Size(360, KLayout.bottomBar));
            expect((bar.left + bar.right) / 2, (inLeft + inRight) / 2);
          }
        });
      }
    }

    testWidgets('below 600 the bar does not move when a song starts', (
      tester,
    ) async {
      _view(tester, size: const Size(599, 800));
      await tester.pumpWidget(_host(mini: false));
      final before = _rect(tester, _bar);
      await tester.pumpWidget(_host(mini: true));
      expect(_rect(tester, _bar), before);
    });

    testWidgets('a song without a bar and a bar without a song, wide', (
      tester,
    ) async {
      _view(tester, size: const Size(873, 393));
      await tester.pumpWidget(_host(mini: true, bar: false));
      expect(_rect(tester, _mini).left, 16);
      expect(_rect(tester, _mini).right, 873 - 16);
      expect(_rect(tester, _mini).height, 72);
      await tester.pumpWidget(_host(mini: false, bar: false));
      expect(tester.takeException(), isNull);
      expect(find.byKey(_mini), findsNothing);
      expect(find.byKey(_bar), findsNothing);
    });

    testWidgets('the blocks keep their state across the 600 threshold', (
      tester,
    ) async {
      final mini = <Object>[];
      final bar = <Object>[];
      _view(tester, size: const Size(599, 393));
      await tester.pumpWidget(
        _host(mini: true, miniCreated: mini, barCreated: bar),
      );
      final stacked = _rect(tester, _bar);
      expect(stacked.left, 16);
      tester.view.physicalSize = const Size(667, 393);
      await tester.pump();
      expect(_rect(tester, _bar).left, greaterThan(stacked.left));
      tester.view.physicalSize = const Size(599, 393);
      await tester.pump();
      expect(_rect(tester, _bar), stacked);
      expect(mini, hasLength(1));
      expect(bar, hasLength(1));
    });

    testWidgets('the panel sits 8 above the row, full width, and the cap '
        'counts the row as 72', (tester) async {
      _view(tester, size: const Size(873, 393), top: 24);
      await tester.pumpWidget(_host(mini: true, selection: true, top: 24));
      final panel = _rect(tester, _sel);
      final mini = _rect(tester, _mini);
      expect(mini.top - panel.bottom, 8);
      expect(panel.left, 16);
      expect(panel.right, 873 - 16);
      expect(393 - _rect(tester, _bar).bottom, 8);
    });
  });

  group('the text area of the real mini player', () {
    for (final (width, side) in [
      (600.0, false),
      (667.0, false),
      (873.0, false),
      (873.0, true),
    ]) {
      testWidgets('$width wide, side insets $side: title room >= 120', (
        tester,
      ) async {
        await pumpWithPlayer(
          tester,
          Scaffold(
            extendBody: true,
            body: const SizedBox.expand(),
            bottomNavigationBar: MobileDock(
              miniPlayerHeight: MiniPlayer.height,
              miniPlayerChromeWidth: MiniPlayer.chromeWidth,
              miniPlayer: MiniPlayer(onOpen: () {}, onOpenQueue: () {}),
              bottomBar: KBottomBar(
                selectedIndex: 0,
                onSelected: (_) {},
                items: [
                  for (var i = 0; i < 5; i++)
                    KBottomBarItem(
                      icon: KIcons.search,
                      selectedIcon: KIcons.search,
                      label: 'item $i',
                    ),
                ],
              ),
            ),
          ),
          size: Size(width, 393),
        );
        if (side) {
          final pad = const FakeViewPadding(left: 47, right: 48);
          tester.view.padding = pad;
          tester.view.viewPadding = pad;
          await tester.pump();
        }
        expect(find.text('T0'), findsOneWidget);
        final text = tester.getRect(
          find
              .ancestor(of: find.text('T0'), matching: find.byType(Column))
              .first,
        );
        expect(text.width, greaterThanOrEqualTo(120));
        final bar = tester.getRect(find.byType(KBottomBar));
        expect(bar.width, inInclusiveRange(270, 360));
        expect(tester.takeException(), isNull);
      });
    }
  });

  testWidgets('a window too short for every block cuts the top, not the bar', (
    tester,
  ) async {
    _view(tester, size: const Size(400, 200), bottom: 48);
    await tester.pumpWidget(_host(mini: true, selection: true));
    expect(tester.takeException(), isNull);
    final bar = _rect(tester, _bar);
    expect(bar.height, 56);
    expect(bar.bottom, 200 - 48);
    expect(bar.top, greaterThanOrEqualTo(0));
    final dock = tester.getRect(find.byType(MobileDock));
    expect(dock.top, greaterThanOrEqualTo(0));
    expect(dock.bottom, lessThanOrEqualTo(200));
  });
}
