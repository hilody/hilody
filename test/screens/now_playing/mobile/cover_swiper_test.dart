import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/cover_swiper.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

/// A 400 dp wide swiper, so the cover is 336 dp: 25 % is 84 dp.
Widget _swiper({
  required int entry,
  bool hasPrevious = true,
  bool hasNext = true,
  double? heightBudget,
  required List<String> events,
  bool still = false,
  bool muted = false,
  Widget? previousCover,
  Widget? nextCover,
  double? step,
}) => MaterialApp(
  theme: buildHilodyTheme(brightness: Brightness.light),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(disableAnimations: still),
    child: child!,
  ),
  home: TickerMode(
    enabled: !muted,
    child: Scaffold(
      body: CoverSwiper(
        entryId: entry,
        hasPrevious: hasPrevious,
        hasNext: hasNext,
        onPrevious: () => events.add('previous'),
        onNext: () => events.add('next'),
        heightBudget: heightBudget,
        previousCover: previousCover,
        nextCover: nextCover,
        step: step,
        child: NowPlayingCoverBox(
          heightBudget: heightBudget,
          builder: (context, side) => ColoredBox(
            key: const ValueKey('cover'),
            color: Colors.teal,
            child: Text('$entry'),
          ),
        ),
      ),
    ),
  ),
);

Future<void> _pumpApp(WidgetTester tester, Widget app) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(400, 800);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(app);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// A neighbour's cover, laid out like the current one.
Widget _neighbour(String name) => NowPlayingCoverBox(
  builder: (context, side) =>
      ColoredBox(key: ValueKey(name), color: Colors.pink),
);

/// Lets the slide finish, so the skip is sent.
Future<void> _finish(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 200));
}

double _left(WidgetTester tester, String key) =>
    tester.getTopLeft(find.byKey(ValueKey(key))).dx;

double _x(WidgetTester tester) =>
    tester.getTopLeft(find.byKey(const ValueKey('cover'))).dx;

