import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/library/state/covers/cover_dialog_options.dart';
import 'package:hilody/src/library/state/custom_cover_providers.dart';
import 'package:hilody/src/library/state/music_folders_providers.dart';
import 'package:hilody/src/library/ui/covers/cover_dialog.dart';
import 'package:hilody/src/library/domain/browse/browse_items.dart';
import 'package:hilody/src/library/domain/browse/menu_targets.dart';
import 'package:hilody/src/library/domain/playlists/playlist_models.dart';
import 'package:hilody/src/library/ui/menus/album_menu.dart';
import 'package:hilody/src/library/ui/menus/artist_menu.dart';
import 'package:hilody/src/library/ui/playlists/menu/playlist_menu_spec.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody/src/library/ui/menus/menu_header.dart';
import 'package:hilody/src/library/ui/menus/menu_model.dart';
import 'package:hilody/src/library/ui/menus/menu_origin.dart';
import 'package:hilody/src/library/ui/menus/open_menu.dart';
import 'package:hilody/src/platform/state/file_manager_provider.dart';
import 'package:hilody/src/platform/state/image_file_picker_provider.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/async_settle.dart';
import '../../../support/icon_button_finders.dart';
import '../../covers/cover_test_support.dart';
import 'menu_fakes.dart';
import 'menu_fixtures.dart';
import 'menu_pump.dart';

/// The header cover button opens the cover dialog OVER the menu (a
/// `MenuAction.runOver`): two layers above the page. One outside tap / Esc /
/// Cancel pops exactly the dialog, the menu is back and interactive; a
/// finished action (a saved cover) closes both.
class _Routes extends NavigatorObserver {
  final live = <Route<dynamic>>[];
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previous) =>
      live.add(route);
  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previous) =>
      live.remove(route);
  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previous) =>
      live.remove(route);
}

