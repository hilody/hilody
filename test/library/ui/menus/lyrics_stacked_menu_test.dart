import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/library/ui/info/open_song_info.dart';
import 'package:hilody/src/library/ui/menus/menu_header.dart';
import 'package:hilody/src/library/ui/menus/menu_origin.dart';
import 'package:hilody/src/library/ui/menus/open_menu.dart';
import 'package:hilody/src/library/ui/menus/song_lyrics_entry.dart';
import 'package:hilody/src/library/ui/menus/song_menu.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/domain/online/lyrics_source.dart';
import 'package:hilody/src/lyrics/domain/online/online_search_state.dart';
import 'package:hilody/src/lyrics/state/lyrics_choice_commands.dart';
import 'package:hilody/src/lyrics/state/playing_lyrics_providers.dart';
import 'package:hilody/src/lyrics/state/track_lyrics_providers.dart';
import 'package:hilody/src/lyrics/ui/lyrics_for_track_body.dart';
import 'package:hilody/src/lyrics/ui/lyrics_for_track_modal.dart';
import 'package:hilody/src/lyrics/ui/lyrics_settings_link.dart';
import 'package:hilody/src/lyrics/ui/lyrics_source_button.dart';
import 'package:hilody/src/lyrics/ui/picker/lyrics_picker.dart';
import 'package:hilody/src/lyrics/ui/song_lyrics_entry_impl.dart';
import 'package:hilody/src/plugins/domain/plugin_page_location.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/platform/state/file_manager_provider.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/lyrics_screen_header.dart';
import 'package:hilody/src/library/state/music_folders_providers.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../database/support/test_db.dart';
import '../../../lyrics/ui/online/modal_harness.dart'
    show RecordingChoiceCommands, RecordingOnlineCommands;
import '../../../lyrics/ui/online/online_ui_overrides.dart'
    show lyricsSource, onlineUiOverrides;
import '../../../lyrics/ui/picker/picker_harness.dart'
    show SearchScript, candidate, pickerOverrides, results, settle;
import '../../../support/memory_settings_store.dart';
import 'menu_fakes.dart';
import 'menu_fixtures.dart';
import 'menu_pump.dart';

class _PlayingTrack extends Notifier<PlayingLyrics> {
  @override
  PlayingLyrics build() => const PlayingLyrics(
    entryId: 1,
    trackId: TrackId(1),
    lyrics: LyricsNone(),
  );

  void play(int? id) => state = id == null
      ? PlayingLyrics.none
      : PlayingLyrics(
          entryId: id,
          trackId: TrackId(id),
          lyrics: const LyricsNone(),
        );
}

final _playingTrackProvider = NotifierProvider<_PlayingTrack, PlayingLyrics>(
  _PlayingTrack.new,
);

Future<
  ({
    BuildContext context,
    RecordingOnlineCommands online,
    GoRouter router,
    void Function(int?) play,
  })
