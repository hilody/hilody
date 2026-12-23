import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart' hide TrackEdits;
import 'package:hilody/src/library/domain/tags/track_edits.dart';
import 'package:hilody/src/library/ui/menus/open_menu.dart';
import 'package:hilody/src/library/ui/selection/selection_bar.dart';
import 'package:hilody/src/library/ui/selection/selection_row.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/data/track_info_rows.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../database/support/test_db.dart';
import '../../../support/async_settle.dart';
import '../../../support/icon_button_finders.dart';
import '../selection/selection_support.dart';
import '../support/library_harness.dart';

/// One song; plugin songs are remote rows.
Future<int> _song(
  LibraryHarness h,
  String title, {
  String kind = SourceKind.local,
  String status = TrackStatus.present,
  bool inLibrary = true,
  String album = 'Divide',
  bool sourceRemoved = false,
}) async {
  final source = await addSource(h.db, kind: kind, name: 'Source $title');
  if (sourceRemoved) {
    await (h.db.update(h.db.sources)..where((s) => s.id.equals(source))).write(
      const SourcesCompanion(deletedAt: Value(1)),
    );
  }
  final plugin = kind == SourceKind.plugin;
  return h.db
      .into(h.db.tracks)
      .insert(
        TracksCompanion.insert(
          uid: 'uid-$title',
          sourceId: source,
          locator: '$title.mp3',
          relPath: '$title.mp3',
          title: title,
          titleSort: Value(title.toLowerCase()),
          artist: const Value('Ed Sheeran'),
          album: Value(album),
          albumTitleKey: Value(album.toLowerCase()),
          albumArtistKey: const Value('ed sheeran'),
          albumDisplayArtist: const Value('Ed Sheeran'),
          status: Value(plugin ? TrackStatus.remote : status),
          missingSince: Value(status == TrackStatus.missing ? 1 : null),
          inLibrary: Value(plugin && inLibrary ? 1 : 0),
          lib: Value(
            status == TrackStatus.missing || (plugin && !inLibrary) ? 0 : 1,
          ),
          addedAt: 0,
          updatedAt: 0,
        ),
      );
}

BuildContext _root(LibraryHarness h) =>
    h.router.routerDelegate.navigatorKey.currentContext!;

Future<void> _io(WidgetTester tester) =>
    settleIo(tester, rounds: 10, step: const Duration(milliseconds: 100));

/// Opens the menu of song [id] and its Advanced page.
Future<void> _songMenu(WidgetTester tester, LibraryHarness h, int id) async {
  final info = (await pumpFuture(
    tester,
    loadTrackInfos(h.db, [TrackId(id)]),
  )).single;
  unawaited(openSongMenu(_root(h), info));
  await _io(tester);
  await tester.tap(find.text('Advanced'));
  await _io(tester);
}

Future<void> _albumMenu(WidgetTester tester, LibraryHarness h) async {
  unawaited(openAlbumMenu(_root(h), AlbumKey('ed sheeran', 'divide')));
  await _io(tester);
  await tester.tap(find.text('Advanced'));
  await _io(tester);
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder, warnIfMissed: false);
  await _io(tester);
}

final _saveButton = find.widgetWithText(FilledButton, 'Save');

