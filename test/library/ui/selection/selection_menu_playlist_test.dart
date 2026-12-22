import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/state/playlists/playlist_providers.dart';
import 'package:hilody/src/library/ui/songs/song_tile.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/icon_button_finders.dart';
import '../add_to_playlist/support/flow_harness.dart'
    show answerAlready, pressAddAndWaitForQuestion;
import '../add_to_playlist/support/picker_host.dart' show l10nOf;
import '../menus/menu_pump.dart';
import '../support/library_harness.dart';
import '../support/ui_harness.dart';
import 'selection_support.dart';

const _title = '2 songs selected';

/// Two songs selected and a playlist "Road Trip" to add them to.
Future<(LibraryHarness, List<TrackId>)> _selectTwo(
  WidgetTester tester, {
  double width = 390,
}) async {
  final h = await pumpSelection(tester, width: width);
  await tester.runAsync(
    () => h.container
        .read(playlistStoreProvider)
        .createPlaylist(name: 'Road Trip'),
  );
  final ids = (await allIds(h)).take(2).toList();
  h.selection.addRange(ids);
  await h.settle(tester);
  return (h, ids);
}

/// The ⋮ of the panel.
Future<void> _openFromPanel(WidgetTester tester) async {
  await tester.tap(byIconButton('Options for the selection'));
  await pumpMenu(tester);
  expect(find.text(_title), findsOneWidget);
}

Future<void> _openPicker(WidgetTester tester) async {
  await tester.tap(find.text('Playlist'));
  await pumpMenu(tester);
  expect(find.text('Road Trip'), findsOneWidget);
  // Stacked over the menu, not instead of it.
  expect(find.text(_title, skipOffstage: false), findsOneWidget);
}

Future<void> _add(WidgetTester tester) async {
  await tester.tap(find.text('Road Trip'));
  await tester.pump();
  await tester.tap(find.text('Add'));
  await pumpMenu(tester);
}

void main() {
  for (final (name, width) in [('mobile', 390.0), ('desktop', 1280.0)]) {
    testWidgets('$name: Playlist in the menu adds, closes both and ends the '
        'selection', (tester) async {
      final (h, _) = await _selectTwo(tester, width: width);
      await _openFromPanel(tester);
      await _openPicker(tester);
      await _add(tester);
      expect(find.text('Road Trip'), findsNothing);
      expect(find.text(_title), findsNothing);
      expect(h.selected.isEmpty, isTrue);
      await unmountApp(tester);
    });

    testWidgets('$name: backing out of the picker returns to the menu', (
      tester,
    ) async {
      final (h, ids) = await _selectTwo(tester, width: width);
      await _openFromPanel(tester);
      await _openPicker(tester);
      if (width > 1000) {
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      } else {
        await tester.binding.handlePopRoute();
      }
      await pumpMenu(tester);
      expect(find.text('Road Trip'), findsNothing);
      expect(find.text(_title), findsOneWidget);
      expect(h.selected.ids, ids);
      await unmountApp(tester);
    });
  }

  for (final (name, open) in [
    (
      'right click',
      (WidgetTester tester) => tester.tap(
        find.byType(SongTile).first,
        buttons: kSecondaryMouseButton,
        kind: PointerDeviceKind.mouse,
      ),
    ),
    (
      'the Menu key',
      (WidgetTester tester) async {
        Focus.of(
          tester.element(
            find
                .descendant(
                  of: find.byType(SongTile).first,
                  matching: find.text('Album 1 1'),
                )
                .first,
          ),
        ).requestFocus();
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
      },
    ),
  ]) {
    testWidgets('desktop: the menu opened by $name adds too', (tester) async {
      final (h, _) = await _selectTwo(tester, width: 1280);
      await open(tester);
      await pumpMenu(tester);
      expect(find.text(_title), findsOneWidget);
      await _openPicker(tester);
      await _add(tester);
      expect(find.text(_title), findsNothing);
      expect(h.selected.isEmpty, isTrue);
      await unmountApp(tester);
    });
  }

  testWidgets('nothing new added keeps the selection', (tester) async {
    final (h, ids) = await _selectTwo(tester);
    final store = h.container.read(playlistStoreProvider);
    await tester.runAsync(() async {
      final uid = (await store.watchSummaries().first).playlists.single.uid;
      await store.addToPlaylists(playlistUids: [uid], tracks: ids);
    });
    await h.settle(tester);
    await _openFromPanel(tester);
    await _openPicker(tester);
    await tester.tap(find.text('Road Trip'));
    await tester.pump();
    // The question's spinner never settles: wait for its title instead.
    await pressAddAndWaitForQuestion(tester);
    final en = l10nOf('en');
    await answerAlready(tester, en, en.playlistAlreadySkip);
    await pumpMenu(tester);
    expect(h.selected.ids, ids);
    await unmountApp(tester);
  });
}