>
_pumpHost(
  WidgetTester tester, {
  Size size = const Size(400, 800),
  double textScale = 1,
  double topInset = 0,
  double keyboardInset = 0,
  List<LyricsSource>? sources,
  SearchScript? script,
  Widget? homeBody,
  List<Override> extraOverrides = const [],
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  if (topInset > 0) {
    tester.view.padding = FakeViewPadding(top: topInset);
    tester.view.viewPadding = FakeViewPadding(top: topInset);
  }
  if (keyboardInset > 0) {
    tester.view.viewInsets = FakeViewPadding(bottom: keyboardInset);
  }
  addTearDown(tester.view.reset);

  final online = RecordingOnlineCommands();
  final choices = RecordingChoiceCommands();
  final activeSources = sources ?? [lyricsSource('lrclib', name: 'LRCLIB')];
  final activeScript =
      script ??
      (SearchScript()
        ..enabled = ['lrclib']
        ..answers['*'] = {
          'lrclib': results([candidate('lrclib', 'r1', title: 'Found Song')]),
        });

  late BuildContext hostContext;
  final router = GoRouter(
    initialLocation: '/',
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (_, _, shell) => shell,
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/',
                builder: (context, _) {
                  hostContext = context;
                  return Scaffold(
                    body:
                        homeBody ?? const Center(child: Text('library screen')),
                  );
                },
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/settings',
                builder: (_, _) =>
                    const Scaffold(body: Center(child: Text('settings root'))),
                routes: [
                  GoRoute(
                    path: 'lyrics',
                    builder: (_, _) => const Scaffold(
                      body: Center(child: Text('lyrics settings page')),
                    ),
                  ),
                  GoRoute(
                    path: 'plugins',
                    builder: (_, _) => const Scaffold(
                      body: Center(child: Text('plugin store page')),
                    ),
                    routes: [
                      GoRoute(
                        path: 'p/:id',
                        builder: (_, state) => Scaffold(
                          body: Center(
                            child: Text(
                              'plugin page ${state.pathParameters['id']}',
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    ],
  );
  addTearDown(router.dispose);

  final container = ProviderContainer(
    overrides: [
      settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
      nowPlayingProvider.overrideWith((ref) => const Stream.empty()),
      musicFoldersProvider.overrideWith((ref) => Stream.value(const [])),
      fileManagerProvider.overrideWithValue(FakeFileManager()),
      trackLyricsProvider.overrideWith((ref, id) => const LyricsNone()),
      playingLyricsProvider.overrideWith(
        (ref) => ref.watch(_playingTrackProvider),
      ),
      lyricsChoiceCommandsProvider.overrideWithValue(choices),
      ...onlineUiOverrides(sources: activeSources),
      ...pickerOverrides(script: activeScript, online: online),
      ...extraOverrides,
    ],
  );
  addTearDown(container.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        theme: buildHilodyTheme(brightness: Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, app) => textScale == 1
            ? app!
            : MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(textScale)),
                child: app!,
              ),
        routerConfig: router,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (
    context: hostContext,
    online: online,
    router: router,
    play: (int? id) => container.read(_playingTrackProvider.notifier).play(id),
  );
}

Future<void> _openSongMenu(
  BuildContext context, {
  bool followsPlaying = false,
}) => openMenu(
  context,
  (_, e) async => buildSongMenu(
    SongMenuData(
      info: trackInfo(),
      links: trackLinks(),
      favorite: false,
      selected: false,
      openLyrics: (ctx) => showLyricsForTrack(
        ctx,
        const TrackId(1),
        followsPlaying: followsPlaying,
        stacked: true,
      ),
    ),
    const MenuOrigin.list(),
    e,
  ),
);

void main() {
  testWidgets(
    '14: song menu Lyrics source stacks modal over receding menu and closes back to menu',
    (tester) async {
      final host = await _pumpHost(tester);
      unawaited(_openSongMenu(host.context));
      await pumpMenu(tester);

      final sheets = find.byType(BottomSheet);
      expect(sheets, findsOneWidget);
      final menuBefore = tester.getRect(sheets.first);

      await tester.tap(find.text('Lyrics source'));
      await tester.pumpAndSettle();

      // Lyrics modal opens stacked over the song menu; menu recedes to 0.9.
      expect(sheets, findsNWidgets(2));
      expect(find.byType(MenuHeaderView), findsOneWidget);
      expect(find.byType(LyricsForTrackBody), findsOneWidget);
      final receded = tester.getRect(sheets.first);
      final childRect = tester.getRect(sheets.last);
      expect(
        receded.width,
        closeTo(menuBefore.width * KModal.sheetRecedeScale, 0.5),
      );
      expect(receded.top, closeTo(childRect.top - KModal.sheetPeekHeight, 1.0));

      // Closing lyrics modal returns to menu at scale 1.0.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(sheets, findsOneWidget);
      expect(find.byType(LyricsForTrackBody), findsNothing);
      expect(find.byType(MenuHeaderView), findsOneWidget);
      final restored = tester.getRect(sheets.first);
      expect(restored.width, closeTo(menuBefore.width, 0.5));
      expect(restored.top, closeTo(menuBefore.top, 0.5));
    },
  );

  testWidgets(
    '15: lyrics modal from menu -> Find lyrics online keeps menu receded; <- returns to modal, Back returns to menu, Use closes both',
    (tester) async {
      final host = await _pumpHost(tester);
      unawaited(_openSongMenu(host.context));
      await pumpMenu(tester);

      final sheets = find.byType(BottomSheet);
      final menuBefore = tester.getRect(sheets.first);

      await tester.tap(find.text('Lyrics source'));
      await tester.pumpAndSettle();
      expect(sheets, findsNWidgets(2));
      void expectMenuContinuouslyReceded() {
        expect(
          tester.getRect(sheets.first).width,
          closeTo(menuBefore.width * KModal.sheetRecedeScale, 0.5),
        );
        final opacity = tester.widget<Opacity>(
          find.ancestor(of: sheets.first, matching: find.byType(Opacity)).first,
        );
        expect(opacity.opacity, 1.0);
      }

      expectMenuContinuouslyReceded();

      // Tap "Find lyrics online…": picker animates in replacing lyrics modal,
      // menu stays continuously receded without flickering or jumping in 1 frame.
      final menuTopBeforeReplace = tester.getRect(sheets.first).top;
      await tester.tap(find.text('Find lyrics online…'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 30));
      expectMenuContinuouslyReceded();
      final pickerSheetMid = find
          .ancestor(
            of: find.byType(LyricsPickerHost),
            matching: find.byType(BottomSheet),
          )
          .first;
      final pickerTopMid = tester.getRect(pickerSheetMid).top;
      final menuTopMid = tester.getRect(sheets.first).top;
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 30));
        expectMenuContinuouslyReceded();
      }
      await settle(tester);

      expect(sheets, findsNWidgets(2));
      expect(find.byType(LyricsPickerHost), findsOneWidget);
      expect(find.byType(LyricsForTrackBody), findsNothing);
      expect(find.byType(MenuHeaderView), findsOneWidget);
      expectMenuContinuouslyReceded();
      final pickerTopSettled = tester.getRect(sheets.last).top;
      final menuTopSettled = tester.getRect(sheets.first).top;
      // Incoming picker must animate in rather than snapping immediately.
      expect(pickerTopMid, greaterThan(pickerTopSettled + 10));
      // Menu moves smoothly toward its new peek top rather than jumping in 1 frame.
      expect(menuTopMid, greaterThan(menuTopSettled + 10));
      expect(menuTopMid, lessThan(menuTopBeforeReplace));

      // Tapping ← in picker animates "Lyrics for this song" back in without
      // un-receding the menu.
      await tester.tap(find.byIcon(KIcons.back));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 30));
      expectMenuContinuouslyReceded();
      final modalSheetMid = find
          .ancestor(
            of: find.byType(LyricsForTrackBody),
            matching: find.byType(BottomSheet),
          )
          .first;
      final modalTopMid = tester.getRect(modalSheetMid).top;
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 30));
        expectMenuContinuouslyReceded();
      }
      await tester.pumpAndSettle();

      expect(sheets, findsNWidgets(2));
      expect(find.byType(LyricsForTrackBody), findsOneWidget);
      expect(find.byType(LyricsPickerHost), findsNothing);
      final modalTopSettled = tester.getRect(sheets.last).top;
      expect(modalTopMid, greaterThan(modalTopSettled + 10));

      // Open picker again, then press system Back -> returns to menu!
      await tester.tap(find.text('Find lyrics online…'));
      await settle(tester);
      expect(find.byType(LyricsPickerHost), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(sheets, findsOneWidget);
      expect(find.byType(LyricsPickerHost), findsNothing);
      expect(find.byType(LyricsForTrackBody), findsNothing);
      expect(find.byType(MenuHeaderView), findsOneWidget);
      expect(
        tester.getRect(sheets.first).width,
        closeTo(menuBefore.width, 0.5),
      );

      // Open picker once more and pick "Use these lyrics" -> saves & closes
      // both picker and menu (same outcome relative to library screen).
      await tester.tap(find.text('Lyrics source'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Find lyrics online…'));
      await settle(tester);
      await tester.tap(find.text('Found Song'));
      await settle(tester);
      await tester.tap(find.text('Use these lyrics'));
      await tester.pumpAndSettle();

      expect(host.online.calls, ['keep:1:lrclib:r1:LRCLIB']);
      expect(sheets, findsNothing);
      expect(find.byType(MenuHeaderView), findsNothing);
      expect(find.text('library screen'), findsOneWidget);
    },
  );

  testWidgets(
    '15b: K2 interrupting picker entry at 120 ms with <- glides parent menu without jumping',
    (tester) async {
      final host = await _pumpHost(tester);
      unawaited(_openSongMenu(host.context));
      await pumpMenu(tester);

      final sheets = find.byType(BottomSheet);
      final menuBefore = tester.getRect(sheets.first);

      await tester.tap(find.text('Lyrics source'));
      await tester.pumpAndSettle();
      expect(sheets, findsNWidgets(2));
      final menuTopAtModal = tester.getRect(sheets.first).top;

      // Start Find online, then interrupt at 120 ms into picker entry.
      await tester.tap(find.text('Find lyrics online…'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.byType(LyricsPickerHost), findsOneWidget);

      final menuRectBefore = tester.getRect(sheets.first);
      expect(menuRectBefore.top, lessThan(menuTopAtModal - 10));
      expect(
        menuRectBefore.width,
        closeTo(menuBefore.width * KModal.sheetRecedeScale, 0.5),
      );

      // Tap <- on the entering picker; handoff must preserve parent geometry.
      await tester.tap(find.byIcon(KIcons.back));
      await tester.pump(Duration.zero);

      final menuRectHandoff = tester.getRect(sheets.first);
      expect(menuRectHandoff.top, closeTo(menuRectBefore.top, 1.0));
      expect(menuRectHandoff.width, closeTo(menuRectBefore.width, 0.5));

      var prevTop = menuRectHandoff.top;
      var maxStep = 0.0;
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        final rect = tester.getRect(sheets.first);
        expect(
          rect.width,
          closeTo(menuBefore.width * KModal.sheetRecedeScale, 0.5),
        );
        // Glides smoothly back down toward the modal peek top, never jumps up.
        expect(rect.top, greaterThanOrEqualTo(prevTop - 1.0));
        final step = (rect.top - prevTop).abs();
        if (step > maxStep) maxStep = step;
        prevTop = rect.top;
      }
      await tester.pumpAndSettle();

      expect(maxStep, lessThan(40));
      expect(sheets, findsNWidgets(2));
      expect(find.byType(LyricsForTrackBody), findsOneWidget);
      expect(find.byType(LyricsPickerHost), findsNothing);
      expect(tester.getRect(sheets.first).top, closeTo(menuTopAtModal, 1.0));
      expect(
        tester.getRect(sheets.first).width,
        closeTo(menuBefore.width * KModal.sheetRecedeScale, 0.5),
      );
    },
  );

  testWidgets(
    '15c: K2 interrupting picker entry at 120 ms with system Back glides parent menu back to rest without jumping',
    (tester) async {
      final host = await _pumpHost(tester);
      unawaited(_openSongMenu(host.context));
      await pumpMenu(tester);

      final sheets = find.byType(BottomSheet);
      final menuBefore = tester.getRect(sheets.first);

      await tester.tap(find.text('Lyrics source'));
      await tester.pumpAndSettle();
      expect(sheets, findsNWidgets(2));
      final menuTopAtModal = tester.getRect(sheets.first).top;

      // Start Find online, then press system Back at 120 ms into picker entry.
      await tester.tap(find.text('Find lyrics online…'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.byType(LyricsPickerHost), findsOneWidget);

      final menuRectBefore = tester.getRect(sheets.first);
      expect(menuRectBefore.top, lessThan(menuTopAtModal - 10));
      expect(
        menuRectBefore.width,
        closeTo(menuBefore.width * KModal.sheetRecedeScale, 0.5),
      );

      await tester.binding.handlePopRoute();
      await tester.pump(Duration.zero);

      final menuRectHandoff = tester.getRect(sheets.first);
      expect(menuRectHandoff.top, closeTo(menuRectBefore.top, 1.0));
      expect(menuRectHandoff.width, closeTo(menuRectBefore.width, 0.5));

      var prevTop = menuRectHandoff.top;
      var prevWidth = menuRectHandoff.width;
      var maxTopStep = 0.0;
      var maxWidthStep = 0.0;
      var sawIntermediateWidth = false;
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 15));
        final rect = tester.getRect(sheets.first);
        // Never jumps upward or shrinks back down while dismissing.
        expect(rect.top, greaterThanOrEqualTo(prevTop - 1.0));
        expect(rect.width, greaterThanOrEqualTo(prevWidth - 0.5));
        final topStep = (rect.top - prevTop).abs();
        final widthStep = (rect.width - prevWidth).abs();
        if (topStep > maxTopStep) maxTopStep = topStep;
        if (widthStep > maxWidthStep) maxWidthStep = widthStep;
        if (rect.width > menuRectBefore.width + 2 &&
            rect.width < menuBefore.width - 2) {
          sawIntermediateWidth = true;
        }
        prevTop = rect.top;
        prevWidth = rect.width;
      }
      await tester.pumpAndSettle();

      expect(sawIntermediateWidth, isTrue);
      expect(maxTopStep, lessThan(50));
      expect(maxWidthStep, lessThan(10));
      expect(sheets, findsOneWidget);
      expect(find.byType(LyricsPickerHost), findsNothing);
      expect(find.byType(LyricsForTrackBody), findsNothing);
      expect(tester.getRect(sheets.first).top, closeTo(menuBefore.top, 1.0));
      expect(
        tester.getRect(sheets.first).width,
        closeTo(menuBefore.width, 0.5),
      );
    },
  );

  testWidgets(
    '16: tapping LyricsSourceButton in lyrics screen header opens standalone modal with light scrim and no menu route',
    (tester) async {
      await _pumpHost(
        tester,
        homeBody: SafeArea(child: LyricsScreenHeader(onClose: () {})),
      );
      expect(find.byType(LyricsSourceButton), findsOneWidget);

      await tester.tap(find.byType(LyricsSourceButton));
      await tester.pumpAndSettle();

      expect(find.byType(BottomSheet), findsOneWidget);
      expect(find.byType(MenuHeaderView), findsNothing);
      expect(find.byType(LyricsForTrackBody), findsOneWidget);
      final barrier = tester
          .widgetList<ModalBarrier>(find.byType(ModalBarrier))
          .last;
      expect(barrier.color?.a ?? 0, closeTo(KModalScrim.light, 0.01));

      // Standalone picker Back still returns to "Lyrics for this song".
      await tester.tap(find.text('Find lyrics online…'));
      await settle(tester);
      expect(find.byType(LyricsPickerHost), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(LyricsForTrackBody), findsOneWidget);
      expect(find.byType(MenuHeaderView), findsNothing);
    },
  );

  group('C1/m4: late lyrics replacement callbacks never replace menu or cover', () {
    testWidgets('picker <- callback after Back does not replace menu', (
      tester,
    ) async {
      final host = await _pumpHost(tester);
      unawaited(_openSongMenu(host.context));
      await pumpMenu(tester);

      await tester.tap(find.text('Lyrics source'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Find lyrics online…'));
      await settle(tester);
      expect(find.byType(LyricsPickerHost), findsOneWidget);

      // Capture picker's <- callback.
      final backBtn = tester.widget<KIconButton>(
        find.ancestor(
          of: find.byIcon(KIcons.back),
          matching: find.byType(KIconButton),
        ),
      );
      final staleBack = backBtn.onPressed!;

      // System Back pops the picker; invoke captured <- before next frame.
      await tester.binding.handlePopRoute();
      staleBack();
      await tester.pumpAndSettle();

      // Menu must remain intact; replacement modal must not have replaced it.
      expect(find.byType(MenuHeaderView), findsOneWidget);
      expect(find.byType(LyricsForTrackBody), findsNothing);
      expect(find.byType(LyricsPickerHost), findsNothing);
      expect(find.byType(BottomSheet), findsOneWidget);
    });

    testWidgets(
      'picker <- callback while covered does not replace cover and remains usable after',
      (tester) async {
        final host = await _pumpHost(tester);
        unawaited(_openSongMenu(host.context));
        await pumpMenu(tester);

        await tester.tap(find.text('Lyrics source'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Find lyrics online…'));
        await settle(tester);

        final backBtn = tester.widget<KIconButton>(
          find.ancestor(
            of: find.byIcon(KIcons.back),
            matching: find.byType(KIconButton),
          ),
        );
        final capturedBack = backBtn.onPressed!;

        // Push a cover route above picker, then invoke captured <- before pump.
        final nav = Navigator.of(host.context, rootNavigator: true);
        unawaited(
          nav.push(
            RawDialogRoute<void>(
              pageBuilder: (_, _, _) => const Dialog(child: Text('Cover')),
            ),
          ),
        );
        capturedBack();
        await tester.pumpAndSettle();

        // Cover must stay on top; picker must still be below it.
        expect(find.text('Cover'), findsOneWidget);
        expect(find.byType(LyricsForTrackBody), findsNothing);

        // Pop cover: picker is revealed and <- still works cleanly.
        nav.pop();
        await tester.pumpAndSettle();
        expect(find.text('Cover'), findsNothing);
        expect(find.byType(LyricsPickerHost), findsOneWidget);

        await tester.tap(find.byIcon(KIcons.back));
        await tester.pumpAndSettle();
        expect(find.byType(LyricsForTrackBody), findsOneWidget);
        expect(find.byType(MenuHeaderView), findsOneWidget);
      },
    );

    testWidgets('modal Find online callback after Back does not replace menu', (
      tester,
    ) async {
      final host = await _pumpHost(tester);
      unawaited(_openSongMenu(host.context));
      await pumpMenu(tester);

      await tester.tap(find.text('Lyrics source'));
      await tester.pumpAndSettle();
      expect(find.byType(LyricsForTrackBody), findsOneWidget);

      final findOnlineRow = tester.widget<KListRow>(
        find.ancestor(
          of: find.text('Find lyrics online…'),
          matching: find.byType(KListRow),
        ),
      );
      final staleFindOnline = findOnlineRow.onTap!;

      await tester.binding.handlePopRoute();
      staleFindOnline();
      await tester.pumpAndSettle();

      expect(find.byType(MenuHeaderView), findsOneWidget);
      expect(find.byType(LyricsPickerHost), findsNothing);
      expect(find.byType(LyricsForTrackBody), findsNothing);
      expect(find.byType(BottomSheet), findsOneWidget);
    });

    testWidgets(
      'modal Find online callback while covered does not replace cover and remains usable after',
      (tester) async {
        final host = await _pumpHost(tester);
        unawaited(_openSongMenu(host.context));
        await pumpMenu(tester);

        await tester.tap(find.text('Lyrics source'));
        await tester.pumpAndSettle();

        final findOnlineRow = tester.widget<KListRow>(
          find.ancestor(
            of: find.text('Find lyrics online…'),
            matching: find.byType(KListRow),
          ),
        );
        final capturedFindOnline = findOnlineRow.onTap!;

        final nav = Navigator.of(host.context, rootNavigator: true);
        unawaited(
          nav.push(
            RawDialogRoute<void>(
              pageBuilder: (_, _, _) => const Dialog(child: Text('Cover')),
            ),
          ),
        );
        capturedFindOnline();
        await tester.pumpAndSettle();

        expect(find.text('Cover'), findsOneWidget);
        expect(find.byType(LyricsPickerHost), findsNothing);

        nav.pop();
        await tester.pumpAndSettle();
        expect(find.text('Cover'), findsNothing);
        expect(find.byType(LyricsForTrackBody), findsOneWidget);

        await tester.tap(find.text('Find lyrics online…'));
        await settle(tester);
        expect(find.byType(LyricsPickerHost), findsOneWidget);
        expect(find.byType(MenuHeaderView), findsOneWidget);
      },
    );
  });

  group('C7: plugin navigation from stacked lyrics sheets dismisses the menu', () {
    testWidgets(
      'Add online source closes the menu when switching to the settings branch',
      (tester) async {
        final host = await _pumpHost(tester, sources: const []);
        unawaited(_openSongMenu(host.context));
        await pumpMenu(tester);

        await tester.tap(find.text('Lyrics source'));
        await tester.pumpAndSettle();
        expect(find.text('Add an online lyrics source'), findsOneWidget);

        await tester.tap(find.text('Add an online lyrics source'));
        await tester.pumpAndSettle();

        expect(
          host.router.routerDelegate.currentConfiguration.uri.toString(),
          lyricsPluginStoreLocation,
        );
        expect(find.text('plugin store page'), findsOneWidget);
        expect(find.byType(MenuHeaderView), findsNothing);
        expect(find.byType(BottomSheet), findsNothing);
      },
    );

    testWidgets(
      'Open plugin from stacked picker closes the menu when switching branches',
      (tester) async {
        final script = SearchScript()
          ..enabled = ['lrclib']
          ..answers['*'] = {
            'lrclib': const SourceSearch(SourceSearchPhase.needsConfig),
          };
        final host = await _pumpHost(tester, script: script);
        unawaited(_openSongMenu(host.context));
        await pumpMenu(tester);

        await tester.tap(find.text('Lyrics source'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Find lyrics online…'));
        await settle(tester);

        expect(find.text('Open plugin page'), findsOneWidget);
        await tester.tap(find.text('Open plugin page'));
        await tester.pumpAndSettle();

        expect(
          host.router.routerDelegate.currentConfiguration.uri.toString(),
          pluginPageLocation('lrclib', section: pluginPageConfigSection),
        );
        expect(find.text('plugin page lrclib'), findsOneWidget);
        expect(find.byType(MenuHeaderView), findsNothing);
        expect(find.byType(BottomSheet), findsNothing);
      },
    );

    testWidgets(
      'Song Info -> More -> Lyrics source -> Add online source removes Song Info and reveals plugin store',
      (tester) async {
        final db = openTestDb();
        addTearDown(db.close);
        final trackId = await tester.runAsync(() async {
          final src = await addSource(db);
          return addTrack(db, src, locator: 'song.mp3', title: 'Song');
        });
        final info = trackInfo(id: trackId!, title: 'Song');
        final host = await _pumpHost(
          tester,
          sources: const [],
          extraOverrides: [
            appDatabaseProvider.overrideWithValue(db),
            extensionRegistryProvider.overrideWithValue(ExtensionRegistry()),
            songLyricsEntryProvider.overrideWithValue(const LyricsSongEntry()),
          ],
        );

        unawaited(openSongInfo(host.context, info));
        await tester.pumpAndSettle();
        expect(find.byType(KOverlayPageScope), findsOneWidget);

        await tester.tap(
          find.descendant(
            of: find.byType(KOverlayPageScope),
            matching: find.byIcon(KIcons.moreVert),
          ),
        );
        await pumpMenu(tester);

        await tester.tap(find.text('Lyrics source'));
        await tester.pumpAndSettle();
        expect(find.text('Add an online lyrics source'), findsOneWidget);

        await tester.tap(find.text('Add an online lyrics source'));
        await tester.pumpAndSettle();

        expect(
          host.router.routerDelegate.currentConfiguration.uri.toString(),
          lyricsPluginStoreLocation,
        );
        expect(find.byType(KOverlayPageScope), findsNothing);
        expect(find.byType(MenuHeaderView), findsNothing);
        expect(find.byType(BottomSheet), findsNothing);
        expect(find.text('plugin store page').hitTestable(), findsOneWidget);
      },
    );

    testWidgets(
      'Song Info -> More -> Lyrics source -> Open plugin page removes Song Info and reveals plugin page',
      (tester) async {
        final db = openTestDb();
        addTearDown(db.close);
        final trackId = await tester.runAsync(() async {
          final src = await addSource(db);
          return addTrack(db, src, locator: 'song.mp3', title: 'Song');
        });
        final info = trackInfo(id: trackId!, title: 'Song');
        final script = SearchScript()
          ..enabled = ['lrclib']
          ..answers['*'] = {
            'lrclib': const SourceSearch(SourceSearchPhase.needsConfig),
          };
        final host = await _pumpHost(
          tester,
          script: script,
          extraOverrides: [
            appDatabaseProvider.overrideWithValue(db),
            extensionRegistryProvider.overrideWithValue(ExtensionRegistry()),
            songLyricsEntryProvider.overrideWithValue(const LyricsSongEntry()),
          ],
        );

        unawaited(openSongInfo(host.context, info));
        await tester.pumpAndSettle();
        expect(find.byType(KOverlayPageScope), findsOneWidget);

        await tester.tap(
          find.descendant(
            of: find.byType(KOverlayPageScope),
            matching: find.byIcon(KIcons.moreVert),
          ),
        );
        await pumpMenu(tester);

        await tester.tap(find.text('Lyrics source'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Find lyrics online…'));
        await settle(tester);

        expect(find.text('Open plugin page'), findsOneWidget);
        await tester.tap(find.text('Open plugin page'));
        await tester.pumpAndSettle();

        expect(
          host.router.routerDelegate.currentConfiguration.uri.toString(),
          pluginPageLocation('lrclib', section: pluginPageConfigSection),
        );
        expect(find.byType(KOverlayPageScope), findsNothing);
        expect(find.byType(MenuHeaderView), findsNothing);
        expect(find.byType(BottomSheet), findsNothing);
        expect(find.text('plugin page lrclib').hitTestable(), findsOneWidget);
      },
    );

    testWidgets(
      'Song Info -> More -> Lyrics source -> Use these lyrics keeps Song Info open (beforeNavigate not called)',
      (tester) async {
        final db = openTestDb();
        addTearDown(db.close);
        final trackId = await tester.runAsync(() async {
          final src = await addSource(db);
          return addTrack(db, src, locator: 'song.mp3', title: 'Song');
        });
        final info = trackInfo(id: trackId!, title: 'Song');
        final host = await _pumpHost(
          tester,
          extraOverrides: [
            appDatabaseProvider.overrideWithValue(db),
            extensionRegistryProvider.overrideWithValue(ExtensionRegistry()),
            songLyricsEntryProvider.overrideWithValue(const LyricsSongEntry()),
          ],
        );

        unawaited(openSongInfo(host.context, info));
        await tester.pumpAndSettle();
        expect(find.byType(KOverlayPageScope), findsOneWidget);

        await tester.tap(
          find.descendant(
            of: find.byType(KOverlayPageScope),
            matching: find.byIcon(KIcons.moreVert),
          ),
        );
        await pumpMenu(tester);

        await tester.tap(find.text('Lyrics source'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Find lyrics online…'));
        await settle(tester);
        await tester.tap(find.text('Found Song'));
        await settle(tester);
        await tester.tap(find.text('Use these lyrics'));
        await settle(tester);

        // Picker and menu closed, but Song Info stays visible underneath.
        expect(find.byType(LyricsPickerHost), findsNothing);
        expect(find.byType(MenuHeaderView), findsNothing);
        expect(find.byType(KOverlayPageScope), findsOneWidget);
      },
    );
  });

  group('C8: track switch during stacked replacement closes old track', () {
    testWidgets(
      'track switch between Find online and picker first frame closes picker',
      (tester) async {
        final host = await _pumpHost(tester);
        unawaited(_openSongMenu(host.context, followsPlaying: true));
        await pumpMenu(tester);

        await tester.tap(find.text('Lyrics source'));
        await tester.pumpAndSettle();
        expect(find.byType(LyricsForTrackBody), findsOneWidget);

        // Invoke Find online and switch playing track BEFORE picker mounts.
        final findOnlineRow = tester.widget<KListRow>(
          find.ancestor(
            of: find.text('Find lyrics online…'),
            matching: find.byType(KListRow),
          ),
        );
        findOnlineRow.onTap!();
        host.play(2);
        await tester.pumpAndSettle();

        expect(find.byType(LyricsPickerHost), findsNothing);
        expect(find.byType(LyricsForTrackBody), findsNothing);
      },
    );

    testWidgets(
      'track switch between picker <- and modal first frame closes modal',
      (tester) async {
        final host = await _pumpHost(tester);
        unawaited(_openSongMenu(host.context, followsPlaying: true));
        await pumpMenu(tester);

        await tester.tap(find.text('Lyrics source'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Find lyrics online…'));
        await settle(tester);
        expect(find.byType(LyricsPickerHost), findsOneWidget);

        final backBtn = tester.widget<KIconButton>(
          find.ancestor(
            of: find.byIcon(KIcons.back),
            matching: find.byType(KIconButton),
          ),
        );
        backBtn.onPressed!();
        host.play(2);
        await tester.pumpAndSettle();

        expect(find.byType(LyricsForTrackBody), findsNothing);
        expect(find.byType(LyricsPickerHost), findsNothing);
      },
    );

    testWidgets(
      'm1: track change while stacked picker is open closes both picker and menu',
      (tester) async {
        final host = await _pumpHost(tester);
        unawaited(_openSongMenu(host.context, followsPlaying: true));
        await pumpMenu(tester);

        await tester.tap(find.text('Lyrics source'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Find lyrics online…'));
        await settle(tester);
        expect(find.byType(LyricsPickerHost), findsOneWidget);
        expect(find.byType(MenuHeaderView), findsOneWidget);

        host.play(2);
        await tester.pumpAndSettle();

        expect(find.byType(LyricsPickerHost), findsNothing);
        expect(find.byType(LyricsForTrackBody), findsNothing);
        expect(find.byType(MenuHeaderView), findsNothing);
        expect(find.byType(BottomSheet), findsNothing);
      },
    );

    testWidgets(
      'no-pump Find online replacement followed by immediate pop throws no disposed-notifier error and completes once',
      (tester) async {
        final host = await _pumpHost(tester);
        var completions = 0;
        final done = showLyricsForTrack(
          host.context,
          const TrackId(1),
          followsPlaying: true,
          stacked: true,
        ).then((_) => completions++);
        await tester.pumpAndSettle();
        expect(find.byType(LyricsForTrackBody), findsOneWidget);

        final findOnlineRow = tester.widget<KListRow>(
          find.ancestor(
            of: find.text('Find lyrics online…'),
            matching: find.byType(KListRow),
          ),
        );
        final nav = Navigator.of(host.context, rootNavigator: true);
        findOnlineRow.onTap!();
        nav.pop();
        await tester.idle();

        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 30));
          expect(tester.takeException(), isNull);
        }
        await tester.pumpAndSettle();
        await done;
        expect(completions, 1);
        expect(find.byType(LyricsPickerHost), findsNothing);
        expect(find.byType(LyricsForTrackBody), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'no-pump picker <- replacement followed by immediate pop throws no disposed-notifier error and completes once',
      (tester) async {
        final host = await _pumpHost(tester);
        var completions = 0;
        final done = showLyricsForTrack(
          host.context,
          const TrackId(1),
          followsPlaying: true,
          stacked: true,
        ).then((_) => completions++);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Find lyrics online…'));
        await settle(tester);
        expect(find.byType(LyricsPickerHost), findsOneWidget);

        final backBtn = tester.widget<KIconButton>(
          find.ancestor(
            of: find.byIcon(KIcons.back),
            matching: find.byType(KIconButton),
          ),
        );
        final nav = Navigator.of(host.context, rootNavigator: true);
        backBtn.onPressed!();
        nav.pop();
        await tester.idle();

        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 30));
          expect(tester.takeException(), isNull);
        }
        await tester.pumpAndSettle();
        await done;
        expect(completions, 1);
        expect(find.byType(LyricsForTrackBody), findsNothing);
        expect(find.byType(LyricsPickerHost), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'C8: finish closes provider subscription at pop while keeping shared listenable valid through route reversal',
      (tester) async {
        final host = await _pumpHost(tester);
        var completions = 0;
        final done = showLyricsForTrack(
          host.context,
          const TrackId(1),
          followsPlaying: true,
          stacked: true,
        ).then((_) => completions++);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Find lyrics online…'));
        await settle(tester);

        final signal = tester
            .widget<LyricsPickerHost>(find.byType(LyricsPickerHost))
            .trackChanged!;
        final nav = Navigator.of(host.context, rootNavigator: true);
        nav.pop();
        await tester.idle();
        await done;
        expect(completions, 1);

        // Provider subscription stopped at logical completion: switching track
        // now must not flip the signal.
        host.play(2);
        expect(signal.value, isFalse);

        // Route is still reversing in the overlay: listenable must remain valid
        // (no disposed-ChangeNotifier error if a widget attaches/detaches).
        await tester.pump(const Duration(milliseconds: 30));
        expect(find.byType(LyricsPickerHost), findsOneWidget);
        void probe() {}
        expect(() {
          signal.addListener(probe);
          signal.removeListener(probe);
        }, returnsNormally);

        await tester.pumpAndSettle();
        expect(find.byType(LyricsPickerHost), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'explicit preview choice still saves for original track after track switch',
      (tester) async {
        final host = await _pumpHost(tester);
        unawaited(_openSongMenu(host.context, followsPlaying: true));
        await pumpMenu(tester);

        await tester.tap(find.text('Lyrics source'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Find lyrics online…'));
        await settle(tester);
        await tester.tap(find.text('Found Song'));
        await settle(tester);

        // Track changes while preview covers the picker.
        host.play(2);
        await tester.pumpAndSettle();

        // Explicit Use still applies to original track 1.
        await tester.tap(find.text('Use these lyrics'));
        await tester.pumpAndSettle();
        expect(host.online.calls, ['keep:1:lrclib:r1:LRCLIB']);
        expect(find.byType(BottomSheet), findsNothing);
      },
    );
  });

  group('C9: stacked picker fits landscape with keyboard and large text', () {
    for (final textScale in [1.0, 2.0]) {
      testWidgets(
        '800x400 with 24 dp top inset, 160 dp keyboard, ${(textScale * 100).round()}% text: no overflow, 24 dp peek, search and results reachable',
        (tester) async {
          final host = await _pumpHost(
            tester,
            size: const Size(800, 400),
            topInset: 24,
            textScale: textScale,
          );
          unawaited(_openSongMenu(host.context));
          await pumpMenu(tester);

          await tester.ensureVisible(find.text('Lyrics source'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Lyrics source'));
          await tester.pumpAndSettle();
          await tester.ensureVisible(find.text('Find lyrics online…'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Find lyrics online…'));
          await settle(tester);

          // Raise the 160 dp software keyboard while the stacked picker is open.
          tester.view.viewInsets = const FakeViewPadding(bottom: 160);
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          final sheets = find.byType(BottomSheet);
          expect(sheets, findsNWidgets(2));
          final parentRect = tester.getRect(sheets.first);
          final pickerRect = tester.getRect(sheets.last);
          expect(
            parentRect.top,
            closeTo(pickerRect.top - KModal.sheetPeekHeight, 1.0),
          );

          // Search field is present and reachable.
          expect(find.byType(KFilterField), findsOneWidget);

          // Scroll result into view and verify it is reachable while keyboard is up.
          final resultFinder = find.text('Found Song');
          await tester.scrollUntilVisible(
            resultFinder,
            80,
            scrollable: find
                .descendant(
                  of: find.byType(LyricsPickerHost),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          await tester.pumpAndSettle();
          expect(resultFinder.hitTestable(), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        '800x400 with 24 dp top inset, 160 dp keyboard, ${(textScale * 100).round()}% text, all sources off: no intrinsic crash and search-off button reachable',
        (tester) async {
          final script = SearchScript()
            ..enabled = []
            ..disabledAnswers['lrclib'] = results([
              candidate('lrclib', 'off1', title: 'Off Song'),
            ])
            ..disabledAnswers['netease'] = results([
              candidate('netease', 'off2', title: 'Off Song 2'),
            ]);
          final host = await _pumpHost(
            tester,
            size: const Size(800, 400),
            topInset: 24,
            textScale: textScale,
            sources: [
              lyricsSource('lrclib', name: 'LRCLIB', enabled: false),
              lyricsSource('netease', name: 'NetEase', enabled: false),
            ],
            script: script,
          );
          unawaited(_openSongMenu(host.context));
          await pumpMenu(tester);

          await tester.ensureVisible(find.text('Lyrics source'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Lyrics source'));
          await tester.pumpAndSettle();
          await tester.ensureVisible(find.text('Find lyrics online…'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Find lyrics online…'));
          await settle(tester);

          tester.view.viewInsets = const FakeViewPadding(bottom: 160);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          final actionFinder = find.text('Search 2 sources that are off');
          await tester.scrollUntilVisible(
            actionFinder,
            80,
            scrollable: find
                .descendant(
                  of: find.byType(LyricsPickerHost),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          await tester.pumpAndSettle();
          expect(actionFinder.hitTestable(), findsOneWidget);
          await tester.tap(actionFinder);
          await settle(tester);
          expect(script.askedOff, [
            {'lrclib', 'netease'},
          ]);
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets(
      'I1: landscape keyboard flip preserves search field text and focus in both directions',
      (tester) async {
        final host = await _pumpHost(
          tester,
          size: const Size(800, 400),
          topInset: 24,
        );
        unawaited(_openSongMenu(host.context));
        await pumpMenu(tester);

        await tester.ensureVisible(find.text('Lyrics source'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Lyrics source'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Find lyrics online…'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Find lyrics online…'));
        await settle(tester);

        final scrollForm = find.descendant(
          of: find.byType(KSheetPinnedLayout),
          matching: find.byType(CustomScrollView),
        );
        expect(scrollForm, findsNothing);

        // Focus search field and type text before raising the keyboard.
        final field = find.byType(TextField);
        await tester.tap(field);
        await tester.enterText(field, 'abc');
        await tester.pump();

        EditableText editable() =>
            tester.widget<EditableText>(find.byType(EditableText));
        expect(editable().focusNode.hasFocus, isTrue);
        expect(editable().controller.text, 'abc');

        // Raising the 160 dp keyboard crosses the threshold into scroll form.
        tester.view.viewInsets = const FakeViewPadding(bottom: 160);
        await tester.pumpAndSettle();
        expect(scrollForm, findsOneWidget);
        expect(editable().focusNode.hasFocus, isTrue);
        expect(editable().controller.text, 'abc');

        // Hiding the keyboard crosses back into pinned form.
        tester.view.viewInsets = FakeViewPadding.zero;
        await tester.pumpAndSettle();
        expect(scrollForm, findsNothing);
        expect(editable().focusNode.hasFocus, isTrue);
        expect(editable().controller.text, 'abc');
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'K3: crossing pin threshold by hiding or showing keyboard preserves last match visibility',
      (tester) async {
        final script = SearchScript()
          ..enabled = ['lrclib']
          ..answers['*'] = {
            'lrclib': results([
              for (var i = 0; i < 20; i++)
                candidate('lrclib', 'r$i', title: 'Match $i'),
            ]),
          };
        final host = await _pumpHost(
          tester,
          size: const Size(800, 400),
          topInset: 24,
          script: script,
        );
        unawaited(_openSongMenu(host.context));
        await pumpMenu(tester);

        await tester.ensureVisible(find.text('Lyrics source'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Lyrics source'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Find lyrics online…'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Find lyrics online…'));
        await settle(tester);

        final scrollForm = find.descendant(
          of: find.byType(KSheetPinnedLayout),
          matching: find.byType(CustomScrollView),
        );

        // Open keyboard -> unpinned scroll form, scroll to the last match.
        tester.view.viewInsets = const FakeViewPadding(bottom: 160);
        await tester.pumpAndSettle();
        expect(scrollForm, findsOneWidget);

        final lastMatch = find.text('Match 19');
        await tester.scrollUntilVisible(
          lastMatch,
          120,
          scrollable: find
              .descendant(
                of: find.byType(LyricsPickerHost),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.pumpAndSettle();
        expect(lastMatch.hitTestable(), findsOneWidget);

        // Hide keyboard -> crosses to pinned form; last match stays visible
        // without scrolling a second time.
        tester.view.viewInsets = FakeViewPadding.zero;
        await tester.pumpAndSettle();
        expect(scrollForm, findsNothing);
        expect(lastMatch.hitTestable(), findsOneWidget);

        // Re-open keyboard -> crosses back to unpinned form; last match stays
        // visible without scrolling a second time.
        tester.view.viewInsets = const FakeViewPadding(bottom: 160);
        await tester.pumpAndSettle();
        expect(scrollForm, findsOneWidget);
        expect(lastMatch.hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'm3: portrait 200% text with keyboard stays pinned without oscillating when header + search + one row fit',
      (tester) async {
        final host = await _pumpHost(
          tester,
          size: const Size(390, 851),
          topInset: 24,
          textScale: 2.0,
        );
        unawaited(_openSongMenu(host.context));
        await pumpMenu(tester);

        await tester.ensureVisible(find.text('Lyrics source'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Lyrics source'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Find lyrics online…'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Find lyrics online…'));
        await settle(tester);

        final scrollForm = find.descendant(
          of: find.byType(KSheetPinnedLayout),
          matching: find.byType(CustomScrollView),
        );
        expect(scrollForm, findsNothing);

        // Raise a portrait phone keyboard (300 dp) at 200% text: header +
        // search bar + at least one result row still fit, so the layout must
        // stay pinned and never oscillate across frames.
        tester.view.viewInsets = const FakeViewPadding(bottom: 300);
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 20));
          expect(scrollForm, findsNothing);
          expect(tester.takeException(), isNull);
        }
        await tester.pumpAndSettle();
        expect(scrollForm, findsNothing);
        expect(find.text('Found Song').hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  testWidgets(
    'K2/C1: invoking Find lyrics online mid-entry finishes picker animation at full height with 24 dp peek',
    (tester) async {
      final host = await _pumpHost(tester, topInset: 24);
      unawaited(_openSongMenu(host.context));
      await pumpMenu(tester);

      await tester.tap(find.text('Lyrics source'));
      await tester.pump();
      // Stop halfway through the lyrics modal's entry animation.
      await tester.pump(const Duration(milliseconds: 120));
      final modalRoute = ModalRoute.of(
        tester.element(find.byType(LyricsForTrackBody)),
      )!;
      expect(modalRoute.animation!.value, greaterThan(0.1));
      expect(modalRoute.animation!.value, lessThan(0.95));

      // Invoke "Find lyrics online…" directly while the sheet is mid-entry.
      final findOnline = tester.widget<LyricsForTrackBody>(
        find.byType(LyricsForTrackBody),
      );
      findOnline.onFindOnline!();
      await settle(tester);

      expect(find.byType(LyricsPickerHost), findsOneWidget);
      expect(find.byType(LyricsForTrackBody), findsNothing);
      final pickerRoute = ModalRoute.of(
        tester.element(find.byType(LyricsPickerHost)),
      )!;
      expect(pickerRoute.animation!.value, 1.0);
      final sheets = find.byType(BottomSheet);
      expect(sheets, findsNWidgets(2));
      final parentRect = tester.getRect(sheets.first);
      final pickerRect = tester.getRect(sheets.last);
      // Full stacked picker height: 800 - 24 (top) - 6 (gap) - 24 (peek) = 746.
      expect(pickerRect.height, closeTo(746, 2.0));
      expect(
        parentRect.top,
        closeTo(pickerRect.top - KModal.sheetPeekHeight, 1.0),
      );
    },
  );

  testWidgets(
    'K2/C1: reduced motion replaces lyrics modal with picker immediately',
    (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final host = await _pumpHost(tester, topInset: 24);
      unawaited(_openSongMenu(host.context));
      await pumpMenu(tester);

      await tester.tap(find.text('Lyrics source'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Find lyrics online…'));
      await tester.pump();
      await tester.pump();

      expect(find.byType(LyricsPickerHost), findsOneWidget);
      final pickerRoute = ModalRoute.of(
        tester.element(find.byType(LyricsPickerHost)),
      )!;
      expect(pickerRoute.animation!.value, 1.0);
      await settle(tester);
    },
  );

  testWidgets(
    'm7: tapping Settings gear in stacked lyrics modal closes menu and opens Lyrics settings',
    (tester) async {
      final host = await _pumpHost(tester);
      unawaited(_openSongMenu(host.context));
      await pumpMenu(tester);

      await tester.tap(find.text('Lyrics source'));
      await tester.pumpAndSettle();
      expect(find.byType(LyricsForTrackBody), findsOneWidget);
      expect(find.byType(MenuHeaderView), findsOneWidget);

      await tester.tap(find.byIcon(KIcons.settings));
      await tester.pumpAndSettle();

      expect(
        host.router.routerDelegate.currentConfiguration.uri.toString(),
        lyricsSettingsLocation,
      );
      expect(find.text('lyrics settings page'), findsOneWidget);
      expect(find.byType(LyricsForTrackBody), findsNothing);
      expect(find.byType(MenuHeaderView), findsNothing);
      expect(find.byType(BottomSheet), findsNothing);
    },
  );
}