void main() {
  for (final kind in [SourceKind.local, SourceKind.webdav, SourceKind.plugin]) {
    testWidgets('the song menu opens the edit screen: $kind', (tester) async {
      final h = await pumpLibrary(tester, height: 900);
      final id = await _song(h, 'Perfect', kind: kind);
      await _songMenu(tester, h, id);
      await _tap(tester, find.text('Edit song info'));
      expect(find.text('Edit song info'), findsOneWidget);
      expect(_saveButton, findsOneWidget);
    });
  }

  // A missing song has no menu to open (the loader answers "no longer in
  // your library"), so its dimmed row is checked on the built menu in
  // song_menu_test.
  testWidgets('the song menu says why it cannot edit a song outside the '
      'library', (tester) async {
    const reason = 'Add to Library to edit';
    final h = await pumpLibrary(tester, height: 900);
    final id = await _song(
      h,
      'Perfect',
      kind: SourceKind.plugin,
      inLibrary: false,
    );
    await _songMenu(tester, h, id);
    expect(find.text(reason), findsOneWidget);
    await _tap(tester, find.text('Edit song info'));
    expect(_saveButton, findsNothing);
    // The menu stays: the row is inert.
    expect(find.text(reason), findsOneWidget);
  });

  testWidgets('a local song taken out of the library cannot be edited', (
    tester,
  ) async {
    final h = await pumpLibrary(tester, height: 900);
    final id = await _song(h, 'Perfect');
    await pumpFuture(
      tester,
      h.db
          .update(h.db.tracks)
          .write(const TracksCompanion(excludedAt: Value(1))),
    );
    await _songMenu(tester, h, id);
    expect(find.text('Add to Library to edit'), findsOneWidget);
    await _tap(tester, find.text('Edit song info'));
    expect(_saveButton, findsNothing);
  });

  for (final (name, kinds, count) in const [
    ('mixed', [SourceKind.local, SourceKind.webdav, SourceKind.plugin], 3),
    ('online only', [SourceKind.plugin, SourceKind.plugin], 2),
  ]) {
    testWidgets('the album menu opens every song: $name', (tester) async {
      final h = await pumpLibrary(tester, height: 900);
      for (final (i, kind) in kinds.indexed) {
        await _song(h, 'Song $i', kind: kind);
      }
      await _albumMenu(tester, h);
      await _tap(tester, find.text('Edit album info'));
      expect(find.text('Edit album info'), findsOneWidget);
      expect(find.text('Divide · $count songs'), findsOneWidget);
    });
  }

  testWidgets('an album with no editable song dims the row', (tester) async {
    final h = await pumpLibrary(tester, height: 900);
    // A removed plugin keeps its songs listed, but none can be edited.
    await _song(h, 'Perfect', kind: SourceKind.plugin, sourceRemoved: true);
    await _albumMenu(tester, h);
    expect(find.text('No song left to edit.'), findsOneWidget);
    final row = find.ancestor(
      of: find.text('Edit album info'),
      matching: find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.enabled != null,
      ),
    );
    expect(tester.widget<Semantics>(row.first).properties.enabled, isFalse);
    await _tap(tester, find.text('Edit album info'));
    expect(_saveButton, findsNothing);
  });

  testWidgets('the album is read again when the row is chosen', (tester) async {
    final h = await pumpLibrary(tester, height: 900);
    await _song(h, 'Perfect');
    await _albumMenu(tester, h);
    await pumpFuture(tester, _song(h, 'Dive'));
    await _tap(tester, find.text('Edit album info'));
    expect(find.text('Divide · 2 songs'), findsOneWidget);
  });

  Future<LibraryHarness> panel(WidgetTester tester) => pumpLibrary(
    tester,
    initial: '/library/songs',
    height: 900,
    selectionBar: const LibrarySelectionBar(),
  );

  testWidgets('✎ edits the selected songs in order and keeps them', (
    tester,
  ) async {
    final h = await panel(tester);
    final a = await _song(h, 'Perfect');
    final b = await _song(h, 'Dive');
    await h.settle(tester);
    h.selection.addRange([TrackId(a), TrackId(b)]);
    await h.settle(tester);
    await tester.tap(byIconButton('Show the selected songs'));
    await h.settle(tester);
    await tester.tap(byIconButton('Edit info'));
    await _io(tester);
    expect(find.text('Edit 2 songs'), findsOneWidget);
    // The songs of the screen, listed in the order picked.
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -3000));
    await tester.pumpAndSettle();
    final form = find.byType(CustomScrollView);
    double top(String title) => tester
        .getTopLeft(find.descendant(of: form, matching: find.text(title)))
        .dy;
    expect(top('Perfect.mp3'), lessThan(top('Dive.mp3')));
    await tester.drag(form, const Offset(0, 3000));
    await tester.pumpAndSettle();
    final artist = find.descendant(
      of: find.byKey(const ValueKey(TrackEditField.artist)),
      matching: find.byType(TextField),
      matchRoot: true,
    );
    await tester.ensureVisible(artist);
    await tester.enterText(artist, 'The Weeknd');
    await tester.pump();
    await tester.tap(_saveButton);
    await _io(tester);
    await tester.pump(const Duration(seconds: 2));
    await h.settle(tester);
    expect(h.selected.ids, [TrackId(a), TrackId(b)]);
    expect(
      find.descendant(
        of: find.byType(SelectedSongRow),
        matching: find.textContaining('The Weeknd'),
      ),
      findsNWidgets(2),
    );
  });

  testWidgets('✎ is dimmed with its reason when nothing can be edited', (
    tester,
  ) async {
    final h = await panel(tester);
    final a = await _song(
      h,
      'Perfect',
      kind: SourceKind.plugin,
      sourceRemoved: true,
    );
    await h.settle(tester);
    h.selection.addRange([TrackId(a)]);
    await h.settle(tester);
    final edit = tester.widget<KIconButton>(
      find.byWidgetPredicate((w) => w is KIconButton && w.icon == KIcons.edit),
    );
    expect(edit.onPressed, isNull);
    expect(edit.tooltip, 'Edit info · No song left to edit.');
  });
}