void main() {
  late Directory dir;
  late _Routes routes;
  late FakeCoverController cover;
  late FakePicker picker;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('hilody_layers_');
    routes = _Routes();
    cover = FakeCoverController(dir);
    picker = FakePicker();
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<BuildContext> pumpHost(WidgetTester tester, Size size) async {
    late BuildContext context;
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          musicFoldersProvider.overrideWith((ref) => Stream.value(const [])),
          fileManagerProvider.overrideWithValue(FakeFileManager()),
          coverDialogOptionsProvider.overrideWith(
            (ref, i) async => const CoverDialogOptions(
              itemName: 'Item',
              automaticCovers: [],
              current: null,
              suggestions: [],
            ),
          ),
          customCoverControllerProvider.overrideWithValue(cover),
          imageFilePickerProvider.overrideWithValue(picker),
        ],
        child: MaterialApp(
          navigatorObservers: [routes],
          theme: buildHilodyTheme(brightness: Brightness.light),
          localizationsDelegates: [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (c) {
                context = c;
                return const SizedBox();
              },
            ),
          ),
        ),
      ),
    );
    return context;
  }

  MenuSpec albumSpec() => buildAlbumMenu(
    AlbumMenuData(
      album: albumSummary('Blue', 'Miles'),
      key: albumKeyOf('Blue', 'Miles'),
      ids: trackIds(3),
      folders: const [],
    ),
    const MenuOrigin.list(),
    env(),
  );

  MenuSpec artistSpec() => buildArtistMenu(
    ArtistMenuData(
      artist: const ArtistSummary(
        key: 'k',
        name: 'Vu',
        trackCount: 1,
        albumCount: 1,
        durationMs: 1000,
        coverKey: null,
      ),
      key: ArtistKey(groupKey('Vu')),
      albums: ArtistAlbums(own: [albumSummary('A', 'Vu')], appears: const []),
      ids: trackIds(1),
      folders: const [],
    ),
    const MenuOrigin.list(),
    env(),
  );

  MenuSpec playlistSpec() => buildPlaylistMenu(
    PlaylistDetail(
      summary: PlaylistSummary(
        id: 0,
        uid: 'pl',
        name: 'Mix',
        description: '',
        isFavorites: false,
        trackCount: 0,
        durationMs: 0,
        createdAt: 0,
        updatedAt: 0,
        autoCovers: const [],
      ),
      entries: const [],
    ),
    env(),
    onOwnPage: false,
    desktop: false,
  );

  final kinds = <(String, MenuSpec Function(), String)>[
    ('album', albumSpec, 'Edit album cover'),
    ('artist', artistSpec, 'Set artist image'),
    ('playlist', playlistSpec, 'Change playlist image'),
  ];

  for (final (name, size) in [
    ('mobile sheet', const Size(900, 1000)),
    ('desktop dialog', const Size(1400, 900)),
  ]) {
    for (final (kind, spec, tooltip) in kinds) {
      for (final close in ['outside tap', 'Esc', 'Cancel']) {
        testWidgets('$name $kind: $close pops only the cover dialog; the menu '
            'stays and works', (tester) async {
          final context = await pumpHost(tester, size);
          final base = routes.live.length;
          unawaited(openMenu(context, (container, env) async => spec()));
          await pumpMenu(tester);
          expect(routes.live.length, base + 1);
          await tester.tap(byIconButton(tooltip));
          await pumpMenu(tester);
          // The dialog opened over the menu: two layers above the page.
          expect(find.byType(MenuHeaderView), findsOneWidget);
          expect(find.byType(CoverDialog), findsOneWidget);
          expect(routes.live.length, base + 2);

          switch (close) {
            case 'outside tap':
              await tester.tapAt(const Offset(4, 4));
            case 'Esc':
              await tester.sendKeyEvent(LogicalKeyboardKey.escape);
            default:
              await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
          }
          await pumpMenu(tester);
          expect(find.byType(CoverDialog), findsNothing);
          expect(find.byType(MenuHeaderView), findsOneWidget);
          expect(routes.live.length, base + 1);

          // Interactive: the button opens the dialog again.
          await tester.tap(byIconButton(tooltip));
          await pumpMenu(tester);
          expect(find.byType(CoverDialog), findsOneWidget);
          expect(routes.live.length, base + 2);
        });
      }
    }

    testWidgets('$name: Android Back pops only the cover dialog', (
      tester,
    ) async {
      final context = await pumpHost(tester, size);
      final base = routes.live.length;
      unawaited(openMenu(context, (container, env) async => albumSpec()));
      await pumpMenu(tester);
      await tester.tap(byIconButton('Edit album cover'));
      await pumpMenu(tester);
      expect(routes.live.length, base + 2);
      await tester.binding.handlePopRoute();
      await pumpMenu(tester);
      expect(find.byType(CoverDialog), findsNothing);
      expect(find.byType(MenuHeaderView), findsOneWidget);
      expect(routes.live.length, base + 1);
    });

    testWidgets('$name: a runOver action that throws leaves the menu open, '
        'toasts, and the button works again', (tester) async {
      final context = await pumpHost(tester, size);
      final base = routes.live.length;
      var calls = 0;
      unawaited(
        openMenu(
          context,
          (container, env) async => MenuSpec(
            header: MenuHeader(
              image: MenuImage.folder,
              title: 'HeaderTitle',
              action: MenuTrailingSpec(
                icon: KIcons.imageEdit,
                tooltip: 'Over',
                action: MenuAction.runOver((ctx) async {
                  calls++;
                  throw StateError('boom');
                }),
              ),
            ),
            groups: const [
              [
                MenuItemSpec(
                  MenuItemId.copy,
                  icon: KIcons.copy,
                  title: 'Copy',
                  action: MenuAction.copy('HeaderTitle'),
                ),
                MenuItemSpec(
                  MenuItemId.goTo,
                  icon: KIcons.settings,
                  title: 'Settings',
                  action: MenuAction.go('/settings'),
                ),
              ],
            ],
          ),
        ),
      );
      await pumpMenu(tester);
      await tester.tap(byIconButton('Over'));
      await pumpMenu(tester);
      expect(calls, 1);
      expect(find.text('HeaderTitle'), findsOneWidget);
      expect(routes.live.length, base + 1);
      // Over the menu, where it can be read and touched.
      expect(find.byType(SnackBar).hitTestable(), findsOneWidget);
      await tester.tap(byIconButton('Over'));
      await pumpMenu(tester);
      expect(calls, 2, reason: 'the in-progress guard was reset');
    });

    testWidgets('$name: closing the dialog while Lưu runs never pops the '
        'menu, and the save still completes', (tester) async {
      final context = await pumpHost(tester, size);
      final base = routes.live.length;
      unawaited(openMenu(context, (container, env) async => albumSpec()));
      await pumpMenu(tester);
      await tester.tap(byIconButton('Edit album cover'));
      await pumpMenu(tester);
      final image = pickedFile(dir, 'pic.png');
      cover.sizes[image.file.path] = (w: 100, h: 100);
      picker.next = image;
      expect(cover.previews, isEmpty);
      await tester.tap(find.byTooltip('Choose image from device…'));
      await pumpUntil(
        tester,
        () => cover.previews.isNotEmpty,
        what: 'the picked image is read',
      );
      await pumpMenu(tester);
      // The save waits on the gate; the user dismisses the dialog meanwhile.
      cover.gate = Completer<void>();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump(const Duration(milliseconds: 40));
      // Finishes while the dialog is still animating out.
      expect(cover.changes, isEmpty);
      cover.gate!.complete();
      await pumpUntil(
        tester,
        () => cover.changes.isNotEmpty,
        what: 'the save went through',
      );
      await tester.pump(const Duration(milliseconds: 20));
      await pumpMenu(tester);
      expect(cover.changes, hasLength(1), reason: 'exactly one save');
      expect(find.byType(CoverDialog), findsNothing);
      expect(find.byType(MenuHeaderView), findsOneWidget);
      expect(routes.live.length, base + 1);
    });

    for (final done in [true, false]) {
      testWidgets('$name: a runOver action reporting $done '
          '${done ? "closes both layers" : "leaves the menu open"}', (
        tester,
      ) async {
        final context = await pumpHost(tester, size);
        final base = routes.live.length;
        var calls = 0;
        unawaited(
          openMenu(
            context,
            (container, env) async => MenuSpec(
              header: MenuHeader(
                image: MenuImage.folder,
                title: 'HeaderTitle',
                action: MenuTrailingSpec(
                  icon: KIcons.imageEdit,
                  tooltip: 'Over',
                  action: MenuAction.runOver((ctx) async {
                    calls++;
                    await showDialog<void>(
                      context: ctx,
                      useRootNavigator: true,
                      builder: (_) => const AlertDialog(content: Text('Dlg')),
                    );
                    return done;
                  }),
                ),
              ),
              groups: const [],
            ),
          ),
        );
        await pumpMenu(tester);
        await tester.tap(byIconButton('Over'));
        await pumpMenu(tester);
        expect(find.text('Dlg'), findsOneWidget);
        expect(find.text('HeaderTitle'), findsOneWidget);
        expect(routes.live.length, base + 2);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await pumpMenu(tester);
        expect(calls, 1);
        expect(find.text('Dlg'), findsNothing);
        expect(find.text('HeaderTitle'), done ? findsNothing : findsOneWidget);
        expect(routes.live.length, done ? base : base + 1);
      });
    }
  }

  for (final (kind, spec, tooltip) in kinds) {
    testWidgets(
      '1a mobile $kind: cover opens stacked (receding parent, 1 scrim), swipe-down returns to menu, Save closes both',
      (tester) async {
        final context = await pumpHost(tester, const Size(412, 915));
        final base = routes.live.length;
        unawaited(openMenu(context, (container, env) async => spec()));
        await pumpMenu(tester);
        final menuWidthBefore = tester.getSize(find.byType(BottomSheet)).width;

        await tester.tap(byIconButton(tooltip));
        await pumpMenu(tester);
        expect(find.byType(CoverDialog), findsOneWidget);
        expect(routes.live.length, base + 2);

        // Single non-zero scrim (child barrier has alpha 0).
        final dimBarriers = tester
            .widgetList<ModalBarrier>(find.byType(ModalBarrier))
            .where((b) => (b.color?.a ?? 0) > 0.01)
            .toList();
        expect(dimBarriers, hasLength(1));

        // Parent sheet receded to ~0.9 scale (Mochy).
        final menuBox = tester.renderObject<RenderBox>(
          find.byType(BottomSheet).first,
        );
        final tl = menuBox.localToGlobal(Offset.zero);
        final tr = menuBox.localToGlobal(Offset(menuBox.size.width, 0));
        expect(
          (tr.dx - tl.dx) / menuWidthBefore,
          closeTo(KModal.sheetRecedeScale, 0.02),
        );

        // Dragging the cover sheet's top grip down closes only the cover sheet.
        final coverTop = tester.getTopLeft(find.byType(BottomSheet).last);
        final coverWidth = tester.getSize(find.byType(BottomSheet).last).width;
        await tester.flingFrom(
          Offset(coverTop.dx + coverWidth / 2, coverTop.dy + 12),
          const Offset(0, 400),
          1200,
        );
        await pumpMenu(tester);
        expect(find.byType(CoverDialog), findsNothing);
        expect(find.byType(MenuHeaderView), findsOneWidget);
        expect(routes.live.length, base + 1);

        // Reopen cover, pick an image and Save: both sheets close, 1 save.
        await tester.tap(byIconButton(tooltip));
        await pumpMenu(tester);
        final image = pickedFile(dir, 'saved_$kind.png');
        cover.sizes[image.file.path] = (w: 100, h: 100);
        picker.next = image;
        await tester.tap(find.byTooltip('Choose image from device…'));
        await pumpUntil(
          tester,
          () => cover.previews.isNotEmpty,
          what: 'the picked image is read',
        );
        await pumpMenu(tester);
        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await pumpUntil(
          tester,
          () => cover.changes.isNotEmpty,
          what: 'save completed',
        );
        await pumpMenu(tester);
        expect(cover.changes, hasLength(1));
        expect(find.byType(CoverDialog), findsNothing);
        expect(find.byType(MenuHeaderView), findsNothing);
        expect(routes.live.length, base);
      },
    );
  }

  testWidgets(
    '1a desktop album: cover opens Type B over menu dialog (0.95 scale, surfaceContainerHighest, 1 scrim)',
    (tester) async {
      final context = await pumpHost(tester, const Size(1400, 900));
      final scheme = Theme.of(context).colorScheme;
      unawaited(openMenu(context, (container, env) async => albumSpec()));
      await pumpMenu(tester);

      await tester.tap(byIconButton('Edit album cover'));
      await pumpMenu(tester);
      expect(find.byType(CoverDialog), findsOneWidget);

      final dimBarriers = tester
          .widgetList<ModalBarrier>(find.byType(ModalBarrier))
          .where((b) => (b.color?.a ?? 0) > 0.01)
          .toList();
      expect(dimBarriers, hasLength(1));

      final menuDialog = tester.widget<Dialog>(
        find.ancestor(
          of: find.byType(MenuHeaderView),
          matching: find.byType(Dialog),
        ),
      );
      expect(
        menuDialog.backgroundColor,
        equals(KModal.dialogRecedeSurface(scheme)),
      );
      final menuTransform = tester.widget<Transform>(
        find
            .ancestor(
              of: find.byType(MenuHeaderView),
              matching: find.byType(Transform),
            )
            .first,
      );
      expect(
        menuTransform.transform.storage[0],
        closeTo(KModal.dialogRecedeScale, 0.001),
      );
    },
  );
}
