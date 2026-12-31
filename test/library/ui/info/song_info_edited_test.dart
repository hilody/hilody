import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart' hide TrackEdits;
import 'package:hilody/src/library/data/edits/track_edits_service.dart';
import 'package:hilody/src/library/data/edits/track_rebuilder.dart';
import 'package:hilody/src/library/data/scan/library_passes.dart';
import 'package:hilody/src/library/domain/scan/album_grouping.dart';
import 'package:hilody/src/library/domain/scan/read_rules.dart';
import 'package:hilody/src/library/domain/tags/track_edit_op.dart';
import 'package:hilody/src/library/domain/tags/track_edits.dart';
import 'package:hilody/src/library/ui/info/open_song_info.dart';
import 'package:hilody/src/library/ui/info/song_info_actions.dart';
import 'package:hilody/src/library/ui/menus/menu_origin.dart';
import 'package:hilody/src/library/ui/menus/open_menu.dart';
import 'package:hilody/src/library/ui/playlists/page/playlist_entry_menu.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/data/track_info_rows.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/async_settle.dart';
import '../support/library_harness.dart';
import '../../../support/test_cloud_connections.dart';

const _long =
    'Somebody That I Used to Know and Keep Knowing Through a Very Long Night';

Future<int> _song(LibraryHarness h, {bool missing = false}) => h.db
    .into(h.db.tracks)
    .insert(
      TracksCompanion.insert(
        uid: 'uid-1',
        sourceId: h.sourceId,
        locator: 'a.mp3',
        relPath: 'a.mp3',
        title: 'Perfect',
        titleSort: const Value('perfect'),
        artist: const Value('Ed Sheeran'),
        status: Value(missing ? TrackStatus.missing : TrackStatus.present),
        missingSince: Value(missing ? 1 : null),
        lib: Value(missing ? 0 : 1),
        addedAt: 0,
        updatedAt: 0,
      ),
    );

Future<void> _edit(
  WidgetTester tester,
  LibraryHarness h,
  int id,
  Map<TrackEditField, String?> set,
) => pumpFuture(
  tester,
  TrackEditsService(
    db: h.db,
    rebuilderOf: (_) => TagTrackRebuilder(() => LibraryReadRules.defaults),
    traitsOf: testTraitsOf,
    grouping: () => AlbumGrouping.defaults,
    runLibraryPasses: (titles) => runLibraryPasses(
      h.db,
      grouping: AlbumGrouping.defaults,
      baseTitleKeys: titles,
    ),
  ).save([TrackEditOp(TrackId(id), set: set)]),
);

Future<void> _io(WidgetTester tester) =>
    settleIo(tester, rounds: 10, step: const Duration(milliseconds: 100));

Future<void> _info(WidgetTester tester, LibraryHarness h, int id) async {
  final info = (await pumpFuture(
    tester,
    loadTrackInfos(h.db, [TrackId(id)]),
  )).single;
  unawaited(
    showSongInfo(h.router.routerDelegate.navigatorKey.currentContext!, info),
  );
  await _io(tester);
}

final _pencils = find.byWidgetPredicate(
  (w) => w is KIconButton && w.icon == KIcons.edit,
);

Finder _row(String label) =>
    find.byWidgetPredicate((w) => w is KInfoRow && w.label == label);

Finder _pencilOf(String label) =>
    find.descendant(of: _row(label), matching: _pencils);

Future<void> _press(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await _io(tester);
}

/// Whether the editor's focus is inside the field [f].
bool _focused(WidgetTester tester, TrackEditField f) {
  // The language box has no key of its own.
  final target = f == TrackEditField.language
      ? find
            .ancestor(
              of: find.text('English · eng'),
              matching: find.byType(InkWell),
            )
            .evaluate()
            .first
      : find.byKey(ValueKey(f)).evaluate().single;
  final focus = FocusManager.instance.primaryFocus?.context;
  if (focus == null) return false;
  var inside = focus == target;
  focus.visitAncestorElements((e) {
    inside |= e == target;
    return !inside;
  });
  return inside;
}

