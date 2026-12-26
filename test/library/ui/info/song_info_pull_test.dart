import 'dart:async';
import 'dart:ui' show SemanticsAction, SemanticsFlag;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/library/ui/info/song_info_skeleton.dart';
import 'package:hilody/src/library/ui/info/song_info_view.dart';
import 'package:hilody/src/library/ui/songs/song_tile.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/lyrics_extension.dart';
import 'package:hilody/src/lyrics/state/online/playing_source_provider.dart';
import 'package:hilody/src/lyrics/state/stored_track_lyrics_provider.dart';
import 'package:hilody/src/lyrics/state/track_lyrics_providers.dart';
import 'package:hilody/src/lyrics/ui/song_info/full_lyrics_lines.dart';
import 'package:hilody/src/platform/state/file_manager_provider.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../lyrics/ui/song_info/song_info_lyrics_host.dart'
    show facts, openLabel, synced;
import '../menus/menu_fakes.dart';
import '../menus/menu_pump.dart';
import '../support/detail_fixture.dart';
import '../support/library_harness.dart';
import '../support/ui_harness.dart';
import 'song_info_fixtures.dart';
import 'song_info_harness.dart';

const _phones = TargetPlatformVariant({
  TargetPlatform.android,
  TargetPlatform.iOS,
});
const _phone = Size(390, 844);
const _distance = KPanelFeel.commitDistance + 1;
Finder get _page => find.byType(KOverlayPageScope);

ScrollPosition _position(WidgetTester tester) => tester
    .state<ScrollableState>(
      find.descendant(of: _page, matching: find.byType(Scrollable)).first,
    )
    .position;

Future<void> _pull(
  WidgetTester tester,
  Finder from, {
  double scrolled = 0,
}) async {
  final finger = await tester.startGesture(tester.getCenter(from));
  await finger.moveBy(const Offset(0, 30));
  await tester.pump();
  await finger.moveBy(Offset(0, scrolled + _distance));
  await tester.pump();
  expect(
    tester.getTopLeft(_page.last).dy,
    greaterThanOrEqualTo(KPanelFeel.commitDistance),
  );
  await finger.up();
  await tester.pumpAndSettle();
}

