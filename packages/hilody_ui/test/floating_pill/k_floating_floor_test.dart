import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:hilody_ui/src/widgets/floating_pill/k_floating_pill_face.dart';
import 'package:material_ui/material_ui.dart';

const _size = Size(400, 800);

/// A scope over the whole app, a floating pill over the pages.
class _Rig {
  final hidden = ValueNotifier(false);
  final pill = KFloatingPillController();
  final navigator = GlobalKey<NavigatorState>();
  final messenger = GlobalKey<ScaffoldMessengerState>();
  late KFloatingFloorController scope;

  double? get floor => scope.floor.value;
}

Future<_Rig> _pump(
  WidgetTester tester,
  Widget home, {
  double keyboard = 0,
  double pillAt = 700,
}) async {
  final rig = _Rig();
  tester.view
    ..physicalSize = _size
    ..devicePixelRatio = 1
    ..viewInsets = FakeViewPadding(bottom: keyboard);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      navigatorKey: rig.navigator,
      scaffoldMessengerKey: rig.messenger,
      builder: (context, child) => KFloatingFloorScope(
        child: Builder(
          builder: (context) {
            rig.scope = KFloatingFloorScope.of(context);
            return Stack(
              children: [
                child!,
                Positioned.fill(
                  child: ValueListenableBuilder(
                    valueListenable: rig.hidden,
                    builder: (context, hidden, _) => KFloatingPill(
                      cover: const ColoredBox(color: Color(0xFF00FF00)),
                      actions: const [],
                      side: KPillSide.right,
                      // A top in px as a share of the 8 to 736 the pill may stand in.
                      height: (pillAt - 8) / 728,
                      hideAfter: null,
                      hiddenOpacity: 0.6,
                      hidden: hidden,
                      controller: rig.pill,
                      floor: rig.scope.floor,
                      onPlaced: (_, _) {},
                      onCoverTap: () {},
                      onCoverHold: () {},
                      semanticLabel: 'Player',
                      coverLabel: 'Open',
                      coverHoldLabel: 'Change style',
                      tuckedLabel: 'Show',
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
      home: home,
    ),
  );
  await tester.pumpAndSettle();
  return rig;
}

/// A page with a bar of [bar] height at its bottom.
Widget _page(ValueListenable<double> bar) => Scaffold(
  body: Align(
    alignment: Alignment.bottomCenter,
    child: ValueListenableBuilder(
      valueListenable: bar,
      builder: (context, height, _) => KFloatingFloor(
        child: SizedBox(height: height, width: double.infinity),
      ),
    ),
  ),
);

Route<void> _seeThrough() => PageRouteBuilder<void>(
  opaque: false,
  pageBuilder: (_, _, _) => const SizedBox(),
);

class _Kept extends StatefulWidget {
  const _Kept({required this.child});
  final Widget child;
  @override
  State<_Kept> createState() => _KeptState();
}

class _KeptState extends State<_Kept> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

double _pillBottom(WidgetTester tester) =>
    tester.getRect(find.byType(KPillFace)).bottom;

void main() {
  testWidgets('the pill stands above the floor and returns when it sinks', (
    tester,
  ) async {
    final bar = ValueNotifier(0.0);
    final rig = await _pump(tester, _page(bar));
    expect(rig.floor, isNull);
    expect(_pillBottom(tester), closeTo(756, 0.5));
    bar.value = 200;
    await tester.pumpAndSettle();
    expect(rig.floor, 600);
    expect(_pillBottom(tester), closeTo(592, 0.5));
    bar.value = 0;
    await tester.pumpAndSettle();
    expect(rig.floor, isNull);
    expect(_pillBottom(tester), closeTo(756, 0.5));
  });

  testWidgets('the highest floor wins and a removed one stops counting', (
    tester,
  ) async {
    final tall = ValueNotifier(true);
    final rig = await _pump(
      tester,
      Scaffold(
        body: ValueListenableBuilder(
          valueListenable: tall,
          builder: (context, show, _) => Stack(
            children: [
              const Positioned(
                bottom: 0,
                height: 80,
                width: 400,
                child: KFloatingFloor(child: SizedBox.expand()),
              ),
              if (show)
                const Positioned(
                  bottom: 100,
                  height: 80,
                  width: 400,
                  child: KFloatingFloor(above: 14, child: SizedBox.expand()),
                ),
            ],
          ),
        ),
      ),
    );
    expect(rig.floor, 606);
    tall.value = false;
    await tester.pumpAndSettle();
    expect(rig.floor, 720);
  });

  testWidgets('a child moved without being laid out again is measured again', (
    tester,
  ) async {
    final below = ValueNotifier(0.0);
    final rig = await _pump(
      tester,
      Scaffold(
        body: Column(
          children: [
            const Spacer(),
            const KFloatingFloor(child: SizedBox(height: 50, width: 400)),
            ValueListenableBuilder(
              valueListenable: below,
              builder: (_, height, _) => SizedBox(height: height),
            ),
          ],
        ),
      ),
    );
    expect(rig.floor, 750);
    below.value = 100;
    await tester.pumpAndSettle();
    expect(rig.floor, 650);
  });

  testWidgets(
    'a page sliding up reports where it will stand, not where it is',
    (tester) async {
      final rig = await _pump(tester, const Scaffold());
      rig.navigator.currentState!.push(
        PageRouteBuilder<void>(
          transitionDuration: const Duration(milliseconds: 300),
          pageBuilder: (_, _, _) => _page(ValueNotifier(120)),
          transitionsBuilder: (_, animation, _, child) => SlideTransition(
            position: Tween(
              begin: const Offset(0, 1),
              end: Offset.zero,
            ).animate(animation),
            child: child,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump();
      expect(rig.floor, 680);
      await tester.pumpAndSettle();
      expect(rig.floor, 680);
    },
  );

  testWidgets('a page in a navigator of its own is placed in the scope', (
    tester,
  ) async {
    final rig = await _pump(
      tester,
      Column(
        children: [
          Expanded(
            child: Navigator(
              onGenerateRoute: (_) => MaterialPageRoute<void>(
                builder: (_) => _page(ValueNotifier(60)),
              ),
            ),
          ),
          const SizedBox(height: 100),
        ],
      ),
    );
    expect(rig.floor, 640);
  });

  testWidgets('a floor counts only while its route is on top', (tester) async {
    final rig = await _pump(tester, _page(ValueNotifier(120)));
    expect(rig.floor, 680);
    // Not opaque: the page below keeps its tickers.
    rig.navigator.currentState!.push(_seeThrough());
    await tester.pumpAndSettle();
    expect(rig.floor, isNull);
    rig.navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(rig.floor, 680);
  });

  testWidgets('a floor in a nested navigator does not count under a route '
      'over it, and its page is not built again', (tester) async {
    var builds = 0;
    final rig = await _pump(
      tester,
      Navigator(
        onGenerateRoute: (_) => MaterialPageRoute<void>(
          builder: (_) => Builder(
            builder: (_) {
              builds++;
              return _page(ValueNotifier(60));
            },
          ),
        ),
      ),
    );
    expect(rig.floor, 740);
    final before = builds;
    for (final route in [
      _seeThrough(),
      MaterialPageRoute<void>(builder: (_) => const Scaffold()),
    ]) {
      rig.navigator.currentState!.push(route);
      await tester.pumpAndSettle();
      expect(rig.floor, isNull);
      rig.navigator.currentState!.pop();
      await tester.pumpAndSettle();
      expect(rig.floor, 740);
    }
    expect(builds, before);
    expect(tester.binding.hasScheduledFrame, false);
  });

  testWidgets('a floor on a kept page that is swiped away does not count', (
    tester,
  ) async {
    final pages = PageController();
    addTearDown(pages.dispose);
    final rig = await _pump(
      tester,
      Navigator(
        onGenerateRoute: (_) => MaterialPageRoute<void>(
          builder: (_) => PageView(
            controller: pages,
            children: [
              _Kept(child: _page(ValueNotifier(60))),
              const SizedBox(),
            ],
          ),
        ),
      ),
    );
    expect(rig.floor, 740);
    pages.jumpToPage(1);
    await tester.pumpAndSettle();
    expect(rig.floor, isNull);
    pages.jumpToPage(0);
    await tester.pumpAndSettle();
    expect(rig.floor, 740);
    expect(tester.binding.hasScheduledFrame, false);
  });

  testWidgets('a floor with its tickers off does not count', (tester) async {
    final on = ValueNotifier(true);
    final rig = await _pump(
      tester,
      ValueListenableBuilder(
        valueListenable: on,
        builder: (_, enabled, _) =>
            TickerMode(enabled: enabled, child: _page(ValueNotifier(120))),
      ),
    );
    on.value = false;
    await tester.pumpAndSettle();
    expect(rig.floor, isNull);
    on.value = true;
    await tester.pumpAndSettle();
    expect(rig.floor, 680);
  });

  testWidgets('hidden, the pill keeps the last floor it saw', (tester) async {
    final bar = ValueNotifier(200.0);
    final rig = await _pump(tester, _page(bar));
    rig.hidden.value = true;
    await tester.pump();
    bar.value = 0;
    await tester.pumpAndSettle();
    expect(rig.floor, isNull);
    expect(_pillBottom(tester), closeTo(592, 0.5));
    rig.hidden.value = false;
    await tester.pumpAndSettle();
    expect(_pillBottom(tester), closeTo(756, 0.5));
  });

  testWidgets('hidden, it follows a floor, and takes "none" only when woken', (
    tester,
  ) async {
    final bar = ValueNotifier(200.0);
    final rig = await _pump(tester, _page(bar));
    rig.hidden.value = true;
    await tester.pump();
    bar.value = 100;
    await tester.pumpAndSettle();
    expect(_pillBottom(tester), closeTo(692, 0.5));
    bar.value = 0;
    await tester.pumpAndSettle();
    expect(_pillBottom(tester), closeTo(692, 0.5));
    rig.pill.wake(animate: false);
    await tester.pump();
    expect(_pillBottom(tester), closeTo(756, 0.5));
  });

  testWidgets('with the keyboard up the pill stands above it', (tester) async {
    await _pump(tester, const Scaffold(), keyboard: 300);
    expect(_pillBottom(tester), closeTo(492, 0.5));
    await _pump(tester, _page(ValueNotifier(60)), keyboard: 300);
    expect(_pillBottom(tester), closeTo(432, 0.5));
  });

  testWidgets('with no room left the pill holds the top', (tester) async {
    await _pump(tester, _page(ValueNotifier(780)));
    expect(_pillBottom(tester), closeTo(64, 0.5));
    expect(tester.takeException(), isNull);
  });

  testWidgets('covers are counted in and out', (tester) async {
    final rig = await _pump(tester, const Scaffold());
    final first = rig.scope.cover();
    final second = rig.scope.cover();
    await tester.pump();
    expect(rig.scope.covered.value, true);
    first();
    first();
    await tester.pump();
    expect(rig.scope.covered.value, true);
    second();
    await tester.pump();
    expect(rig.scope.covered.value, false);
  });

  testWidgets('the pill stays clear of every kind of snack bar', (
    tester,
  ) async {
    final rig = await _pump(tester, const Scaffold());
    Future<void> check() async {
      await tester.pumpAndSettle();
      final bar = tester.getRect(
        find
            .descendant(
              of: find.byType(SnackBar),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(rig.floor, closeTo(bar.top, 0.5));
      expect(_pillBottom(tester), closeTo(bar.top - 8, 0.5));
      rig.messenger.currentState!.removeCurrentSnackBar();
      await tester.pumpAndSettle();
      expect(rig.floor, isNull);
    }

    final messenger = rig.messenger.currentState;
    showAppSnackBarOn(
      messenger,
      'Removed',
      actionLabel: 'Undo',
      onAction: () {},
    );
    await check();
    showAppSnackBarOn(messenger, 'Kept', persistent: true);
    await check();
    showCountdownSnackBar(
      tester.element(find.byType(Scaffold)),
      sentence: (_) => 'Wait',
      remaining: const Duration(seconds: 30),
      actionLabel: 'Retry',
      onAction: () {},
    );
    await check();
  });

  testWidgets('a floor moved to another scope leaves the first', (
    tester,
  ) async {
    final key = GlobalKey();
    final scopes = <KFloatingFloorController>[];
    Widget app({required bool inFirst}) {
      final floor = KFloatingFloor(
        key: key,
        child: const SizedBox(height: 10, width: 10),
      );
      Widget scope(int index) => Expanded(
        child: KFloatingFloorScope(
          child: Builder(
            builder: (context) {
              scopes.add(KFloatingFloorScope.of(context));
              return (index == 0) == inFirst
                  ? Center(child: floor)
                  : const SizedBox();
            },
          ),
        ),
      );
      return Directionality(
        textDirection: TextDirection.ltr,
        child: Column(children: [scope(0), scope(1)]),
      );
    }

    await tester.pumpWidget(app(inFirst: true));
    await tester.pumpAndSettle();
    final first = scopes[0];
    final second = scopes[1];
    expect(first.floor.value, isNotNull);
    await tester.pumpWidget(app(inFirst: false));
    await tester.pumpAndSettle();
    expect(first.floor.value, isNull);
    expect(second.floor.value, isNotNull);
  });

  testWidgets('without a scope a floor is only its child', (tester) async {
    await tester.pumpWidget(
      const Center(child: KFloatingFloor(child: SizedBox(height: 10))),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