void main() {
  testWidgets('only an edited row has a pencil, and it opens that field', (
    tester,
  ) async {
    final h = await pumpLibrary(tester, height: 2400);
    final id = await _song(h);
    await _edit(tester, h, id, {
      TrackEditField.title: 'Perfect Duet',
      TrackEditField.trackTotal: '12',
      TrackEditField.trackNo: '3',
      TrackEditField.language: 'eng',
    });
    await _info(tester, h, id);
    expect(_pencils, findsNWidgets(3));
    expect(_pencilOf('Artist'), findsNothing);
    final title = tester.widget<KIconButton>(_pencilOf('Title'));
    expect(title.tooltip, 'Edited in Hilody · open to edit');
    expect(title.semanticLabel, 'Title edited in Hilody, open to edit');

    for (final (label, field) in const [
      ('Title', TrackEditField.title),
      ('Track', TrackEditField.trackNo),
      ('Language', TrackEditField.language),
    ]) {
      await _press(tester, _pencilOf(label));
      expect(_focused(tester, field), isTrue, reason: label);
      h.router.routerDelegate.navigatorKey.currentState!.pop();
      await _io(tester);
    }
  });

  testWidgets('a pair opens the number that was edited', (tester) async {
    final h = await pumpLibrary(tester, height: 2400);
    final id = await _song(h);
    await (h.db.update(h.db.tracks)..where((t) => t.id.equals(id))).write(
      const TracksCompanion(trackNo: Value(3)),
    );
    await _edit(tester, h, id, {TrackEditField.trackTotal: '12'});
    await _info(tester, h, id);
    await _press(tester, _pencilOf('Track'));
    expect(_focused(tester, TrackEditField.trackTotal), isTrue);
  });

  testWidgets('a total without a number is shown, track and disc', (
    tester,
  ) async {
    final h = await pumpLibrary(tester, height: 2400);
    final id = await _song(h);
    await _edit(tester, h, id, {
      TrackEditField.trackTotal: '12',
      TrackEditField.discTotal: '2',
    });
    await _info(tester, h, id);
    for (final (label, value) in const [('Track', '–/12'), ('Disc', '–/2')]) {
      expect(
        find.descendant(of: _row(label), matching: find.text(value)),
        findsOneWidget,
      );
      expect(_pencilOf(label), findsOneWidget);
    }
  });

  testWidgets('saving brings the page up to date', (tester) async {
    final h = await pumpLibrary(tester, height: 2400);
    final id = await _song(h);
    await _edit(tester, h, id, {TrackEditField.title: 'Perfect Duet'});
    await _info(tester, h, id);
    await _press(tester, _pencilOf('Title'));
    final artist = find.descendant(
      of: find.byKey(const ValueKey(TrackEditField.artist)),
      matching: find.byType(TextField),
      matchRoot: true,
    );
    await tester.ensureVisible(artist);
    await tester.enterText(artist, 'The Weeknd');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await _io(tester);
    expect(_pencilOf('Artist'), findsOneWidget);
    expect(
      find.descendant(
        of: _row('Artist'),
        matching: find.text('The Weeknd', findRichText: true),
      ),
      findsOneWidget,
    );
  });

  testWidgets(
    'a save closes the menu under the info, which held the old name',
    (tester) async {
      final h = await pumpLibrary(tester, height: 2400);
      final id = await _song(h);
      await _edit(tester, h, id, {TrackEditField.title: 'Perfect Duet'});
      final info = (await pumpFuture(
        tester,
        loadTrackInfos(h.db, [TrackId(id)]),
      )).single;
      unawaited(
        openSongMenu(
          h.router.routerDelegate.navigatorKey.currentContext!,
          info,
        ),
      );
      await _io(tester);
      // The head of the menu opens the info over it.
      await _press(tester, find.text('Perfect Duet').last);
      await _press(tester, _pencilOf('Title'));
      await tester.enterText(
        find.descendant(
          of: find.byKey(const ValueKey(TrackEditField.title)),
          matching: find.byType(TextField),
          matchRoot: true,
        ),
        'Renamed',
      );
      await tester.pump();
      await _press(tester, find.widgetWithText(FilledButton, 'Save'));
      expect(find.text('Edit song info'), findsNothing);
      expect(_pencilOf('Title'), findsOneWidget);
      // Closing the info lands on the list: no menu with the old name.
      h.router.routerDelegate.navigatorKey.currentState!.pop();
      await _io(tester);
      expect(find.text('Perfect Duet'), findsNothing);
      expect(find.text('Edit song info'), findsNothing);
    },
  );

  testWidgets('a field edited to empty stays behind the eye', (tester) async {
    final h = await pumpLibrary(tester, height: 2400);
    final id = await _song(h);
    await (h.db.update(h.db.tracks)..where((t) => t.id.equals(id))).write(
      const TracksCompanion(genre: Value('Pop')),
    );
    await _edit(tester, h, id, {TrackEditField.description: 'x'});
    await _edit(tester, h, id, {
      TrackEditField.genre: null,
      TrackEditField.description: null,
    });
    await _info(tester, h, id);
    expect(_row('Genre'), findsNothing);
    expect(_row('Description'), findsNothing);
    await _press(tester, find.byType(KInfoToggleButton));
    expect(_pencilOf('Genre'), findsOneWidget);
    expect(_pencilOf('Description'), findsOneWidget);
    expect(
      find.descendant(of: _row('Genre'), matching: find.text('Unknown')),
      findsOneWidget,
    );
  });

  testWidgets('an album artist without an album is shown', (tester) async {
    final h = await pumpLibrary(tester, height: 2400);
    final id = await _song(h);
    await _edit(tester, h, id, {TrackEditField.albumArtist: 'Ed'});
    await _info(tester, h, id);
    expect(
      find.descendant(of: _row('Album artist'), matching: find.text('Ed')),
      findsOneWidget,
    );
  });

  testWidgets('Song info reopens the playlist layout with removal first', (
    tester,
  ) async {
    final h = await pumpLibrary(tester, height: 1200);
    final id = await _song(h);
    final info = (await pumpFuture(
      tester,
      loadTrackInfos(h.db, [TrackId(id)]),
    )).single;
    final context = h.router.routerDelegate.navigatorKey.currentContext!;
    final words = AppLocalizations.of(context);
    unawaited(
      showSongInfo(
        context,
        info,
        origin: const MenuOrigin.playlist('road'),
        playlistGroup: playlistEntryMenuGroup(
          words,
          isFavorites: false,
          canStep: false,
          isFirst: true,
          isLast: true,
          onStep: (_) {},
          onRemove: (_) async {},
        ),
      ),
    );
    await _io(tester);
    await _press(tester, find.byType(SongInfoMoreButton));
    expect(
      tester.getCenter(find.text(words.playlistMenuRemoveEntry)).dy,
      lessThan(tester.getCenter(find.text(words.libraryMenuSelect)).dy),
    );
    expect(find.text(words.libraryMenuEditSong), findsNothing);
    await _press(tester, find.text(words.libraryMenuAdvanced));
    expect(find.text(words.libraryMenuEditSong), findsOneWidget);
  });

  testWidgets('the menu of the info page names the song as saved', (
    tester,
  ) async {
    final h = await pumpLibrary(tester, height: 2400);
    final id = await _song(h);
    await _info(tester, h, id);
    var old = 'Perfect';
    for (final title in const ['First rename', 'Second rename']) {
      await _edit(tester, h, id, {TrackEditField.title: title});
      await _io(tester);
      await _press(tester, find.byType(SongInfoMoreButton));
      expect(find.text('Edit song info'), findsOneWidget);
      expect(find.text(old), findsNothing, reason: title);
      h.router.routerDelegate.navigatorKey.currentState!.pop();
      await _io(tester);
      old = title;
    }
  });

  testWidgets('an emptied album leaves the head of the page', (tester) async {
    final h = await pumpLibrary(tester, height: 2400);
    final id = await _song(h);
    await (h.db.update(h.db.tracks)..where((t) => t.id.equals(id))).write(
      const TracksCompanion(album: Value('Divide')),
    );
    await _info(tester, h, id);
    expect(find.textContaining('Divide'), findsWidgets);
    await _edit(tester, h, id, {TrackEditField.album: null});
    await _io(tester);
    expect(find.textContaining('Divide'), findsNothing);
  });

  testWidgets('the language pencil brings its box into view', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final h = await pumpLibrary(tester, height: 640);
    final id = await _song(h);
    await _edit(tester, h, id, {TrackEditField.language: 'eng'});
    await _info(tester, h, id);
    await tester.scrollUntilVisible(
      _pencilOf('Language'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await _press(tester, _pencilOf('Language'));
    final box = find
        .ancestor(
          of: find.text('English · eng'),
          matching: find.byType(InkWell),
        )
        .first;
    final view = tester.getRect(find.byType(CustomScrollView).last);
    final rect = tester.getRect(box);
    expect(rect.top, greaterThanOrEqualTo(view.top));
    expect(rect.bottom, lessThanOrEqualTo(view.bottom));
  });

  testWidgets('a song whose file is gone has dimmed pencils', (tester) async {
    final h = await pumpLibrary(tester, height: 2400);
    final id = await _song(h);
    await _edit(tester, h, id, {TrackEditField.title: 'Perfect Duet'});
    await (h.db.update(h.db.tracks)..where((t) => t.id.equals(id))).write(
      const TracksCompanion(
        status: Value(TrackStatus.missing),
        missingSince: Value(1),
        lib: Value(0),
      ),
    );
    await _info(tester, h, id);
    expect(tester.widget<KIconButton>(_pencilOf('Title')).onPressed, isNull);
  });

  testWidgets('a song out of the library has dimmed pencils', (tester) async {
    final h = await pumpLibrary(tester, height: 2400);
    final id = await _song(h);
    await _edit(tester, h, id, {TrackEditField.title: 'Perfect Duet'});
    await (h.db.update(h.db.tracks)..where((t) => t.id.equals(id))).write(
      const TracksCompanion(excludedAt: Value(1)),
    );
    await _info(tester, h, id);
    expect(tester.widget<KIconButton>(_pencilOf('Title')).onPressed, isNull);
  });

  for (final (shell, width, target) in const [
    ('mobile', 390.0, 48.0),
    ('desktop', 1280.0, 40.0),
  ]) {
    for (final scale in const [1.0, 2.0]) {
      testWidgets('$shell, text $scale: the pencil sits by the first line', (
        tester,
      ) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final h = await pumpLibrary(tester, width: width, height: 2400);
        final id = await _song(h);
        await _edit(tester, h, id, {
          TrackEditField.title: _long,
          TrackEditField.comment: _long,
        });
        await _info(tester, h, id);
        expect(tester.takeException(), isNull);
        final pencil = tester.getRect(_pencilOf('Comment'));
        expect(pencil.size, Size.square(target));
        final value = tester.getRect(
          find.descendant(of: _row('Comment'), matching: find.text(_long)),
        );
        final line = 20 * scale;
        expect(pencil.center.dy, closeTo(value.top + line / 2, 1.5));
        expect(value.right, lessThanOrEqualTo(pencil.left));
      });
    }
  }

  testWidgets('desktop: copy stands before the pencil', (tester) async {
    final h = await pumpLibrary(tester, width: 1280, height: 2400);
    final id = await _song(h);
    await _edit(tester, h, id, {TrackEditField.comment: 'Live'});
    await _info(tester, h, id);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(_row('Comment')));
    await tester.pumpAndSettle();
    final copy = find.descendant(
      of: _row('Comment'),
      matching: find.byWidgetPredicate(
        (w) => w is KIconButton && w.icon == KIcons.copy,
      ),
    );
    expect(
      tester.getRect(copy).right,
      lessThanOrEqualTo(tester.getRect(_pencilOf('Comment')).left),
    );
  });
}