void main() {
  const resting = 32.0; // (400 - 336) / 2

  testWidgets('a slow drag past 25 % changes to the next track', (
    tester,
  ) async {
    final events = <String>[];
    await _pumpApp(tester, _swiper(entry: 1, events: events));
    await tester.timedDrag(
      find.byKey(const ValueKey('cover')),
      const Offset(-90, 0),
      const Duration(seconds: 1),
    );
    await _finish(tester);
    expect(events, ['next']);
  });

  testWidgets('a cover made smaller by the height is measured as drawn', (
    tester,
  ) async {
    final events = <String>[];
    // 200 dp drawn, 336 allowed by the width: 25 % is 50 dp.
    await _pumpApp(
      tester,
      _swiper(entry: 1, heightBudget: 200, events: events),
    );
    expect(tester.getSize(find.byKey(const ValueKey('cover'))).width, 200);
    Future<void> drag(double dx) async {
      await tester.timedDrag(
        find.byKey(const ValueKey('cover')),
        Offset(dx, 0),
        const Duration(seconds: 1),
      );
      await _settle(tester);
    }

    await drag(-45);
    expect(events, isEmpty);
    await drag(-60);
    expect(events, ['next']);

    // With nowhere to go it follows at 30 %.
    await tester.pumpWidget(
      _swiper(entry: 1, hasNext: false, heightBudget: 200, events: events),
    );
    await _settle(tester);
    final g = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('cover'))),
    );
    await g.moveBy(const Offset(-180, 0));
    await tester.pump();
    expect(_x(tester), closeTo((400 - 200) / 2 - 54, 0.5));
    await g.up();
    await _settle(tester);
  });

  testWidgets('a slow drag short of 25 % springs back', (tester) async {
    final events = <String>[];
    await _pumpApp(tester, _swiper(entry: 1, events: events));
    await tester.timedDrag(
      find.byKey(const ValueKey('cover')),
      const Offset(80, 0),
      const Duration(seconds: 1),
    );
    await tester.pump();
    expect(events, isEmpty);
    await _settle(tester);
    expect(_x(tester), closeTo(resting, 0.5));
  });

  testWidgets('a fast fling changes track even over a short distance', (
    tester,
  ) async {
    final events = <String>[];
    await _pumpApp(tester, _swiper(entry: 1, events: events));
    // 40 dp in 40 ms: 1000 dp/s, well over the fling limit.
    final g = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('cover'))),
    );
    for (var i = 1; i <= 4; i++) {
      await g.moveBy(
        const Offset(10, 0),
        timeStamp: Duration(milliseconds: 10 * i),
      );
    }
    await g.up(timeStamp: const Duration(milliseconds: 40));
    await _finish(tester);
    expect(events, ['previous']);
  });

  testWidgets('the cover follows the finger', (tester) async {
    await _pumpApp(tester, _swiper(entry: 1, events: []));
    final g = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('cover'))),
    );
    await g.moveBy(const Offset(-50, 0));
    await tester.pump();
    expect(_x(tester), closeTo(resting - 50, 0.5));
    await g.cancel();
  });

  testWidgets('at the last entry it moves 30 % of the way and bounces back', (
    tester,
  ) async {
    final events = <String>[];
    await _pumpApp(tester, _swiper(entry: 6, hasNext: false, events: events));
    final g = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('cover'))),
    );
    await g.moveBy(const Offset(-200, 0));
    await tester.pump();
    expect(_x(tester), closeTo(resting - 0.3 * 200, 0.5));
    await g.up();
    await _settle(tester);
    expect(events, isEmpty);
    expect(_x(tester), closeTo(resting, 0.5));
  });

  testWidgets('at the first entry a right swipe is limited the same way', (
    tester,
  ) async {
    final events = <String>[];
    await _pumpApp(
      tester,
      _swiper(entry: 1, hasPrevious: false, events: events),
    );
    final g = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('cover'))),
    );
    await g.moveBy(const Offset(250, 0));
    await tester.pump();
    expect(_x(tester), closeTo(resting + 0.3 * 250, 0.5));
    await g.up();
    await _settle(tester);
    expect(events, isEmpty);
  });

  testWidgets('a vertical drag is left to the page', (tester) async {
    final events = <String>[];
    await _pumpApp(tester, _swiper(entry: 1, events: events));
    await tester.drag(
      find.byKey(const ValueKey('cover')),
      const Offset(0, 150),
    );
    await tester.pump();
    expect(events, isEmpty);
    expect(_x(tester), resting);
  });

  testWidgets('the neighbour comes one page behind, the slide finishes, then '
      'the track changes and the new cover stands where it stood', (
    tester,
  ) async {
    final events = <String>[];
    Widget app(int entry) => _swiper(
      entry: entry,
      events: events,
      previousCover: _neighbour('before'),
      nextCover: _neighbour('after'),
    );
    await _pumpApp(tester, app(1));
    // Built at rest, so its picture is ready, but not on screen.
    expect(
      find.byKey(const ValueKey('after'), skipOffstage: false),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('after')), findsNothing);

    final g = await tester.startGesture(
      tester.getCenter(find.byType(CoverSwiper)),
    );
    await g.moveBy(
      const Offset(-120, 0),
      timeStamp: const Duration(seconds: 1),
    );
    await tester.pump();
    expect(_left(tester, 'after'), closeTo(resting + 400 - 120, 0.5));
    expect(find.byKey(const ValueKey('before')), findsNothing);
    await g.up(timeStamp: const Duration(seconds: 2));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(events, isEmpty);
    await tester.pump(const Duration(milliseconds: 140));
    expect(events, ['next']);
    expect(_left(tester, 'after'), closeTo(resting, 0.5));

    await tester.pumpWidget(app(2));
    expect(_x(tester), resting);
    expect(find.byKey(const ValueKey('after')), findsNothing);
    await tester.pump(const Duration(milliseconds: 30));
    expect(_x(tester), resting);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('a pointer the system takes back changes nothing', (
    tester,
  ) async {
    final events = <String>[];
    await _pumpApp(tester, _swiper(entry: 1, events: events));
    final g = await tester.startGesture(
      tester.getCenter(find.byType(CoverSwiper)),
    );
    await g.moveBy(const Offset(-200, 0));
    await tester.pump();
    await g.cancel();
    await _settle(tester);
    expect(events, isEmpty);
    expect(_x(tester), closeTo(resting, 0.5));
  });

  testWidgets('a track change under the finger puts the cover back and the '
      'release changes nothing', (tester) async {
    final events = <String>[];
    await _pumpApp(tester, _swiper(entry: 1, events: events));
    final g = await tester.startGesture(
      tester.getCenter(find.byType(CoverSwiper)),
    );
    await g.moveBy(const Offset(-150, 0));
    await tester.pumpWidget(_swiper(entry: 2, events: events));
    expect(_x(tester), resting);
    await g.moveBy(const Offset(-50, 0));
    await tester.pump();
    expect(_x(tester), resting);
    await g.up();
    await _settle(tester);
    expect(events, isEmpty);
  });

  testWidgets('a track change during the finish sends no skip', (tester) async {
    final events = <String>[];
    await _pumpApp(tester, _swiper(entry: 1, events: events));
    await tester.drag(find.byType(CoverSwiper), const Offset(-120, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    await tester.pumpWidget(_swiper(entry: 2, events: events));
    await tester.pump(const Duration(seconds: 2));
    expect(events, isEmpty);
    expect(_x(tester), resting);
  });

  testWidgets('reduced motion cross fades in place', (tester) async {
    final events = <String>[];
    await _pumpApp(
      tester,
      _swiper(
        entry: 1,
        events: events,
        still: true,
        nextCover: _neighbour('after'),
      ),
    );
    final g = await tester.startGesture(
      tester.getCenter(find.byType(CoverSwiper)),
    );
    await g.moveBy(const Offset(-100, 0));
    await tester.pump();
    expect(_x(tester), resting);
    expect(_left(tester, 'after'), resting);
    double opacityOf(String key) => tester
        .widget<Opacity>(
          find
              .ancestor(
                of: find.byKey(ValueKey(key)),
                matching: find.byType(Opacity),
              )
              .first,
        )
        .opacity;
    expect(opacityOf('cover'), closeTo(0.75, 0.01));
    expect(opacityOf('after'), closeTo(0.25, 0.01));
    await g.up();
    await _finish(tester);
    expect(events, ['next']);
    await tester.pump(const Duration(seconds: 2));
    await _settle(tester);
  });

  testWidgets('a vertical pull that begins sideways is left alone', (
    tester,
  ) async {
    final events = <String>[];
    await _pumpApp(tester, _swiper(entry: 1, events: events));
    final g = await tester.startGesture(
      tester.getCenter(find.byType(CoverSwiper)),
    );
    await g.moveBy(const Offset(-6, 2));
    await g.moveBy(const Offset(-4, 120));
    await g.up();
    await _settle(tester);
    expect(events, isEmpty);
    expect(_x(tester), resting);
  });

  testWidgets('it comes back when the track never changes', (tester) async {
    final events = <String>[];
    await _pumpApp(tester, _swiper(entry: 1, events: events));
    await tester.timedDrag(
      find.byKey(const ValueKey('cover')),
      const Offset(-120, 0),
      const Duration(seconds: 1),
    );
    await tester.pump(const Duration(seconds: 2));
    await _settle(tester);
    expect(_x(tester), closeTo(resting, 0.5));
  });

  testWidgets('a second swipe while a skip is failing does not strand the '
      'cover', (tester) async {
    final events = <String>[];
    await _pumpApp(tester, _swiper(entry: 1, events: events));
    Future<void> swipe() =>
        tester.drag(find.byType(CoverSwiper), const Offset(-120, 0));
    await swipe();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));
    // Still sliding out, and the track never changes.
    await swipe();
    await tester.pump(const Duration(seconds: 2));
    await _settle(tester);
    expect(events, ['next', 'next']);
    expect(_x(tester), closeTo(resting, 0.5));
    await swipe();
    await _finish(tester);
    expect(events, ['next', 'next', 'next']);
    await tester.pump(const Duration(seconds: 2));
    await _settle(tester);
  });

  // A drag that began during a pending skip, still held when the skip ends.
  Future<TestGesture> heldDuringSkip(WidgetTester tester, double dx) async {
    final cover = find.byType(CoverSwiper);
    await tester.drag(cover, const Offset(-120, 0));
    await _finish(tester);
    final g = await tester.startGesture(tester.getCenter(cover));
    await g.moveBy(Offset(dx, 0));
    await tester.pump(const Duration(milliseconds: 60));
    return g;
  }

  testWidgets('a drag held while the new track arrives sends nothing', (
    tester,
  ) async {
    final events = <String>[];
    await _pumpApp(tester, _swiper(entry: 1, events: events));
    final g = await heldDuringSkip(tester, -40);
    await tester.pumpWidget(_swiper(entry: 2, events: events));
    await tester.pump(const Duration(milliseconds: 16));
    await g.up();
    await _settle(tester);
    expect(events, ['next']);
    expect(_x(tester), closeTo(resting, 0.5));
  });

  testWidgets('a drag held while a failed skip gives up sends nothing', (
    tester,
  ) async {
    final events = <String>[];
    await _pumpApp(tester, _swiper(entry: 1, events: events));
    final g = await heldDuringSkip(tester, 40);
    // The ignored drag does not stop the cover on its way out.
    await tester.pump(const Duration(milliseconds: 200));
    const away = resting - 400;
    expect(_x(tester), closeTo(away, 0.5));
    for (var i = 0; i < 100 && _x(tester) < away + 1; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(_x(tester), inExclusiveRange(away, -100));
    await g.up();
    await _settle(tester);
    expect(events, ['next']);
    expect(_x(tester), closeTo(resting, 0.5));
  });

  testWidgets('a touch during the finish sends the skip at once', (
    tester,
  ) async {
    final events = <String>[];
    await _pumpApp(tester, _swiper(entry: 1, events: events));
    await tester.drag(find.byType(CoverSwiper), const Offset(-120, 0));
    await tester.pump(const Duration(milliseconds: 30));
    expect(events, isEmpty);
    final g = await tester.startGesture(
      tester.getCenter(find.byType(CoverSwiper)),
    );
    expect(events, ['next']);
    await g.up();
    await tester.pumpWidget(_swiper(entry: 2, events: events));
    await _settle(tester);
    expect(events, ['next']);
  });

  testWidgets('the drag that hurried a skip lives on for the new track', (
    tester,
  ) async {
    final events = <String>[];
    await _pumpApp(tester, _swiper(entry: 1, events: events));
    await tester.drag(find.byType(CoverSwiper), const Offset(-120, 0));
    await tester.pump(const Duration(milliseconds: 60));
    final g = await tester.startGesture(
      tester.getCenter(find.byType(CoverSwiper)),
    );
    await g.moveBy(const Offset(-150, 0));
    await tester.pumpWidget(_swiper(entry: 2, events: events));
    expect(_x(tester), closeTo(resting - 150, 0.5));
    await g.up(timeStamp: const Duration(seconds: 2));
    await _finish(tester);
    expect(events, ['next', 'next']);
    await tester.pump(const Duration(seconds: 2));
    await _settle(tester);
  });

  for (final underSlide in [false, true]) {
    testWidgets('a change that lands late, under '
        '${underSlide ? 'the slide' : 'the drag'} of a third flick, loses '
        'no skip', (tester) async {
      final events = <String>[];
      var entry = 1;
      Future<void> land() =>
          tester.pumpWidget(_swiper(entry: ++entry, events: events));
      await _pumpApp(tester, _swiper(entry: entry, events: events));
      Future<TestGesture> flick() async {
        final g = await tester.startGesture(const Offset(350, 150));
        await g.moveBy(const Offset(-200, 0));
        return g;
      }

      await (await flick()).up();
      await _finish(tester);
      await (await flick()).up();
      // The first change; the second skip is still on its way.
      await land();
      final third = await flick();
      if (!underSlide) await land();
      await third.up();
      await tester.pump();
      if (underSlide) await land();
      await _finish(tester);
      expect(events, ['next', 'next', 'next']);
      await land();
      await _settle(tester);
      expect(_x(tester), closeTo(resting, 0.5));
    });
  }

  testWidgets('two skips that land as one change leave a third slide alone '
      'when the wait for the other ends', (tester) async {
    final events = <String>[];
    await _pumpApp(tester, _swiper(entry: 1, events: events));
    Future<void> flick() async {
      final g = await tester.startGesture(const Offset(350, 150));
      await g.moveBy(const Offset(-200, 0));
      await g.up();
    }

    await flick();
    await _finish(tester);
    await flick();
    await _finish(tester);
    await tester.pumpWidget(_swiper(entry: 2, events: events));
    // The wait ends 950 ms after the second skip, sent 200 ms ago.
    await tester.pump(const Duration(milliseconds: 700));
    await flick();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    final sliding = _x(tester);
    await tester.pump(const Duration(milliseconds: 40));
    expect(_x(tester), lessThan(sliding));
    await _finish(tester);
    expect(events, ['next', 'next', 'next']);
    await tester.pumpWidget(_swiper(entry: 3, events: events));
    await _settle(tester);
    expect(_x(tester), closeTo(resting, 0.5));
  });

  testWidgets('a fling against the side the cover is on changes nothing', (
    tester,
  ) async {
    final events = <String>[];
    await _pumpApp(tester, _swiper(entry: 1, events: events));
    final g = await tester.startGesture(
      tester.getCenter(find.byType(CoverSwiper)),
    );
    var at = const Duration(seconds: 1);
    await g.moveBy(const Offset(-200, 0), timeStamp: at);
    for (var i = 0; i < 4; i++) {
      at += const Duration(milliseconds: 16);
      await g.moveBy(const Offset(10, 0), timeStamp: at);
    }
    await g.up(timeStamp: at);
    await _settle(tester);
    expect(events, isEmpty);
    expect(_x(tester), closeTo(resting, 0.5));
  });

  testWidgets('a fling needs more than 160 dp a second', (tester) async {
    final events = <String>[];
    await _pumpApp(tester, _swiper(entry: 1, events: events));
    Future<void> fling(double speed) async {
      final g = await tester.startGesture(
        tester.getCenter(find.byType(CoverSwiper)),
      );
      // A first step past the touch slop, then even ones at [speed].
      var at = const Duration(milliseconds: 100);
      await g.moveBy(const Offset(-30, 0), timeStamp: at);
      for (var i = 0; i < 10; i++) {
        at += const Duration(milliseconds: 10);
        await g.moveBy(Offset(-speed / 100, 0), timeStamp: at);
      }
      await g.up(timeStamp: at);
      await _finish(tester);
      await tester.pump(const Duration(seconds: 2));
      await _settle(tester);
    }

    await fling(150);
    expect(events, isEmpty);
    await fling(200);
    expect(events, ['next']);
  });

  testWidgets('a page removed during the finish still sends the skip', (
    tester,
  ) async {
    final events = <String>[];
    await _pumpApp(tester, _swiper(entry: 1, events: events));
    await tester.drag(find.byType(CoverSwiper), const Offset(-120, 0));
    await tester.pump(const Duration(milliseconds: 48));
    await tester.pumpWidget(const SizedBox());
    expect(events, ['next']);
  });

  testWidgets('a skip does not wait for a frame of the slide', (tester) async {
    final events = <String>[];
    await _pumpApp(tester, _swiper(entry: 1, events: events));
    await tester.drag(find.byType(CoverSwiper), const Offset(-120, 0));
    await tester.pump(const Duration(milliseconds: 48));
    await tester.pumpWidget(_swiper(entry: 1, events: events, muted: true));
    await tester.pump(const Duration(milliseconds: 400));
    expect(events, ['next']);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('a cover caught on its way back does not jump', (tester) async {
    final events = <String>[];
    await _pumpApp(tester, _swiper(entry: 1, hasNext: false, events: events));
    final first = await tester.startGesture(
      tester.getCenter(find.byType(CoverSwiper)),
    );
    await first.moveBy(const Offset(-230, 0));
    await first.up();
    await tester.pump(const Duration(milliseconds: 16));
    final g = await tester.startGesture(
      tester.getCenter(find.byType(CoverSwiper)),
    );
    await g.moveBy(const Offset(-19, 0));
    await tester.pump();
    final caught = _x(tester);
    expect(caught, lessThan(resting - 30));
    await g.moveBy(const Offset(-10, 0));
    await tester.pump();
    expect(_x(tester), closeTo(caught - 3, 0.5));
    await g.up();
    await _settle(tester);
  });

  group('a step', () {
    // As for records: the pages stand 600 apart on a 400 wide page.
    Widget records(List<String> events, {bool hasNext = true}) => _swiper(
      entry: 1,
      events: events,
      step: 600,
      hasNext: hasNext,
      previousCover: _neighbour('before'),
      nextCover: _neighbour('after'),
    );

    testWidgets('puts the neighbour one step off, one to one with the finger', (
      tester,
    ) async {
      final events = <String>[];
      await _pumpApp(tester, records(events));
      final finger = await tester.startGesture(const Offset(350, 150));
      await finger.moveBy(const Offset(-40, 0));
      await finger.moveBy(const Offset(-100, 0));
      await tester.pump();
      final at = _x(tester);
      expect(at - resting, closeTo(-140, 0.01));
      expect(_left(tester, 'after'), closeTo(at + 600, 0.01));
      await finger.cancel();
      await _settle(tester);
    });

    testWidgets('changes the song past 25 % of the page', (tester) async {
      for (final (way, expected) in [
        (90.0, <String>[]),
        (110.0, ['next']),
      ]) {
        final events = <String>[];
        await _pumpApp(tester, records(events));
        await tester.timedDragFrom(
          const Offset(390, 150),
          Offset(-way, 0),
          const Duration(seconds: 3),
        );
        await _finish(tester);
        expect(events, expected, reason: '$way');
        await _settle(tester);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('a flick changes the song over a short way', (tester) async {
      final events = <String>[];
      await _pumpApp(tester, records(events));
      await tester.flingFrom(const Offset(300, 150), const Offset(-60, 0), 800);
      await _finish(tester);
      expect(events, ['next']);
      await _settle(tester);
    });

    testWidgets('resists with nowhere to go', (tester) async {
      final events = <String>[];
      await _pumpApp(tester, records(events, hasNext: false));
      final finger = await tester.startGesture(const Offset(350, 150));
      await finger.moveBy(const Offset(-40, 0));
      await finger.moveBy(const Offset(-100, 0));
      await tester.pump();
      expect(_x(tester) - resting, closeTo(-42, 0.01));
      await finger.up();
      await _settle(tester);
      expect(events, isEmpty);
    });
  });

  testWidgets('reduced motion sends the skip once, at the release', (
    tester,
  ) async {
    final events = <String>[];
    await _pumpApp(tester, _swiper(entry: 1, events: events, still: true));
    await tester.drag(find.byType(CoverSwiper), const Offset(-100, 0));
    await tester.pump();
    expect(events, ['next']);
    await _settle(tester);
    expect(events, ['next']);
  });

  testWidgets('a drag from the system gesture area leaves the cover', (
    tester,
  ) async {
    final events = <String>[];
    tester.view.systemGestureInsets = const FakeViewPadding(
      left: 40,
      right: 40,
    );
    await _pumpApp(tester, _swiper(entry: 1, events: events));
    final y = tester.getCenter(find.byType(CoverSwiper)).dy;
    Future<void> drag(double from, double dx) async {
      await tester.dragFrom(Offset(from, y), Offset(dx, 0));
      await _settle(tester);
    }

    await drag(380, -150);
    await drag(20, 150);
    expect(events, isEmpty);
    await drag(340, -150);
    expect(events, ['next']);
    // Three buttons: no inset, the edge swipes as before.
    tester.view.systemGestureInsets = FakeViewPadding.zero;
    await tester.pumpWidget(_swiper(entry: 2, events: events));
    await _settle(tester);
    await drag(380, -150);
    expect(events, ['next', 'next']);
  });
}
