import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

const _bar = ValueKey('bar');
const _page = ValueKey('page');
const _behind = ValueKey('behind');

/// The page's travel with a strip 16 above the bottom of a 400 x 800 screen.
const _travel = 800.0 - 16 - 48;

class _Host {
  final page = ValueNotifier<bool>(true);
  final strip = ValueNotifier<bool>(true);
  final phases = <KMorphPhase>[];

  /// The last phase at each `onClosing`.
  final closingAfter = <KMorphPhase>[];
  final behindFocus = FocusNode();
  var behindTaps = 0;

  /// Runs inside the next `onPhase`, once.
  VoidCallback? onNextPhase;
  late KMorphSheetState sheet;
}

/// A page with a bar to pull it by and a counter that must survive.
class _Page extends StatefulWidget {
  const _Page() : super(key: _page);

  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> {
  var count = 0;

  @override
  Widget build(BuildContext context) => Material(
    child: Column(
      children: [
        KPullArea(
          onStart: () => KPullScope.maybeOf(context)?.start() ?? KPullDrag.dead,
          child: const ColoredBox(
            key: _bar,
            color: Colors.black12,
            child: SizedBox(height: 56, width: double.infinity),
          ),
        ),
        const Hero(tag: 'hero', child: Text('cover')),
        TextButton(
          onPressed: () => setState(() => count++),
          child: Text('count $count'),
        ),
      ],
    ),
  );
}

Future<_Host> _pump(
  WidgetTester tester, {
  bool strip = true,
  bool reduceMotion = false,
  Widget? slot,
}) async {
  tester.view.physicalSize = const Size(400, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final host = _Host()..strip.value = strip;
  addTearDown(host.behindFocus.dispose);
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
        child: child!,
      ),
      home: ListenableBuilder(
        listenable: Listenable.merge([host.page, host.strip]),
        builder: (_, _) => KMorphSheet(
          behind: Scaffold(
            body: Column(
              children: [
                const Hero(tag: 'hero', child: Text('cover')),
                TextButton(
                  key: _behind,
                  focusNode: host.behindFocus,
                  onPressed: () => host.behindTaps++,
                  child: const Text('behind'),
                ),
                const Spacer(),
                slot ??
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: KMorphStrip(),
                    ),
              ],
            ),
          ),
          page: host.page.value ? const _Page() : null,
          strip: host.strip.value ? const Center(child: Text('strip')) : null,
          stripLabel: 'Web page',
          label: 'Open page',
          onClosing: () => host.closingAfter.add(host.phases.last),
          onPhase: (phase) {
            host.phases.add(phase);
            final hook = host.onNextPhase;
            host.onNextPhase = null;
            hook?.call();
          },
        ),
      ),
    ),
  );
  host.sheet = KMorphSheet.of(tester.element(find.byKey(_behind)));
  await tester.pumpAndSettle();
  expect(host.phases, [KMorphPhase.moving, KMorphPhase.full]);
  return host;
}

/// The page's frame: what is cut out of the screen.
Rect _frame(WidgetTester tester) => tester.getRect(
  find
      .ancestor(
        of: find.byKey(_page, skipOffstage: false),
        matching: find.byType(ClipRRect, skipOffstage: false),
      )
      .first,
);

/// Drags the bar down slowly and lets go.
Future<void> _pull(WidgetTester tester, double dy) async {
  await tester.timedDrag(
    find.byKey(_bar),
    Offset(0, dy),
    const Duration(seconds: 2),
  );
  await tester.pumpAndSettle();
}

Future<void> _minimize(WidgetTester tester, _Host host) async {
  host.sheet.minimize();
  await tester.pumpAndSettle();
  expect(host.phases.last, KMorphPhase.strip);
}

/// A square target that [at] moves along the bottom of the screen.
Widget _square(ValueNotifier<Alignment> at) => ValueListenableBuilder(
  valueListenable: at,
  builder: (_, alignment, _) => Padding(
    padding: const EdgeInsets.all(16),
    child: Align(
      alignment: alignment,
      child: const KMorphTarget(child: SizedBox.square(dimension: 56)),
    ),
  ),
);

BorderRadiusGeometry _corners(WidgetTester tester) => tester
    .widget<ClipRRect>(
      find
          .ancestor(
            of: find.byKey(_page, skipOffstage: false),
            matching: find.byType(ClipRRect, skipOffstage: false),
          )
          .first,
    )
    .borderRadius;

