import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'host.dart';

/// Key of the sub-page's content; its left edge is the page edge.
const pageKey = ValueKey('back-swipe-page');

/// A navigator with a plain home and a [KDetailPage] pushed over it, wrapped
/// like the mobile shell: the page box lies inside [bleed] (the cutout
/// strips), optionally under a [KBackSwipeHost].
class BackSwipeApp {
  BackSwipeApp({
    this.page = const SizedBox.expand(key: pageKey),
    this.bleed = EdgeInsets.zero,
    this.gestureInsets = EdgeInsets.zero,
    this.touchSlop,
    this.canSwipe,
    this.withHost = false,
    this.motionOff,
  });

  final Widget page;
  final EdgeInsets bleed;
  final EdgeInsets gestureInsets;
  final double? touchSlop;

  /// Given to a [KBackSwipeHost] around the navigator when [withHost].
  final bool Function()? canSwipe;
  final bool withHost;

  /// Animations off, toggled by the test.
  final ValueNotifier<bool>? motionOff;

  final navKey = GlobalKey<NavigatorState>();
  late final Route<void> route;
  var _pages = 0;

  NavigatorState get navigator => navKey.currentState!;
  bool get gestureOpen => navigator.userGestureInProgress;

  Widget get widget => MaterialApp(
    navigatorKey: navKey,
    theme: buildKanaruTheme(brightness: Brightness.light),
    builder: (context, child) => ListenableBuilder(
      listenable: motionOff ?? ValueNotifier(false),
      builder: (context, _) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          disableAnimations: motionOff?.value ?? false,
          systemGestureInsets: gestureInsets,
          gestureSettings: DeviceGestureSettings(touchSlop: touchSlop),
        ),
        child: KPageBleed(
          insets: bleed,
          child: _wrapHost(
            Padding(
              padding: EdgeInsets.only(left: bleed.left, right: bleed.right),
              child: child,
            ),
          ),
        ),
      ),
    ),
    home: const Scaffold(body: Center(child: Text('home'))),
  );

  Widget _wrapHost(Widget child) => withHost
      ? KBackSwipeHost(canSwipe: canSwipe ?? () => true, child: child)
      : child;

  /// Pumps the app and opens the page.
  Future<void> open(
    WidgetTester tester, {
    Size? window,
    bool settle = true,
  }) async {
    useWindow(tester, window ?? const Size(400, 800));
    await tester.pumpWidget(widget);
    await pushPage(tester, page, settle: settle);
    route = _last!;
  }

  Route<void>? _last;

  /// Pushes another [KDetailPage] and lets it settle.
  Future<void> pushPage(
    WidgetTester tester,
    Widget child, {
    bool settle = true,
  }) async {
    final route = KDetailPage(
      key: ValueKey('page-${_pages++}'),
      child: child,
    ).createRoute(navKey.currentContext!);
    _last = route;
    navigator.push(route);
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  /// Page edge, relative to where the page rests.
  double edge(WidgetTester tester) =>
      tester.getTopLeft(find.byKey(pageKey)).dx - bleed.left;
}

/// Moves a finger in [steps] equal moves, [ms] apart (timestamps included, so
/// the release has a velocity), and returns it still down.
class Finger {
  Finger._(this.tester, this.gesture, this.x, this.y);

  final WidgetTester tester;
  final TestGesture gesture;
  double x;
  final double y;
  var _clock = 0;

  static Future<Finger> down(
    WidgetTester tester,
    double x, {
    double y = 200,
    int pointer = 1,
    PointerDeviceKind kind = PointerDeviceKind.touch,
  }) async => Finger._(
    tester,
    await tester.startGesture(Offset(x, y), pointer: pointer, kind: kind),
    x,
    y,
  );

  Future<void> move(double dx, {int steps = 10, int ms = 100}) async {
    for (var i = 0; i < steps; i++) {
      _clock += ms;
      x += dx / steps;
      await gesture.moveTo(
        Offset(x, y),
        timeStamp: Duration(milliseconds: _clock),
      );
      await tester.pump(Duration(milliseconds: ms));
    }
  }

  Future<void> up() async {
    await gesture.up(timeStamp: Duration(milliseconds: _clock));
  }

  Future<void> cancel() =>
      gesture.cancel(timeStamp: Duration(milliseconds: _clock));
}

/// Slow (under one screen a second): the release decides by position.
Future<void> slowSwipe(WidgetTester tester, double from, double total) async {
  final f = await Finger.down(tester, from);
  await f.move(total);
  await f.up();
  await tester.pumpAndSettle();
}

/// Fast: the release decides by direction.
Future<void> flick(WidgetTester tester, double from, double total) async {
  final f = await Finger.down(tester, from);
  await f.move(total, steps: 4, ms: 16);
  await f.up();
  await tester.pumpAndSettle();
}
