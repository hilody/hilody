import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:hilody_ui/src/widgets/info/k_overlay_page_frames.dart';
import 'package:material_ui/material_ui.dart';

const _midWidth = Size(800, 900);

Future<BuildContext> _pumpMidHost(WidgetTester tester) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = _midWidth;
  addTearDown(tester.view.reset);

  late BuildContext hostContext;
  await tester.pumpWidget(
    MaterialApp(
      theme: buildHilodyTheme(brightness: Brightness.light),
      home: Scaffold(
        body: Builder(
          builder: (context) {
            hostContext = context;
            return const Center(child: Text('Host'));
          },
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  expect(FormFactor.of(hostContext), FormFactor.mobile);
  return hostContext;
}

/// Counts visible dark scrims across both [ModalBarrier] routes and
/// [KOverlayBoxFrame]'s scrim [ColoredBox].
int _darkScrimCount(WidgetTester tester) {
  final barriers = tester
      .widgetList<ModalBarrier>(find.byType(ModalBarrier))
      .where((b) => (b.color?.a ?? 0) > 0.01)
      .length;
  final overlayScrims = tester
      .widgetList<ColoredBox>(
        find.descendant(
          of: find.byType(KOverlayBoxFrame),
          matching: find.byType(ColoredBox),
        ),
      )
      .where((b) => b.color.a > 0.01)
      .length;
  return barriers + overlayScrims;
}

double _overlayBoxScale(WidgetTester tester) {
  final transform = tester.widget<Transform>(
    find
        .descendant(
          of: find.byType(KOverlayBoxFrame),
          matching: find.byType(Transform),
        )
        .first,
  );
  expect(
    transform.transform.storage[0],
    closeTo(transform.transform.storage[5], 0.0001),
  );
  return transform.transform.storage[0];
}

void main() {
  testWidgets('F4-1 box, menu, picker, dialog share one scrim across resize', (
    t,
  ) async {
    final ctx = await _pumpMidHost(t);
    unawaited(
      showKOverlayPage<void>(
        ctx,
        title: 'Info',
        builder: (_) => const Text('Body'),
      ),
    );
    await t.pumpAndSettle();
    unawaited(
      showKLayeredMenu(
        ctx,
        root: KMenuPage(
          header: const Text('Song'),
          groups: [
            [KMenuRow(title: 'Playlist', onTap: () {})],
          ],
        ),
      ),
    );
    await t.pumpAndSettle();
    unawaited(
      showKSheet<void>(
        ctx,
        stacked: true,
        builder: (_) => const SizedBox(height: 300),
      ),
    );
    await t.pumpAndSettle();
    expect(_darkScrimCount(t), 1);
    unawaited(
      showKDialog<void>(
        ctx,
        builder: (_) => const AlertDialog(title: Text('New')),
      ),
    );
    Future<void> frames() async {
      for (var i = 0; i < 15; i++) {
        await t.pump(const Duration(milliseconds: 16));
        expect(
          _darkScrimCount(t),
          1,
          reason: 'frame $i at ${t.view.physicalSize}',
        );
      }
    }

    await frames();
    t.view.physicalSize = const Size(599, 900);
    await frames();
    t.view.physicalSize = _midWidth;
    await frames();
    Navigator.of(ctx).pop();
    await frames();
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('F3-4 Song Info becomes a box above a receded menu on resize', (
    tester,
  ) async {
    final host = await _pumpMidHost(tester);
    tester.view.physicalSize = const Size(599, 900);
    await tester.pumpAndSettle();
    unawaited(
      showKLayeredMenu(
        host,
        root: KMenuPage(
          header: const Text('Song Header'),
          onHeaderTap: (_) {
            unawaited(
              showKOverlayPage<void>(
                host,
                title: 'Song Info',
                builder: (_) => const Text('Info Body'),
              ),
            );
          },
          groups: [
            [KMenuRow(title: 'Play', onTap: () {})],
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Song Header'));
    await tester.pumpAndSettle();
    expect(find.byType(KOverlayBoxFrame), findsNothing);
    expect(find.text('Info Body'), findsOneWidget);
    tester.view.physicalSize = _midWidth;
    await tester.pumpAndSettle();
    expect(find.byType(KOverlayBoxFrame), findsOneWidget);
    expect(_darkScrimCount(tester), 1);
    expect(tester.getRect(find.byType(BottomSheet)).width, closeTo(720, .5));
  });

  testWidgets(
    '800 dp: menu sheet -> overlay box (Song Info) keeps 1 dark barrier and recedes parent sheet',
    (tester) async {
      final host = await _pumpMidHost(tester);
      unawaited(
        showKLayeredMenu(
          host,
          root: KMenuPage(
            header: const Text('Song Header'),
            onHeaderTap: (_) {
              unawaited(
                showKOverlayPage<void>(
                  host,
                  title: 'Song Info',
                  builder: (_) => const Center(child: Text('Info Body')),
                ),
              );
            },
            groups: [
              [KMenuRow(title: 'Play', onTap: () {})],
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();

      final sheets = find.byType(BottomSheet);
      expect(sheets, findsOneWidget);
      final menuWidthBefore = tester.getRect(sheets.first).width;
      expect(_darkScrimCount(tester), 1);

      await tester.tap(find.text('Song Header'));
      await tester.pumpAndSettle();

      expect(find.byType(KOverlayBoxFrame), findsOneWidget);
      expect(_darkScrimCount(tester), 1);
      expect(
        tester.getRect(sheets.first).width,
        closeTo(menuWidthBefore * KModal.sheetRecedeScale, 0.5),
      );

      // Closing overlay box restores parent menu sheet.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(KOverlayBoxFrame), findsNothing);
      expect(_darkScrimCount(tester), 1);
      expect(tester.getRect(sheets.first).width, closeTo(menuWidthBefore, 0.5));
    },
  );

  testWidgets(
    '800 dp: overlay box (Song Info) -> menu sheet keeps 1 dark barrier and recedes parent box',
    (tester) async {
      final host = await _pumpMidHost(tester);
      unawaited(
        showKOverlayPage<void>(
          host,
          title: 'Song Info',
          actions: [
            KIconButton(
              icon: KIcons.moreVert,
              tooltip: 'More',
              onPressed: () {
                unawaited(
                  showKLayeredMenu(
                    host,
                    root: KMenuPage(
                      header: const Text('Menu From Info'),
                      groups: [
                        [KMenuRow(title: 'Play', onTap: () {})],
                      ],
                    ),
                  ),
                );
              },
            ),
          ],
          builder: (_) => const Center(child: Text('Info Body')),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(KOverlayBoxFrame), findsOneWidget);
      expect(_darkScrimCount(tester), 1);
      expect(_overlayBoxScale(tester), closeTo(1.0, 0.005));

      await tester.tap(find.byIcon(KIcons.moreVert));
      await tester.pumpAndSettle();

      expect(find.byType(BottomSheet), findsOneWidget);
      expect(_darkScrimCount(tester), 1);
      expect(
        _overlayBoxScale(tester),
        closeTo(KModal.dialogRecedeScale, 0.005),
      );

      // Closing menu restores parent overlay box.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      expect(_darkScrimCount(tester), 1);
      expect(_overlayBoxScale(tester), closeTo(1.0, 0.005));
    },
  );

  testWidgets(
    '800 dp: overlay box (Song Info) -> centered dialog (Unfavorite) keeps 1 dark barrier and recedes parent box',
    (tester) async {
      final host = await _pumpMidHost(tester);
      unawaited(
        showKOverlayPage<void>(
          host,
          title: 'Song Info',
          actions: [
            KIconButton(
              icon: KIcons.heartFilled,
              tooltip: 'Unfavorite',
              onPressed: () {
                unawaited(
                  showKDialog<void>(
                    host,
                    builder: (ctx) => AlertDialog(
                      title: const Text('Remove from Favorites?'),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.of(ctx).pop(),
                          child: const Text('Cancel'),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ],
          builder: (_) => const Center(child: Text('Info Body')),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(KOverlayBoxFrame), findsOneWidget);
      expect(_darkScrimCount(tester), 1);
      expect(_overlayBoxScale(tester), closeTo(1.0, 0.005));

      await tester.tap(find.byIcon(KIcons.heartFilled));
      await tester.pumpAndSettle();

      expect(find.text('Remove from Favorites?'), findsOneWidget);
      expect(_darkScrimCount(tester), 1);
      expect(
        _overlayBoxScale(tester),
        closeTo(KModal.dialogRecedeScale, 0.005),
      );

      // Closing dialog restores parent overlay box.
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Remove from Favorites?'), findsNothing);
      expect(_darkScrimCount(tester), 1);
      expect(_overlayBoxScale(tester), closeTo(1.0, 0.005));
    },
  );

  testWidgets(
    '400 dp (< 600): full-screen overlay page -> menu sheet or dialog keeps its own dark barrier',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(400, 800);
      addTearDown(tester.view.reset);

      late BuildContext host;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildHilodyTheme(brightness: Brightness.light),
          home: Scaffold(
            body: Builder(
              builder: (context) {
                host = context;
                return const Center(child: Text('Host'));
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      unawaited(
        showKOverlayPage<void>(
          host,
          title: 'Song Info',
          actions: [
            KIconButton(
              icon: KIcons.moreVert,
              tooltip: 'More',
              onPressed: () {
                unawaited(
                  showKLayeredMenu(
                    host,
                    root: KMenuPage(
                      header: const Text('Menu From Page'),
                      groups: [
                        [KMenuRow(title: 'Play', onTap: () {})],
                      ],
                    ),
                  ),
                );
              },
            ),
          ],
          builder: (_) => const Center(child: Text('Info Body')),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(KOverlayBoxFrame), findsNothing);
      expect(_darkScrimCount(tester), 0);

      await tester.tap(find.byIcon(KIcons.moreVert));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(_darkScrimCount(tester), 1);
    },
  );
}
