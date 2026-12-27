import 'package:flutter/rendering.dart' show RenderViewport;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/ui/mini_player.dart';
import 'package:hilody/src/router/state/router_provider.dart';
import 'package:hilody/src/screens/settings/ui/about/about_settings_page.dart';
import 'package:hilody/src/shell/ui/mobile_dock.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../library/ui/support/ui_harness.dart' show unmountApp;
import '../support/app_harness.dart';
import 'support/wide_dock_support.dart';

Future<ProviderContainer> _pump(WidgetTester tester) async {
  setView(tester, const Size(400, 800));
  return pumpStatefulShell(tester, width: 400, height: 800);
}

/// One scroll of [dy] by the user; positive goes down the page.
Future<void> _scroll(WidgetTester tester, double dy) async {
  await tester.dragFrom(const Offset(200, 300), Offset(0, -dy - 20 * dy.sign));
  await tester.pumpAndSettle();
}

/// The surface of the SnackBar, without its margin.
final _notice = find
    .descendant(of: find.byType(SnackBar), matching: find.byType(Material))
    .first;

/// From the notice down to the mini player.
double _gap(WidgetTester tester) =>
    tester.getRect(find.byType(MiniPlayer)).top -
    tester.getRect(_notice).bottom;

Future<void> _show(
  WidgetTester tester, {
  VoidCallback? onAction,
  void Function()? onClosed,
}) async {
  showAppSnackBar(
    tester.element(find.byType(MobileDock)),
    'Removed',
    actionLabel: 'Undo',
    onAction: onAction ?? () {},
    onClosedWithoutAction: onClosed,
    duration: const Duration(minutes: 1),
  );
  await tester.pumpAndSettle();
}

bool _onPage(WidgetTester tester, Offset at) =>
    tester.hitTestOnBinding(at).path.any((e) => e.target is RenderViewport);

/// The whole app, on the Settings root: its sub-pages have no dock.
Future<ProviderContainer> _pumpSettings(
  WidgetTester tester, {
  double height = 800,
}) async {
  setView(tester, Size(400, height));
  final c = await pumpHilodyApp(
    tester,
    width: 400,
    height: height,
    overrides: [hasCurrentTrackProvider.overrideWith((ref) => true)],
  );
  c.read(routerProvider).go('/settings');
  await tester.pumpAndSettle();
  return c;
}

/// The bottom padding the page on top sees.
double _inset(WidgetTester tester) =>
    MediaQuery.paddingOf(tester.element(find.byType(Scaffold).last)).bottom;

void main() {
  testWidgets('a notice goes down and up with the dock, one gap above it on '
      'every frame', (tester) async {
    await _pump(tester);
    await _show(tester);
    expect(_gap(tester), 8);
    final whole = tester.getRect(_notice);
    final page = pageState(tester);
    final inset = page.bottomInset;
    final builds = page.builds;

    for (final dy in [40.0, -30.0]) {
      final finger = await tester.startGesture(const Offset(200, 300));
      await finger.moveBy(Offset(0, -dy - 20 * dy.sign));
      do {
        await tester.pump(const Duration(milliseconds: 16));
        expect(_gap(tester), moreOrLessEquals(8, epsilon: 0.01));
        expect(page.bottomInset, inset);
      } while (tester.binding.hasScheduledFrame);
      await finger.up();
      await tester.pumpAndSettle();
      expect(tester.getRect(_notice) == whole, dy < 0);
    }
    expect(page.builds, builds);
    await unmountApp(tester);
  });

  testWidgets('a notice over a folded dock starts in its place, takes its '
      'tap there and leaves the rest to the page', (tester) async {
    await _pump(tester);
    await _scroll(tester, 40);
    var undone = false;
    await _show(tester, onAction: () => undone = true);
    expect(_gap(tester), 8);
    final notice = tester.getRect(_notice);
    expect(_onPage(tester, notice.topCenter - const Offset(0, 10)), isTrue);
    expect(_onPage(tester, notice.center), isFalse);

    await tester.tapAt(tester.getCenter(find.text('Undo')));
    await tester.pumpAndSettle();
    expect(undone, isTrue);
    expect(find.byType(SnackBar), findsNothing);
    await unmountApp(tester);
  });

  testWidgets('a notice over a folded dock is swiped away', (tester) async {
    await _pump(tester);
    await _scroll(tester, 40);
    var closed = false;
    await _show(tester, onClosed: () => closed = true);
    await tester.dragFrom(
      tester.getRect(_notice).centerLeft + const Offset(40, 0),
      const Offset(0, 80),
    );
    await tester.pumpAndSettle();
    expect(closed, isTrue);
    await unmountApp(tester);
  });

  testWidgets('a page without the dock, opened over a folded one, gets no '
      'padding of it', (tester) async {
    final c = await _pumpSettings(tester, height: 640);
    await tester.dragFrom(const Offset(200, 300), const Offset(0, -80));
    await tester.pumpAndSettle();
    expect(
      tester
          .element(find.byType(MobileDock))
          .getInheritedWidgetOfExactType<KDockFold>()!
          .folded,
      isTrue,
    );
    c.read(routerProvider).push('/settings/about');
    await tester.pumpAndSettle();
    expect(
      MediaQuery.paddingOf(tester.element(find.byType(AboutSettingsPage)))
          .bottom,
      0,
    );
    await unmountApp(tester);
  });
}