void main() {
  for (final state in ['loading', 'gone', 'error', 'short song']) {
    testWidgets('pull from the body closes Song info while showing $state', (
      tester,
    ) async {
      final h = await pumpInfo(tester, size: const Size(390, 1600));
      final Finder body;
      switch (state) {
        case 'loading':
          body = find.byType(SongInfoSkeleton);
        case 'gone':
          h.details.add(null);
          body = find.text('This is no longer in your library.');
        case 'error':
          h.details.addError(StateError('read failed'));
          body = find.text('Could not read the song info');
        default:
          h.details.add(bareDetails(id: 7));
          body = find.byType(ListView);
      }
      // Not pumpAndSettle: the other states share these two pumps.
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byIcon(KIcons.collapse), findsOneWidget);
      expect(find.text('open'), findsNothing);
      if (state == 'short song') expect(_position(tester).maxScrollExtent, 0);
      await _pull(tester, body);
      expect(_page, findsNothing);
      expect(find.text('open'), findsOneWidget);
    }, variant: _phones);
  }

  testWidgets('a list of three song rows hands the drag to the page', (
    tester,
  ) async {
    // Even a bare file has fixed play statistics. Exercise exactly three
    // rows in the same overlay without changing which fields the app shows.
    await pumpInfo(tester, openIt: false, size: _phone);
    unawaited(
      showKOverlayPage<void>(
        tester.element(find.text('open')),
        title: 'Song info',
        builder: (_) => ListView(
          children: const [
            KInfoRow(label: 'Title', value: 'Blue'),
            KInfoRow(label: 'Artist', value: 'Zed'),
            KInfoRow(label: 'Duration', value: '1:00'),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(_position(tester).maxScrollExtent, 0);
    await _pull(tester, find.byType(KInfoRow).at(1));
    expect(_page, findsNothing);
  }, variant: _phones);

  testWidgets('one drag scrolls to the top and pulls Song info closed', (
    tester,
  ) async {
    await pumpInfo(tester, initial: fullDetails(), size: _phone);
    await tester.pumpAndSettle();
    _position(tester).jumpTo(200);
    await tester.pump();
    await _pull(tester, find.byType(ListView), scrolled: 200);
    expect(_page, findsNothing);
  }, variant: _phones);

  testWidgets('the status bar scrolls the Song info list to the top', (
    tester,
  ) async {
    tester.view.padding = const FakeViewPadding(top: 44);
    await pumpInfo(tester, initial: fullDetails(), size: _phone);
    await tester.pumpAndSettle();
    _position(tester).jumpTo(200);
    await tester.pump();
    expect(_position(tester).pixels, 200);
    tester.state<ScaffoldState>(find.byType(Scaffold)).handleStatusBarTap();
    await tester.pumpAndSettle();
    expect(_position(tester).pixels, 0);
  }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));

  testWidgets('the named Song info route handles semantics dismiss', (
    tester,
  ) async {
    await pumpInfo(tester, initial: bareDetails(id: 7), size: _phone);
    await tester.pumpAndSettle();
    final node = find.semantics
        .byFlag(SemanticsFlag.namesRoute)
        .evaluate()
        .singleWhere((node) => node.getSemanticsData().label == 'Song info');
    expect(node.getSemanticsData().hasAction(SemanticsAction.dismiss), isTrue);
    tester
        .renderObject(_page)
        .owner!
        .semanticsOwner!
        .performAction(node.id, SemanticsAction.dismiss);
    await tester.pumpAndSettle();
    expect(_page, findsNothing);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('mouse pulls only from the header', (tester) async {
    await pumpInfo(tester, initial: bareDetails(id: 7), size: _phone);
    await tester.pumpAndSettle();
    for (final (from, expected) in [
      (find.byType(ListView), findsOneWidget),
      (find.text('Song info'), findsNothing),
    ]) {
      await tester.drag(
        from,
        const Offset(0, _distance),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect(_page, expected);
    }
  });

  testWidgets('menu > info > lyrics takes three pulls, one layer each', (
    tester,
  ) async {
    final h = await pumpLibrary(
      tester,
      initial: '/library/songs',
      height: 1600,
      overrides: [
        fileManagerProvider.overrideWithValue(FakeFileManager()),
        storedTrackLyricsProvider.overrideWith(
          (ref, id) => LyricsShown(synced(3)),
        ),
        lyricsFactsProvider.overrideWith((ref, id) => Stream.value(facts())),
        playingSourceProvider.overrideWith((ref, id) => null),
      ],
    );
    const LyricsExtension().register(
      h.container.read(extensionRegistryProvider),
    );
    await addAlbum(h, 'Blue', 'Zed', tracks: 1);
    await h.settle(tester);
    final sheet = find.byType(BottomSheet);
    await tester.tap(
      find.descendant(
        of: find.byType(SongTile),
        matching: find.byIcon(KIcons.moreVert),
      ),
    );
    await pumpMenu(tester);
    await tester.tap(find.descendant(of: sheet, matching: find.text('Blue 1')));
    await pumpMenu(tester);
    await tester.tap(find.text(openLabel));
    await tester.pumpAndSettle();
    expect(find.byType(SongInfoView), findsNothing);
    expect(find.byIcon(KIcons.collapse), findsOneWidget);
    await _pull(tester, find.byType(FullLyricsLines));
    expect(find.byType(FullLyricsLines), findsNothing);
    expect(find.byType(SongInfoView), findsOneWidget);
    expect(sheet, findsNothing);
    await _pull(tester, find.text('Song info'));
    expect(_page, findsNothing);
    expect(sheet, findsOneWidget);
    final rect = tester.getRect(sheet);
    await tester.dragFrom(
      rect.topCenter + const Offset(0, 8),
      Offset(0, rect.height * .8),
    );
    await tester.pumpAndSettle();
    expect(sheet, findsNothing);
    expect(find.byType(SongTile), findsOneWidget);
    await unmountApp(tester);
  }, variant: _phones);
}
