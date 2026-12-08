import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/state/database_providers.dart';
import 'package:kanaru/src/library/state/browse/selection_providers.dart';
import 'package:kanaru/src/library/ui/selection/selection_bar.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/router/state/router_provider.dart';
import 'package:kanaru/src/shell/ui/mobile_dock.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../database/support/test_db.dart';
import '../library/browse/support/library_fixture.dart';
import '../library/ui/support/ui_harness.dart' show unmountApp;
import '../support/bottom_bar_finders.dart';
import 'support/wide_dock_support.dart';

/// Writes three songs and returns their ids.
Future<List<TrackId>> _songs(ProviderContainer c) async {
  final db = c.read(appDatabaseProvider);
  final source = await addSource(db);
  return [
    for (var i = 1; i <= 3; i++)
      TrackId(
        await addLibraryTrack(
          db,
          source: source,
          locator: 'a/$i.flac',
          title: 'Song $i',
          artists: ['Artist'],
        ),
      ),
  ];
}

String _location(ProviderContainer c) =>
    c.read(routerProvider).routerDelegate.currentConfiguration.uri.path;

Future<bool> _back(WidgetTester tester) async {
  final handled = await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
  return handled;
}

void main() {
  testWidgets('wide, empty dock: a selection starting and clearing keeps '
      'the page state and scroll offset', (tester) async {
    setView(tester, const Size(800, 600), bottom: 24);
    final c = await pumpStatefulShell(
      tester,
      width: 800,
      height: 600,
      song: false,
    );
    expect(find.byType(MobileDock), findsNothing);
    await tester.tap(find.text('A count 0'));
    await tester.pump();
    await tester.drag(find.byType(ListView), const Offset(0, -300));
    await tester.pumpAndSettle();
    final offset = pageState(tester).scroll.offset;
    final page = tester.element(find.byType(StatefulPage));

    final selection = c.read(librarySelectionProvider.notifier);
    selection.addRange(await _songs(c));
    await tester.pumpAndSettle();
    expect(find.byType(MobileDock), findsOneWidget);
    expect(find.byType(KSelectionPanel), findsOneWidget);
    expect(find.byType(KFloatingBlock), findsOneWidget);
    // The shell's own default bar, not a stand-in, and the docked one.
    expect(
      tester
          .widget<LibrarySelectionBar>(find.byType(LibrarySelectionBar))
          .docked,
      isTrue,
    );
    expect(tester.element(find.byType(StatefulPage)), same(page));
    expect(pageState(tester).count, 1);
    expect(pageState(tester).scroll.offset, offset);

    selection.clear();
    await tester.pumpAndSettle();
    expect(find.byType(MobileDock), findsNothing);
    expect(pageState(tester).bottomInset, 24);
    expect(tester.element(find.byType(StatefulPage)), same(page));
    expect(pageState(tester).count, 1);
    expect(pageState(tester).scroll.offset, offset);
  });

  testWidgets('wide: Back collapses the panel first, the next Back is the '
      'shell\'s own, and a rotation keeps the panel open', (tester) async {
    setView(tester, const Size(852, 393));
    final c = await pumpStatefulShell(
      tester,
      width: 852,
      height: 393,
      song: false,
    );
    c.read(routerProvider).go('/beta');
    await tester.pumpAndSettle();
    final selection = c.read(librarySelectionProvider.notifier);
    selection.addRange(await _songs(c));
    selection.setExpanded(true);
    await tester.pumpAndSettle();
    expect(bottomBar(), findsNothing);
    expect(c.read(librarySelectionProvider).expanded, isTrue);

    // Rotate to portrait and back: the panel stays open.
    setView(tester, const Size(393, 852));
    await tester.pumpAndSettle();
    expect(c.read(librarySelectionProvider).expanded, isTrue);
    expect(bottomBarSelectedLabel(tester), 'Beta');
    setView(tester, const Size(852, 393));
    await tester.pumpAndSettle();
    expect(c.read(librarySelectionProvider).expanded, isTrue);

    expect(await _back(tester), isTrue);
    expect(c.read(librarySelectionProvider).expanded, isFalse);
    expect(_location(c), '/beta');
    expect(c.read(librarySelectionProvider).ids, hasLength(3));

    expect(await _back(tester), isTrue);
    expect(_location(c), '/');
    await unmountApp(tester);
  });
}