void main() {
  testWidgets('a square target gives its rectangle, round', (tester) async {
    final at = ValueNotifier(Alignment.centerRight);
    addTearDown(at.dispose);
    final host = await _pump(tester, slot: _square(at));

    await _minimize(tester, host);

    expect(_frame(tester), tester.getRect(find.byType(KMorphTarget)));
    expect(_frame(tester).size, const Size(56, 56));
    expect(_corners(tester), BorderRadius.circular(28));
  });

  testWidgets('a target moved while the page shrinks is still landed on', (
    tester,
  ) async {
    final at = ValueNotifier(Alignment.centerRight);
    addTearDown(at.dispose);
    final host = await _pump(tester, slot: _square(at));
    host.sheet.minimize();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    at.value = Alignment.centerLeft;
    await tester.pumpAndSettle();

    expect(host.phases.last, KMorphPhase.strip);
    final target = tester.getRect(find.byType(KMorphTarget));
    expect(target.left, 16);
    expect(_frame(tester), rectMoreOrLessEquals(target, epsilon: 1));
  });

  testWidgets('1: past a quarter or a fast flick shrinks, else it returns', (
    tester,
  ) async {
    final host = await _pump(tester);

    await _pull(tester, _travel * 0.24);
    expect(host.phases.last, KMorphPhase.full);
    expect(_frame(tester).top, 0);

    await _pull(tester, _travel * 0.26);
    expect(host.phases.last, KMorphPhase.strip);

    host.sheet.expand();
    await tester.pumpAndSettle();
    await tester.fling(find.byKey(_bar), const Offset(0, _travel * 0.1), 700);
    await tester.pumpAndSettle();
    expect(host.phases.last, KMorphPhase.strip);

    host.sheet.expand();
    await tester.pumpAndSettle();
    final finger = await tester.startGesture(
      tester.getCenter(find.byKey(_bar)),
    );
    var at = const Duration(seconds: 1);
    await finger.moveBy(const Offset(0, _travel * 0.4), timeStamp: at);
    at += const Duration(seconds: 1);
    for (var i = 0; i < 10; i++) {
      at += const Duration(milliseconds: 10);
      await finger.moveBy(const Offset(0, -7), timeStamp: at);
    }
    await finger.up(timeStamp: at);
    await tester.pumpAndSettle();
    expect(host.phases.last, KMorphPhase.full);

    // A cancelled finger goes to the nearer side.
    final cancelled = await tester.startGesture(
      tester.getCenter(find.byKey(_bar)),
    );
    await cancelled.moveBy(const Offset(0, _travel * 0.4));
    await cancelled.cancel();
    await tester.pumpAndSettle();
    expect(host.phases.last, KMorphPhase.strip);
  });

  testWidgets('2: without a strip a pull down closes', (tester) async {
    final host = await _pump(tester, strip: false);

    await _pull(tester, 800 * 0.3);

    expect(host.phases.last, KMorphPhase.closed);
    expect(find.byKey(_page), findsNothing);
  });

  testWidgets('close is done once the page is gone', (tester) async {
    final host = await _pump(tester);

    var done = false;
    host.sheet.close().then((_) => done = true);
    await tester.pump(const Duration(milliseconds: 16));
    expect(done, isFalse);
    await tester.pumpAndSettle();
    expect(done, isTrue);
    expect(host.phases.last, KMorphPhase.closed);

    // Dropped and given again, it opens again.
    host.page.value = false;
    await tester.pumpAndSettle();
    host.page.value = true;
    await tester.pumpAndSettle();
    expect(host.phases.last, KMorphPhase.full);
  });

  testWidgets('from the strip, onClosing comes before closed', (tester) async {
    final host = await _pump(tester);
    await _minimize(tester, host);

    await host.sheet.close();

    expect(host.closingAfter, [KMorphPhase.strip]);
    expect(host.phases.last, KMorphPhase.closed);
  });

  testWidgets('3: the page keeps its size and its state', (tester) async {
    final host = await _pump(tester);
    await tester.tap(find.text('count 0'));
    Size size() => tester
        .renderObject<RenderBox>(find.byKey(_page, skipOffstage: false))
        .size;

    final finger = await tester.startGesture(
      tester.getCenter(find.byKey(_bar)),
    );
    await finger.moveBy(const Offset(0, 100));
    await tester.pump();
    expect(size(), const Size(400, 800));
    await finger.up();
    await tester.pumpAndSettle();

    host.sheet.minimize();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    expect(_frame(tester).height, lessThan(800));
    expect(size(), const Size(400, 800));
    await tester.pumpAndSettle();
    expect(size(), const Size(400, 800));

    host.sheet.expand();
    await tester.pumpAndSettle();
    expect(find.text('count 1'), findsOneWidget);
  });

  testWidgets('4: full width under the finger, the strip rect at the end', (
    tester,
  ) async {
    final host = await _pump(tester);

    final finger = await tester.startGesture(
      tester.getCenter(find.byKey(_bar)),
    );
    await finger.moveBy(const Offset(0, 300));
    await tester.pump();
    expect(_frame(tester).left, 0);
    expect(_frame(tester).width, 400);
    expect(_frame(tester).top, moreOrLessEquals(300, epsilon: 0.5));
    await finger.up();
    await tester.pumpAndSettle();

    final strip = tester.getRect(find.byType(KMorphStrip));
    final frame = _frame(tester);
    expect(frame.left, moreOrLessEquals(strip.left, epsilon: 1));
    expect(frame.top, moreOrLessEquals(strip.top, epsilon: 1));
    expect(frame.right, moreOrLessEquals(strip.right, epsilon: 1));
    expect(frame.bottom, moreOrLessEquals(strip.bottom, epsilon: 1));
    expect(strip.top, moreOrLessEquals(_travel, epsilon: 1));
    expect(host.phases.last, KMorphPhase.strip);
  });

  testWidgets('5: caught in flight it goes on from where it is', (
    tester,
  ) async {
    final host = await _pump(tester);
    host.sheet.minimize();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final caught = _frame(tester);
    expect(caught.top, inExclusiveRange(0, _travel));

    final finger = await tester.startGesture(const Offset(200, 400));
    await tester.pump();
    expect(_frame(tester).top, moreOrLessEquals(caught.top, epsilon: 1));
    await finger.moveBy(const Offset(0, 30));
    await tester.pump();
    expect(_frame(tester).top, moreOrLessEquals(caught.top + 30, epsilon: 1));
    expect(_frame(tester).width, moreOrLessEquals(caught.width, epsilon: 1));
    await finger.up();
    await tester.pumpAndSettle();
  });

  testWidgets('6: the covered side is neither painted nor touched', (
    tester,
  ) async {
    final host = await _pump(tester);

    expect(find.byKey(_behind), findsNothing);
    host.behindFocus.requestFocus();
    await tester.pump();
    expect(host.behindFocus.hasFocus, isFalse);
    await tester.tapAt(const Offset(200, 24));
    await tester.pumpAndSettle();
    expect(host.behindTaps, 0);

    await _minimize(tester, host);
    expect(find.byKey(_page), findsNothing);
    expect(find.byKey(_page, skipOffstage: false), findsOneWidget);
    await tester.tap(find.byKey(_behind));
    expect(host.behindTaps, 1);
  });

  testWidgets('7: the strip opens by a pull, a tap and a screen reader', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final host = await _pump(tester);
    await _minimize(tester, host);
    double painted() => tester
        .widget<Opacity>(
          find.descendant(
            of: find.byType(KMorphStrip, skipOffstage: false),
            matching: find.byType(Opacity, skipOffstage: false),
          ),
        )
        .opacity;
    expect(painted(), 1);

    final finger = await tester.startGesture(
      tester.getCenter(find.byType(KMorphStrip)),
    );
    await finger.moveBy(const Offset(0, -100));
    await tester.pump();
    expect(painted(), 0);
    final first = _frame(tester).top;
    await finger.moveBy(const Offset(0, -200));
    await tester.pump();
    expect(_frame(tester).top, lessThan(first - 150));
    await finger.up();
    await tester.pumpAndSettle();
    expect(host.phases.last, KMorphPhase.full);

    await _minimize(tester, host);
    await tester.tap(find.byType(KMorphStrip));
    await tester.pumpAndSettle();
    expect(host.phases.last, KMorphPhase.full);

    await _minimize(tester, host);
    final node = find.semantics.byLabel(RegExp('Web page'));
    expect(node, isSemantics(isButton: true, hasTapAction: true));
    tester.semantics.performAction(node, SemanticsAction.tap);
    await tester.pumpAndSettle();
    expect(host.phases.last, KMorphPhase.full);
    semantics.dispose();
  });

  testWidgets('8: with reduced motion one frame is enough', (tester) async {
    final host = await _pump(tester, reduceMotion: true);
    host.phases.clear();

    host.sheet.minimize();
    await tester.pump();

    expect(host.phases, [KMorphPhase.moving, KMorphPhase.strip]);
    expect(_frame(tester).height, 48);
  });

  testWidgets('close() right after minimize() ends closed, reduced motion', (
    tester,
  ) async {
    final host = await _pump(tester, reduceMotion: true);

    host.sheet.minimize();
    final closed = host.sheet.close();
    await tester.pumpAndSettle();

    await closed;
    expect(host.phases.last, KMorphPhase.closed);
  });

  for (final from in ['the strip', 'a first open']) {
    testWidgets('close() from onPhase(moving), from $from, goes through', (
      tester,
    ) async {
      final host = await _pump(tester);
      if (from == 'the strip') {
        await _minimize(tester, host);
      } else {
        host.page.value = false;
        await tester.pumpAndSettle();
      }

      var done = false;
      host.onNextPhase = () => host.sheet.close().then((_) => done = true);
      from == 'the strip' ? host.sheet.expand() : host.page.value = true;
      await tester.pumpAndSettle();

      expect(done, isTrue);
      expect(host.phases.last, KMorphPhase.closed);
    });
  }

  for (final reduced in [false, true]) {
    testWidgets('a reopened page takes focus, reduced motion $reduced', (
      tester,
    ) async {
      final host = await _pump(tester, reduceMotion: reduced);
      await _minimize(tester, host);

      host.sheet.expand();
      await tester.pumpAndSettle();

      expect(FocusScope.of(tester.element(find.byKey(_page))).hasFocus, isTrue);
    });
  }

  testWidgets('close() while shrinking does not jump the frame', (
    tester,
  ) async {
    final host = await _pump(tester);
    host.sheet.minimize();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    final before = _frame(tester);
    expect(before.width, lessThan(400));

    host.sheet.close();
    await tester.pump();

    expect(_frame(tester).width, moreOrLessEquals(before.width, epsilon: 5));
    expect(_frame(tester).height, moreOrLessEquals(before.height, epsilon: 20));
    await tester.pumpAndSettle();
  });

  testWidgets('expanded after a close, caught, it does not jump', (
    tester,
  ) async {
    final host = await _pump(tester);
    await _minimize(tester, host);
    host.sheet.close();
    await tester.pumpAndSettle();
    host.sheet.expand();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    final before = _frame(tester);
    // It comes up full width, not in the shape it closed with.
    expect(before.width, 400);

    final finger = await tester.startGesture(const Offset(200, 780));
    await finger.moveBy(const Offset(0, 20));
    await tester.pump();

    expect(_frame(tester).width, moreOrLessEquals(before.width, epsilon: 5));
    await finger.up();
    await tester.pumpAndSettle();
  });

  testWidgets('a strip removed under the finger does not close the page', (
    tester,
  ) async {
    final host = await _pump(tester);
    await _minimize(tester, host);
    final finger = await tester.startGesture(
      tester.getCenter(find.byType(KMorphStrip)),
    );
    await finger.moveBy(const Offset(0, -60));
    await tester.pump();

    host.strip.value = false;
    await tester.pumpAndSettle();
    await finger.up();
    await tester.pumpAndSettle();

    expect(host.phases.last, KMorphPhase.strip);
  });

  testWidgets('a resize under a still finger moves the page at once', (
    tester,
  ) async {
    final host = await _pump(tester);
    final finger = await tester.startGesture(
      tester.getCenter(find.byKey(_bar)),
    );
    await finger.moveBy(const Offset(0, 300));
    await tester.pump();

    tester.view.physicalSize = const Size(800, 400);
    await tester.pump();
    await tester.pump();
    // The same share of the shorter way to the strip.
    final top = 300 * (400 - 64) / _travel;
    expect(_frame(tester).top, moreOrLessEquals(top, epsilon: 1));

    await finger.moveBy(const Offset(0, 10));
    await tester.pump();
    expect(_frame(tester).top, moreOrLessEquals(top + 10, epsilon: 1));
    await finger.up();
    await tester.pumpAndSettle();
    expect(host.phases.last, KMorphPhase.strip);
  });

  testWidgets('a strip removed while shrinking leaves the frame as it is', (
    tester,
  ) async {
    final host = await _pump(tester);
    host.sheet.minimize();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    final before = _frame(tester);

    host.strip.value = false;
    await tester.pump();
    expect(_frame(tester).width, moreOrLessEquals(before.width, epsilon: 5));
    expect(_frame(tester).height, moreOrLessEquals(before.height, epsilon: 5));
    // Nor later on the way: the empty slot must not become its destination.
    var last = _frame(tester).width;
    while (host.phases.last == KMorphPhase.moving) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(_frame(tester).width, moreOrLessEquals(last, epsilon: 20));
      last = _frame(tester).width;
    }
    await tester.pumpAndSettle();
    expect(host.phases.last, KMorphPhase.strip);

    // The page then comes back up at full width.
    host.sheet.expand();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(_frame(tester).width, 400);
    await tester.pumpAndSettle();
  });

  testWidgets('only the side on screen sends its hero to a pushed route', (
    tester,
  ) async {
    final host = await _pump(tester);
    final navigator = Navigator.of(tester.element(find.byKey(_page)));

    for (final minimized in [false, true]) {
      if (minimized) await _minimize(tester, host);
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => Hero(
            tag: 'hero',
            flightShuttleBuilder: (_, _, _, _, _) => const Text('flying'),
            child: const Text('pushed'),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('flying'), minimized ? findsOneWidget : findsNothing);
      await tester.pumpAndSettle();
      navigator.pop();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('caught during its first open it can still shrink to the strip', (
    tester,
  ) async {
    final host = await _pump(tester);
    host.page.value = false;
    await tester.pumpAndSettle();
    host.page.value = true;
    // One frame to build the page, one to start its spring.
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(_frame(tester).top, inExclusiveRange(0, _travel));

    final finger = await tester.startGesture(const Offset(200, 790));
    await finger.moveBy(const Offset(0, 800));
    await tester.pump();

    // The way down ends at the strip, not below the screen.
    expect(_frame(tester).top, moreOrLessEquals(_travel, epsilon: 1));
    await finger.up();
    await tester.pumpAndSettle();
    expect(host.phases.last, KMorphPhase.strip);
  });

  testWidgets('a screen reader hears the name of the open page', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _pump(tester);

    expect(
      find.semantics.byLabel('Open page'),
      isSemantics(namesRoute: true, scopesRoute: true),
    );
    semantics.dispose();
  });

  testWidgets('close() is done when the sheet is disposed midway', (
    tester,
  ) async {
    final host = await _pump(tester);
    var done = false;
    host.sheet.close().then((_) => done = true);
    await tester.pump(const Duration(milliseconds: 16));
    expect(done, isFalse);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();

    expect(done, isTrue);
  });

  testWidgets('a second minimize does not restart the shrink', (tester) async {
    final host = await _pump(tester);
    Future<double> topAfterShrinking({required bool again}) async {
      host.sheet.minimize();
      await tester.pump();
      for (var frame = 0; frame < 18; frame++) {
        if (frame == 12 && again) host.sheet.minimize();
        await tester.pump(const Duration(milliseconds: 16));
      }
      final top = _frame(tester).top;
      await tester.pumpAndSettle();
      host.sheet.expand();
      await tester.pumpAndSettle();
      return top;
    }

    final once = await topAfterShrinking(again: false);
    expect(await topAfterShrinking(again: true), once);
  });

  testWidgets('a tap on a moving page lets it go where it was going', (
    tester,
  ) async {
    final host = await _pump(tester);
    Future<void> tapMoving() async {
      await tester.pump(const Duration(milliseconds: 50));
      expect(host.phases.last, KMorphPhase.moving);
      await tester.tapAt(const Offset(200, 700));
      await tester.pumpAndSettle();
    }

    // The first open.
    host.page.value = false;
    await tester.pumpAndSettle();
    host.page.value = true;
    await tester.pump();
    await tapMoving();
    expect(host.phases.last, KMorphPhase.full);

    host.sheet.minimize();
    await tester.pump();
    await tapMoving();
    expect(host.phases.last, KMorphPhase.strip);

    host.sheet.expand();
    await tester.pump();
    await tapMoving();
    expect(host.phases.last, KMorphPhase.full);

    unawaited(host.sheet.close());
    await tester.pump();
    await tapMoving();
    expect(host.phases.last, KMorphPhase.closed);
  });

  testWidgets('without a strip a tap does not close an opening page', (
    tester,
  ) async {
    final host = await _pump(tester, strip: false);
    host.page.value = false;
    await tester.pumpAndSettle();
    host.page.value = true;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    await tester.tapAt(const Offset(200, 700));
    await tester.pumpAndSettle();

    expect(host.phases.last, KMorphPhase.full);
    expect(host.closingAfter, isEmpty);
  });
}
