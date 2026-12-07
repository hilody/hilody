import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/state/database_providers.dart';
import 'package:kanaru/src/library/ui/library_locations.dart';
import 'package:kanaru/src/library/ui/songs/song_tile.dart';
import 'package:kanaru/src/media/domain/library_keys.dart';
import 'package:kanaru/src/router/state/router_provider.dart';
import 'package:kanaru/src/router/ui/app_theme_provider.dart';
import 'package:kanaru/src/screens/settings/state/display_settings.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../database/support/test_db.dart';
import '../library/browse/support/library_fixture.dart';
import '../library/ui/support/detail_fixture.dart' show albumId;
import '../support/app_harness.dart';
import '../support/async_settle.dart';
import '../support/memory_settings_store.dart';

/// Context below the app's builder (the navigator).
BuildContext _appContext(WidgetTester tester) =>
    tester.element(find.byType(Navigator).first);

void main() {
  testWidgets('text scale multiplies the system scale', (tester) async {
    final store = MemorySettingsStore();
    await store.write('app.text_scale', 125);
    await pumpKanaruApp(tester, settings: store);
    expect(MediaQuery.textScalerOf(_appContext(tester)).scale(10), 12.5);
  });

  testWidgets('a system font size change while running reaches dependents', (
    tester,
  ) async {
    final scales = <double>[];
    await pumpKanaruApp(tester);
    const probeKey = ValueKey('scale-probe');
    final navigator = Navigator.of(_appContext(tester), rootNavigator: true);
    final entry = OverlayEntry(
      builder: (context) {
        scales.add(MediaQuery.textScalerOf(context).scale(10));
        return const Positioned(
          left: 0,
          top: 0,
          child: Material(
            child: Text('Hello', key: probeKey, style: TextStyle(fontSize: 14)),
          ),
        );
      },
    );
    navigator.overlay!.insert(entry);
    addTearDown(() {
      if (entry.mounted) entry.remove();
    });
    await tester.pump();
    double height() => tester.getSize(find.byKey(probeKey)).height;
    final before = height();
    expect(scales.last, 10);

    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pump();
    await tester.pump();
    expect(scales.last, 20);
    expect(height(), greaterThan(before));

    tester.platformDispatcher.clearTextScaleFactorTestValue();
    await tester.pump();
    await tester.pump();
    expect(scales.last, 10);
    expect(height(), before);
  });

  testWidgets('the number style scope follows the setting, tree unchanged', (
    tester,
  ) async {
    final c = await pumpKanaruApp(tester);
    expect(
      KRowNumberStyleScope.of(_appContext(tester)),
      KRowNumberStyle.onCover,
    );
    // The router's element has no global key (the navigator's state moves
    // with its key), so it is remounted if anything above it is rebuilt as a
    // different widget.
    Element router() => tester.element(
      find
          .descendant(
            of: find.byType(KRowNumberStyleScope),
            matching: find.byWidgetPredicate((w) => w is Router),
          )
          .first,
    );
    final before = router();
    await c.read(numberStyleProvider.notifier).set(KRowNumberStyle.column);
    await tester.pumpAndSettle();
    expect(
      KRowNumberStyleScope.of(_appContext(tester)),
      KRowNumberStyle.column,
    );
    // Nothing above the router was remounted by the change.
    expect(router(), same(before));
    await c.read(numberStyleProvider.notifier).set(KRowNumberStyle.onCover);
    await tester.pumpAndSettle();
    expect(
      KRowNumberStyleScope.of(_appContext(tester)),
      KRowNumberStyle.onCover,
    );
    expect(router(), same(before));
  });

  testWidgets(
    'started on a store holding column, the scope is column at once',
    (tester) async {
      final store = MemorySettingsStore();
      await store.write('library.number_style', 'column');
      await pumpKanaruApp(tester, settings: store);
      expect(
        KRowNumberStyleScope.of(_appContext(tester)),
        KRowNumberStyle.column,
      );
    },
  );

  testWidgets('an open album page redraws in the new style, same scroll', (
    tester,
  ) async {
    final c = await pumpKanaruApp(tester);
    final db = c.read(appDatabaseProvider);
    final source = await addSource(db, name: 'Music');
    for (var n = 1; n <= 40; n++) {
      await addLibraryTrack(
        db,
        source: source,
        locator: 'Blue/$n.flac',
        title: 'Blue $n',
        artists: ['Zed'],
        album: 'Blue',
        albumArtist: 'Zed',
        trackNo: n,
        durationMs: 60000,
      );
    }
    c
        .read(routerProvider)
        .go(LibraryLocations.album(AlbumKey.decode(albumId('Blue', 'Zed'))!));
    await settleIo(tester, rounds: 5, step: const Duration(seconds: 2));
    expect(find.byType(SongTile), findsWidgets);

    final tile = find.byType(SongTile);
    final list = find.ancestor(
      of: tile.first,
      matching: find.byType(Scrollable),
    );
    // Read from the tree each time: a replaced list has its own position.
    ScrollPosition position() =>
        tester.state<ScrollableState>(list.first).position;
    final first = position();
    final covers = find.descendant(of: tile, matching: find.byType(KCover));
    expect(covers, findsWidgets);

    first.jumpTo(700);
    await tester.pump();
    final height = tester.getSize(tile.first).height;
    expect(position().pixels, 700);

    await c.read(numberStyleProvider.notifier).set(KRowNumberStyle.column);
    await tester.pump();
    await tester.pump();
    // Column style draws no cover; the page keeps its place and row height.
    expect(covers, findsNothing);
    expect(position(), same(first));
    expect(position().pixels, 700);
    expect(tester.getSize(tile.first).height, height);

    await c.read(numberStyleProvider.notifier).set(KRowNumberStyle.onCover);
    await tester.pump();
    await tester.pump();
    expect(covers, findsWidgets);
    expect(position(), same(first));
    expect(position().pixels, 700);
    expect(tester.getSize(tile.first).height, height);
  });

  testWidgets('150 % on a 1.5 system scale is capped at 2.0', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final store = MemorySettingsStore();
    await store.write('app.text_scale', 150);
    await pumpKanaruApp(tester, settings: store);
    expect(MediaQuery.textScalerOf(_appContext(tester)).scale(10), 20);
  });

  testWidgets('motion off forces disableAnimations, on follows the system', (
    tester,
  ) async {
    final c = await pumpKanaruApp(tester);
    expect(MediaQuery.disableAnimationsOf(_appContext(tester)), isFalse);
    await c.read(appMotionProvider.notifier).set(false);
    await tester.pumpAndSettle();
    expect(MediaQuery.disableAnimationsOf(_appContext(tester)), isTrue);
  });

  testWidgets('motion off: a pushed and a popped page finish in one frame', (
    tester,
  ) async {
    final c = await pumpKanaruApp(tester);
    await c.read(appMotionProvider.notifier).set(false);
    await tester.pumpAndSettle();
    final navigator = Navigator.of(_appContext(tester));
    navigator.push(
      MaterialPageRoute<void>(builder: (_) => const Text('pushed page')),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('pushed page'), findsOneWidget);
    navigator.pop();
    await tester.pump();
    await tester.pump();
    expect(find.text('pushed page'), findsNothing);
  });

  testWidgets('motion on: a pushed page is still animating after one frame', (
    tester,
  ) async {
    await pumpKanaruApp(tester);
    final navigator = Navigator.of(_appContext(tester));
    final route = MaterialPageRoute<void>(
      builder: (_) => const Text('pushed page'),
    );
    navigator.push(route);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    expect(route.animation!.isCompleted, isFalse);
    await tester.pumpAndSettle();
    expect(route.animation!.isCompleted, isTrue);
  });

  testWidgets('a system request to disable animations wins over motion on', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await pumpKanaruApp(tester);
    expect(MediaQuery.disableAnimationsOf(_appContext(tester)), isTrue);
  });

  testWidgets('toggling display settings keeps the same router', (
    tester,
  ) async {
    final c = await pumpKanaruApp(tester);
    final router = c.read(routerProvider);
    final navigator = tester.state(find.byType(Navigator).first);
    await c.read(appTextScaleProvider.notifier).set(150);
    await c.read(appMotionProvider.notifier).set(false);
    await c.read(pureBlackProvider.notifier).set(true);
    await tester.pumpAndSettle();
    expect(identical(c.read(routerProvider), router), isTrue);
    // The navigator keeps its state: nothing above it was remounted.
    expect(tester.state(find.byType(Navigator).first), same(navigator));
  });

  testWidgets('a dialog inherits the text scale', (tester) async {
    final store = MemorySettingsStore();
    await store.write('app.text_scale', 150);
    await pumpKanaruApp(tester, settings: store);
    double? seen;
    unawaited(
      showDialog<void>(
        context: _appContext(tester),
        builder: (context) {
          seen = MediaQuery.textScalerOf(context).scale(10);
          return const AlertDialog(content: Text('hi'));
        },
      ),
    );
    await tester.pumpAndSettle();
    expect(seen, 15);
  });

  testWidgets('pure black changes only the dark base surface', (tester) async {
    final store = MemorySettingsStore();
    await store.write('app.pure_black', true);
    await store.write('app.theme', 'dark');
    final c = await pumpKanaruApp(tester, settings: store);
    final dark = c.read(appThemeProvider(Brightness.dark));
    expect(dark.colorScheme.surface, Colors.black);
    expect(dark.scaffoldBackgroundColor, Colors.black);
    expect(dark.canvasColor, Colors.black);
    // Container tiers stay tinted.
    expect(dark.colorScheme.surfaceContainerHigh, isNot(Colors.black));
    expect(dark.colorScheme.surfaceContainer, isNot(Colors.black));
    final light = c.read(appThemeProvider(Brightness.light));
    expect(light.colorScheme.surface, isNot(Colors.black));

    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.darkTheme!.colorScheme.surface, Colors.black);
  });

  testWidgets('without the setting the dark surface is not black', (
    tester,
  ) async {
    final c = await pumpKanaruApp(tester);
    expect(
      c.read(appThemeProvider(Brightness.dark)).colorScheme.surface,
      isNot(Colors.black),
    );
  });
}
