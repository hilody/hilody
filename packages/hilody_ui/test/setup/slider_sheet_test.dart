import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/finders.dart';
import '../support/host.dart';
import '../support/scaled_host.dart';

const _sizes = [0, 100, 200, 300, 1000, 1500, 10000]; // uneven, KB

String _size(int kb) => kb == 0 ? 'Tắt' : '$kb KB';

KStopSliderSpec<int> _spec(List<int> commits, {int value = 200}) =>
    KStopSliderSpec<int>(
      stops: _sizes,
      value: value,
      liveLabel: _size,
      minLabel: 'Tắt',
      maxLabel: '10 MB',
      onCommitted: commits.add,
    );

Future<void> _open(
  WidgetTester tester,
  List<KSliderSpec> sliders, {
  GlobalKey? anchor,
  double textScale = 1,
  bool reduceMotion = false,
}) async {
  await tester.pumpWidget(
    scaledHost(
      Builder(
        builder: (context) => TextButton(
          key: anchor,
          onPressed: () => showSliderSheet(
            context,
            title: const Text('Bỏ qua tệp nhỏ hơn'),
            caption: const Text('Tệp nhỏ hơn mức này không được quét.'),
            sliders: sliders,
            anchor: anchor,
          ),
          child: const Text('open'),
        ),
      ),
      textScale: textScale,
      reduceMotion: reduceMotion,
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('shows title, caption, live label and both end labels', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    await _open(tester, [_spec([])]);
    expect(find.text('Bỏ qua tệp nhỏ hơn'), findsOneWidget);
    expect(find.text('Tệp nhỏ hơn mức này không được quét.'), findsOneWidget);
    expect(find.text('200 KB'), findsOneWidget);
    final title = tester.getRect(find.text('Bỏ qua tệp nhỏ hơn'));
    final caption = tester.getRect(
      find.text('Tệp nhỏ hơn mức này không được quét.'),
    );
    expect(caption.left, title.left);
    expect(caption.top - title.bottom, 8);
    expect(tester.getRect(find.text('200 KB')).top - caption.bottom, 8);
    expect(
      tester.widget<Text>(find.text('200 KB')).style?.fontFeatures,
      contains(const FontFeature.tabularFigures()),
    );
    expect(find.text('10 MB'), findsOneWidget);
    expect(bySliderValue('200 KB'), findsOneWidget);
    expect(tester.widget<Slider>(find.byType(Slider)).divisions, 6);
  });

  testWidgets('dragging updates the live label, commits only on release', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    final commits = <int>[];
    await _open(tester, [_spec(commits)]);
    final slider = find.byType(Slider);
    final gesture = await tester.startGesture(tester.getCenter(slider));
    await gesture.moveTo(tester.getTopRight(slider) - const Offset(30, -10));
    await tester.pump();
    expect(find.text('10000 KB'), findsOneWidget);
    expect(commits, isEmpty);
    await gesture.up();
    await tester.pump();
    expect(commits, [10000]);
  });

  testWidgets('uneven stops map by index; 0 shows the caller label', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    final commits = <int>[];
    await _open(tester, [_spec(commits, value: 0)]);
    expect(bySliderValue('Tắt'), findsOneWidget);
    await tester.tapAt(
      tester.getCenter(find.byType(Slider)),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    // The middle of a 7-stop slider is stop 3, not the numeric middle.
    expect(commits.last, 300);
  });

  testWidgets('arrow keys move one stop, are consumed, commit each step', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    final commits = <int>[];
    var leaked = false;
    await tester.pumpWidget(
      host(
        Focus(
          onKeyEvent: (_, event) {
            if (event is KeyDownEvent) leaked = true;
            return KeyEventResult.ignored;
          },
          child: _InlineBody(commits),
        ),
      ),
    );
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(commits, [300, 200]);
    expect(leaked, isFalse, reason: 'slider consumes the arrows');
  });

  testWidgets('Home and End jump to the ends and commit', (tester) async {
    useWindow(tester, const Size(400, 800));
    final commits = <int>[];
    await tester.pumpWidget(host(_InlineBody(commits)));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    expect(commits, [10000, 0]);
  });

  testWidgets('two sliders of different types in one sheet', (tester) async {
    useWindow(tester, const Size(400, 900));
    final seconds = <int>[];
    final percent = <double>[];
    await _open(tester, [
      KStopSliderSpec<int>(
        stops: const [0, 10, 30, 60],
        value: 30,
        liveLabel: (s) => s == 0 ? 'Không dùng' : '$s giây',
        minLabel: 'Không dùng',
        maxLabel: '60 giây',
        onCommitted: seconds.add,
      ),
      KStopSliderSpec<double>(
        stops: const [0.1, 0.5, 1.0],
        value: 0.5,
        liveLabel: (p) => p == 1 ? 'hết bài' : '${(p * 100).round()} %',
        minLabel: '10 %',
        maxLabel: 'hết bài',
        onCommitted: percent.add,
      ),
    ]);
    expect(find.byType(Slider), findsNWidgets(2));
    expect(bySliderValue('30 giây'), findsOneWidget);
    expect(bySliderValue('50 %'), findsOneWidget);
  });

  testWidgets('desktop: opens as a panel anchored under the row', (
    tester,
  ) async {
    useWindow(tester, const Size(1400, 900));
    final key = GlobalKey();
    await tester.pumpWidget(
      host(
        Builder(
          builder: (context) => Align(
            alignment: Alignment.topLeft,
            child: TextButton(
              key: key,
              onPressed: () => showSliderSheet(
                context,
                title: const Text('T'),
                sliders: [_spec([])],
                anchor: key,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(
      tester.getTopLeft(find.text('T')).dy,
      greaterThan(tester.getBottomLeft(find.text('open')).dy),
    );
  });

  testWidgets('desktop: anchorAlign end right-aligns the panel to the row', (
    tester,
  ) async {
    useWindow(tester, const Size(1400, 900));
    final key = GlobalKey();
    await tester.pumpWidget(
      host(
        Builder(
          builder: (context) => Align(
            alignment: Alignment.topCenter,
            child: SizedBox(
              width: 600,
              child: Align(
                alignment: Alignment.topRight,
                child: TextButton(
                  key: key,
                  onPressed: () => showSliderSheet(
                    context,
                    title: const Text('T'),
                    sliders: [_spec([])],
                    anchor: key,
                    anchorAlign: KAnchorAlign.end,
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final panel = tester.getRect(
      find
          .descendant(
            of: find.byType(CustomSingleChildLayout),
            matching: find.byType(Material),
          )
          .first,
    );
    expect(panel.right, closeTo(tester.getRect(find.byKey(key)).right, 1));
  });

  testWidgets('200 % text with long Vietnamese labels does not overflow', (
    tester,
  ) async {
    useWindow(tester, const Size(360, 800));
    await _open(tester, [
      KStopSliderSpec<int>(
        stops: const [0, 1],
        value: 1,
        liveLabel: (_) => 'Một khoảng thời gian rất dài để quan sát',
        minLabel: 'Không bao giờ bỏ qua tệp nào cả',
        maxLabel: 'Ba phút trở lên thì mới bỏ qua',
        onCommitted: (_) {},
      ),
    ], textScale: 2);
    expect(
      MediaQuery.textScalerOf(tester.element(find.byType(Slider))).scale(14),
      28,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('animations off: still opens and works', (tester) async {
    useWindow(tester, const Size(400, 800));
    await _open(tester, [_spec([])], reduceMotion: true);
    expect(
      MediaQuery.disableAnimationsOf(tester.element(find.byType(Slider))),
      isTrue,
    );
  });

  testWidgets('keyboard focus on the slider shows the ring', (tester) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(host(_InlineBody(<int>[])));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(tester.widget<KFocusRing>(find.byType(KFocusRing)).visible, isTrue);
  });

  testWidgets('Tab between two sliders shows one ring at a time', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    await _open(tester, [_spec([]), _spec([], value: 100)]);
    int visibleRings() => tester
        .widgetList<KFocusRing>(find.byType(KFocusRing))
        .where((r) => r.visible)
        .length;
    // The first slider has focus (autofocus); a key puts rings on.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(visibleRings(), 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(visibleRings(), 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(visibleRings(), lessThanOrEqualTo(1));
  });

  testWidgets('desktop panel: Tab between two sliders shows one ring', (
    tester,
  ) async {
    useWindow(tester, const Size(1400, 900));
    final key = GlobalKey();
    await tester.pumpWidget(
      host(
        Builder(
          builder: (context) => Align(
            alignment: Alignment.topLeft,
            child: SetupRowFrame(
              key: key,
              title: const Text('row'),
              onTap: () => showSliderSheet(
                context,
                title: const Text('T'),
                sliders: [_spec([]), _spec([], value: 100)],
                anchor: key,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    int visibleRings() => tester
        .widgetList<KFocusRing>(find.byType(KFocusRing))
        .where((r) => r.visible)
        .length;
    expect(find.text('T'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(visibleRings(), 1, reason: 'slider 1 only, not the opening row');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(visibleRings(), 1);
  });

  testWidgets('Esc in the middle of a drag keeps the last shown stop', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    final commits = <int>[];
    await _open(tester, [_spec(commits)]);
    final slider = find.byType(Slider);
    final gesture = await tester.startGesture(tester.getCenter(slider));
    await gesture.moveTo(tester.getTopRight(slider) - const Offset(30, -10));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.text('Bỏ qua tệp nhỏ hơn'), findsNothing);
    expect(commits, [10000]);
  });

  testWidgets('a click on the second slider moves focus and the ring to it, '
      'and a mouse open shows no ring', (tester) async {
    useWindow(tester, const Size(400, 800));
    final first = <int>[];
    final second = <int>[];
    await _open(tester, [_spec(first), _spec(second, value: 100)]);
    int visibleRings() => tester
        .widgetList<KFocusRing>(find.byType(KFocusRing))
        .where((r) => r.visible)
        .length;
    // Opened without a key: no ring yet, whatever the highlight mode.
    await tester.sendKeyEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(visibleRings(), 0);

    await tester.tapAt(
      tester.getCenter(find.byType(Slider).last),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    expect(visibleRings(), 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(first, isEmpty, reason: 'the first slider no longer has the keys');
    expect(second, isNotEmpty);
    expect(visibleRings(), 1);
  });

  testWidgets('a high-resolution wheel steps once per notch, not per event', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    final commits = <int>[];
    await _open(tester, [_spec(commits)]);
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(
      pointer.hover(tester.getCenter(find.byType(Slider))),
    );
    for (var i = 0; i < 10; i++) {
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, -5)));
    }
    await tester.pump();
    // 10 events of 5 px: 50 px, one step.
    expect(commits, [300]);
  });

  testWidgets('a fine wheel keeps its leftover: no drift between steps', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    final commits = <int>[];
    await _open(tester, [_spec(commits)]);
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(
      pointer.hover(tester.getCenter(find.byType(Slider))),
    );
    // 4 x 30 px = 120 px: three steps of 40 px, none lost to a reset.
    for (var i = 0; i < 4; i++) {
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, -30)));
    }
    await tester.pump();
    expect(commits, [300, 1000, 1500]);
  });

  testWidgets('a two-finger swipe steps like the wheel: content up lowers', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    final commits = <int>[];
    await _open(tester, [_spec(commits)]);
    final pointer = TestPointer(2, PointerDeviceKind.trackpad);
    final at = tester.getCenter(find.byType(Slider));
    await tester.sendEventToBinding(pointer.panZoomStart(at));
    // Fingers move up (negative dy): the content scrolls down, as a wheel
    // turned down: the value goes down.
    await tester.sendEventToBinding(
      pointer.panZoomUpdate(at, pan: const Offset(0, -60)),
    );
    await tester.sendEventToBinding(pointer.panZoomEnd());
    await tester.pump();
    expect(commits, [100]);
  });

  group('sheet keys and wheel', () {
    testWidgets('the wheel moves one stop per notch, up raises, and commits', (
      tester,
    ) async {
      useWindow(tester, const Size(400, 800));
      final commits = <int>[];
      await _open(tester, [_spec(commits)]);
      final centre = tester.getCenter(find.byType(Slider));
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(pointer.hover(centre));
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, -120)));
      await tester.pump();
      expect(find.text('300 KB'), findsOneWidget);
      // A big delta is still one notch.
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 480)));
      await tester.pump();
      expect(find.text('200 KB'), findsOneWidget);
      expect(commits, [300, 200]);
    });

    testWidgets('Enter keeps the value and closes', (tester) async {
      useWindow(tester, const Size(400, 800));
      final commits = <int>[];
      await _open(tester, [_spec(commits)]);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('Bỏ qua tệp nhỏ hơn'), findsNothing);
      expect(commits, [300]);
    });

    testWidgets('Esc closes the desktop popover keeping committed values', (
      tester,
    ) async {
      useWindow(tester, const Size(1300, 800));
      final first = <int>[];
      final second = <int>[];
      await _open(tester, [
        _spec(first),
        _spec(second, value: 100),
      ], anchor: GlobalKey());
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(first, [300, 1000]);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Bỏ qua tệp nhỏ hơn'), findsNothing);
      expect(first, [300, 1000]);
      // The second slider never moved: nothing to save.
      expect(second, isEmpty);
    });

    testWidgets('Esc on an unchanged slider closes without a save', (
      tester,
    ) async {
      useWindow(tester, const Size(400, 800));
      final commits = <int>[];
      await _open(tester, [_spec(commits)]);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Bỏ qua tệp nhỏ hơn'), findsNothing);
      expect(commits, isEmpty);
    });

    testWidgets('a mouse click hides the ring, a key brings it back', (
      tester,
    ) async {
      useWindow(tester, const Size(400, 800));
      await tester.pumpWidget(host(_InlineBody(<int>[])));
      await tester.pump();
      final ring = find.byType(KFocusRing);
      // A key puts the focus manager in keyboard (traditional) mode, as on
      // Linux where it starts there; the ring shows.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(tester.widget<KFocusRing>(ring).visible, isTrue);
      await tester.tapAt(
        tester.getCenter(find.byType(Slider)),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      expect(tester.widget<KFocusRing>(ring).visible, isFalse);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(tester.widget<KFocusRing>(ring).visible, isTrue);
    });
  });
}

/// A slider body without a route, for key tests.
class _InlineBody extends StatelessWidget {
  const _InlineBody(this.commits);

  final List<int> commits;

  @override
  Widget build(BuildContext context) => _spec(commits).build(autofocus: true);
}
