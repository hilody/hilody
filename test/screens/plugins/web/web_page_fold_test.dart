import 'package:flutter_inappwebview_platform_interface/flutter_inappwebview_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/platform/ui/platform_web_view.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/icon_button_finders.dart';
import 'web_page_support.dart';

const _bottom = 24.0;
const _hostLine = 'Show the toolbar, music.example.com';

double _barHeight(WidgetTester tester) =>
    tester.getRect(find.byType(AppBar)).height;

Rect _page(WidgetTester tester) => tester.getRect(find.byType(PlatformWebView));

/// A finger on the middle of the page, moved by each of [moves] in turn.
Future<void> _swipe(WebRig rig, List<Offset> moves) async {
  final finger = await rig.tester.startGesture(const Offset(180, 400));
  for (final move in moves) {
    await finger.moveBy(move);
  }
  await finger.up();
  await rig.settle();
}

Future<void> _fold(WebRig rig) => _swipe(rig, const [Offset(0, -7)]);

void main() {
  Future<WebRig> open(WidgetTester tester, {bool canMinimise = false}) async {
    final rig = WebRig(tester);
    await rig.open(bottomInset: _bottom, canMinimise: canMinimise);
    await rig.commit(homeUrl);
    return rig;
  }

  testWidgets('the finger up folds the bars, down brings them back', (
    tester,
  ) async {
    final rig = await open(tester);

    await _swipe(rig, const [Offset(0, -5)]);
    expect(_barHeight(tester), 56);
    await _swipe(rig, const [Offset(20, -7)]);
    expect(_barHeight(tester), 56, reason: 'mostly sideways');

    await _fold(rig);
    expect(_barHeight(tester), 28);
    await _swipe(rig, const [Offset(0, 5)]);
    expect(_barHeight(tester), 28);
    await _swipe(rig, const [Offset(0, 7)]);
    expect(_barHeight(tester), 56);
    expect(rig.view.touches, 5, reason: 'the page still gets every touch');
  });

  testWidgets('a finger that turns round is counted from the turn', (
    tester,
  ) async {
    final rig = await open(tester);
    await _fold(rig);

    await _swipe(rig, const [Offset(0, -5), Offset(0, 7)]);

    expect(_barHeight(tester), 56);
  });

  testWidgets('two fingers zoom and fold nothing', (tester) async {
    final rig = await open(tester);

    final one = await tester.startGesture(const Offset(180, 400));
    final two = await tester.startGesture(const Offset(180, 500), pointer: 9);
    await one.moveBy(const Offset(0, -40));
    await two.moveBy(const Offset(0, -40));
    await two.up();
    await one.moveBy(const Offset(0, -40));
    await one.up();
    await rig.settle();

    expect(_barHeight(tester), 56);
  });

  testWidgets('the page is moved, never resized, and stays the same view', (
    tester,
  ) async {
    final rig = await open(tester);
    final full = _page(tester);
    expect(full.top, 56);

    final finger = await tester.startGesture(const Offset(180, 400));
    await finger.moveBy(const Offset(0, -7));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final moving = _page(tester);
    await finger.up();
    await rig.settle();
    final folded = _page(tester);

    expect(moving.top, inExclusiveRange(28, 56));
    expect(moving.size, full.size);
    expect(folded.size, full.size);
    expect(folded.top, 28);
    expect(folded.bottom, 800 - _bottom, reason: 'all of it is on screen');
    expect(rig.web.views, hasLength(1));
    // In full the page reaches past the system bar, where it is cut.
    final clip = find.ancestor(
      of: find.byType(PlatformWebView),
      matching: find.byType(ClipRect),
    );
    expect(tester.getRect(clip.first).bottom, 800 - _bottom);
  });

  testWidgets('folded: the host line unfolds; nothing else takes a tap', (
    tester,
  ) async {
    final rig = await open(tester);
    final semantics = tester.ensureSemantics();
    rig.view.controller.back = true;
    await rig.commit('${homeUrl}a');
    // What a screen reader hears of a button: its label or its tooltip.
    SemanticsFinder named(String name) => find.semantics.byPredicate(
      (node) => node.label == name || node.tooltip == name,
    );
    expect(named('Close'), findsOne);
    expect(named('Back'), findsOne);
    await _fold(rig);

    for (final name in [
      'Close',
      'Options',
      'Back',
      'Forward',
      'Share link',
      'Hilody cannot open this page',
      'Open in browser',
    ]) {
      expect(byIconButton(name).hitTestable(), findsNothing, reason: name);
      final icon = find.descendant(
        of: byIconButton(name),
        matching: find.byType(Icon),
      );
      expect(
        Focus.of(tester.element(icon.first)).canRequestFocus,
        isFalse,
        reason: name,
      );
    }
    for (final name in ['Close', 'Options', 'Back', 'Open in browser']) {
      expect(named(name), findsNothing, reason: name);
    }
    expect(find.semantics.byLabel(_hostLine), findsOne);
    // Under the folded bar, where the full one was, the page takes the touch.
    final before = rig.view.touches;
    await tester.tapAt(const Offset(180, 42));
    expect(rig.view.touches, before + 1);

    await tester.tap(find.textContaining('example.com'));
    await rig.settle();

    expect(_barHeight(tester), 56);
    expect(find.byType(TextField), findsNothing);
    expect(byIconButton('Close').hitTestable(), findsOneWidget);
    expect(byIconButton('Back').hitTestable(), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('a new page and an error bring the bars back', (tester) async {
    final rig = await open(tester);

    await _fold(rig);
    rig.view.params.onLoadStart!(rig.view.controller, WebUri('${homeUrl}b'));
    await rig.settle();
    expect(_barHeight(tester), 56);

    await rig.commit('${homeUrl}b');
    await _fold(rig);
    await rig.fail('${homeUrl}c', WebResourceErrorType.TIMEOUT);
    expect(_barHeight(tester), 56);
    await _fold(rig);
    expect(_barHeight(tester), 56, reason: 'an error page never folds');
  });

  testWidgets('the keyboard brings the bars back and holds them', (
    tester,
  ) async {
    final rig = await open(tester);
    await _fold(rig);

    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await rig.settle();
    expect(_barHeight(tester), 56);
    expect(_page(tester).top, 56);
    expect(_page(tester).bottom, 500, reason: 'none of it under the keys');
    await _swipe(rig, const [Offset(0, -20)]);
    expect(_barHeight(tester), 56);
  });

  testWidgets('nothing folds while the address is edited', (tester) async {
    final rig = await open(tester);
    await tester.tap(find.textContaining('example.com'));
    await rig.settle();

    await _fold(rig);

    expect(_barHeight(tester), 56);
  });

  testWidgets('with a screen reader nothing folds', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(accessibleNavigation: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final rig = await open(tester);

    await _fold(rig);

    expect(_barHeight(tester), 56);
    expect(_page(tester).bottom, 800 - _bottom);
  });

  testWidgets('with animations off the fold is done in one frame', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await open(tester);

    await tester.dragFrom(const Offset(180, 400), const Offset(0, -40));
    await tester.pump();

    expect(_barHeight(tester), 28);
    expect(_page(tester).top, 28);
  });

  testWidgets('✕ while the bars are on their way closes without a fault', (
    tester,
  ) async {
    final rig = await open(tester);
    await tester.dragFrom(const Offset(180, 400), const Offset(0, -40));
    await tester.pump(const Duration(milliseconds: 50));

    await rig.systemBack();

    expect(rig.screenOpen, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a pull on the host line moves the page with the finger', (
    tester,
  ) async {
    final rig = await open(tester);
    await _fold(rig);

    final finger = await tester.startGesture(
      tester.getCenter(find.textContaining('example.com')),
    );
    await finger.moveBy(const Offset(0, 40));
    await tester.pump();
    final first = _page(tester).top;
    await finger.moveBy(const Offset(0, 50));
    await tester.pump();

    expect(_page(tester).top - first, moreOrLessEquals(50, epsilon: 0.5));
    await finger.moveBy(const Offset(0, 300));
    await finger.up();
    await rig.settle();
    expect(rig.screenOpen, isFalse);
  });

  testWidgets('minimised folded, the page does not jump; opened, it unfolds', (
    tester,
  ) async {
    final rig = await open(tester, canMinimise: true);
    await _fold(rig);
    final folded = _page(tester);

    final finger = await tester.startGesture(
      tester.getCenter(find.textContaining('example.com').first),
    );
    await finger.moveBy(const Offset(0, 40));
    await tester.pump();
    expect(_page(tester).size, folded.size);
    await finger.moveBy(const Offset(0, 500));
    await finger.up();
    await rig.settle();
    expect(rig.screenOpen, isTrue);

    await tester.tap(find.byType(MinimisedPlace));
    await rig.settle();

    expect(_barHeight(tester), 56);
    expect(_page(tester).top, 56);
    expect(rig.web.views, hasLength(1));
  });

  testWidgets('an error or the keyboard ends the swipe under way', (
    tester,
  ) async {
    final rig = await open(tester);
    var finger = await tester.startGesture(const Offset(180, 400));
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await rig.settle();
    await finger.moveBy(const Offset(0, -20));
    await finger.up();
    await rig.settle();
    expect(_barHeight(tester), 56);

    tester.view.viewInsets = FakeViewPadding.zero;
    await rig.settle();
    finger = await tester.startGesture(const Offset(180, 400));
    await rig.fail('${homeUrl}c', WebResourceErrorType.TIMEOUT);
    await finger.moveBy(const Offset(0, -20));
    await finger.up();
    await rig.settle();
    expect(_barHeight(tester), 56);
  });

  testWidgets('a screen reader turned on brings the bars back', (tester) async {
    final rig = await open(tester);
    await _fold(rig);

    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(accessibleNavigation: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await rig.settle();

    expect(_barHeight(tester), 56);
  });

  testWidgets('closed folded, the next page opens with its bars', (
    tester,
  ) async {
    final rig = await open(tester);
    await _fold(rig);
    await rig.systemBack();
    expect(rig.screenOpen, isFalse);

    await tester.tap(find.text('host page'));
    await rig.settle();

    expect(_barHeight(tester), 56);
    expect(tester.takeException(), isNull);
  });
}
