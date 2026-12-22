import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:hilody/hilody.dart' show tagSplitPageOverride;
import 'package:hilody/src/database/database.dart' hide TrackEdits;
import 'package:hilody/src/library/data/edits/tag_editor_loader.dart';
import 'package:hilody/src/library/domain/tags/tag_editor.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody/src/screens/settings/ui/library/genre_split_page.dart';
import 'package:hilody/src/library/data/edits/track_edits_service.dart';
import 'package:hilody/src/library/data/edits/track_edits_store.dart';
import 'package:hilody/src/library/data/edits/track_rebuilder.dart';
import 'package:hilody/src/library/data/scan/library_passes.dart';
import 'package:hilody/src/library/data/scan/scan_writer.dart';
import 'package:hilody/src/library/domain/scan/album_grouping.dart';
import 'package:hilody/src/library/domain/scan/read_rules.dart';
import 'package:hilody/src/library/domain/scan/scan_versions.dart';
import 'package:hilody/src/library/domain/scan/tag_read.dart';
import 'package:hilody/src/library/domain/tags/track_edit_op.dart';
import 'package:hilody/src/library/domain/tags/track_edits.dart';
import 'package:hilody/src/library/state/edit/track_edits_providers.dart';
import 'package:hilody/src/library/ui/edit/tag_editor.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:material_ui/material_ui.dart';

import '../../../database/support/test_db.dart';
import '../../../support/async_settle.dart';
import '../support/library_harness.dart';

const _mobile = 390.0;
const _desktop = 1280.0;

/// Writes one scanned song and groups the albums.
Future<int> _add(
  WidgetTester tester,
  LibraryHarness h,
  String path,
  TagFields fields, {
  int? sourceId,
}) async {
  final source = await (h.db.select(
    h.db.sources,
  )..where((s) => s.id.equals(sourceId ?? h.sourceId))).getSingle();
  final mounts = await (h.db.select(
    h.db.sourceMounts,
  )..where((m) => m.sourceId.equals(source.id))).get();
  if (mounts.isEmpty) {
    await addMount(h.db, source.id, root: '/music/${source.id}');
  }
  final out = await writeBatch(h.db, source.id, [
    PendingSnapshotWrite(
      PendingTrackSnapshot(
        sourceId: source.id,
        sourceUid: source.uid,
        locator: path,
        relPath: path,
        mtimeMs: 10,
        sizeBytes: 100,
        revision: '10:100',
        read: TagRead(path: path, fields: fields),
        now: 1000,
        tagsVersion: tagsPassVersion,
      ),
    ),
  ]);
  await runLibraryPasses(h.db, grouping: AlbumGrouping.defaults);
  return out.snapshotIds.single;
}

Future<void> _open(
  WidgetTester tester,
  LibraryHarness h,
  List<int> ids, {
  String? albumTitle,
}) async {
  unawaited(
    openTagEditor(
      h.router.routerDelegate.navigatorKey.currentContext!,
      trackIds: [for (final id in ids) TrackId(id)],
      albumTitle: albumTitle,
    ),
  );
  await _io(tester);
}

Finder _field(TrackEditField f) => find.descendant(
  of: find.byKey(ValueKey(f)),
  matching: find.byType(TextField),
  matchRoot: true,
);

Future<void> _type(WidgetTester tester, TrackEditField f, String text) async {
  await tester.ensureVisible(_field(f));
  await tester.enterText(_field(f), text);
  await tester.pump();
}

String _text(WidgetTester tester, TrackEditField f) =>
    tester.widget<TextField>(_field(f)).controller!.text;

Finder get _save => find.widgetWithText(FilledButton, 'Save');

bool _canSave(WidgetTester tester) =>
    tester.widget<FilledButton>(_save).onPressed != null;

Future<void> _tapSave(WidgetTester tester, LibraryHarness h) async {
  await tester.tap(_save);
  await _io(tester);
}

/// Database answers and route transitions, without running out a snack bar.
Future<void> _io(WidgetTester tester) =>
    settleIo(tester, rounds: 10, step: const Duration(milliseconds: 100));

Future<Map<TrackEditField, String?>?> _editsOf(
  WidgetTester tester,
  LibraryHarness h,
  int id,
) async {
  final row = await (h.db.select(
    h.db.tracks,
  )..where((t) => t.id.equals(id))).getSingle();
  final edit = (await readTrackEditsByUids(h.db, [row.uid]))[row.uid];
  return (edit as UsableTrackEdit?)?.edits.fields;
}

TrackEditsService _realService(AppDatabase db) => TrackEditsService(
  db: db,
  rebuilderOf: (_) => TagTrackRebuilder(() => LibraryReadRules.defaults),
  grouping: () => AlbumGrouping.defaults,
  runLibraryPasses: (titles) => runLibraryPasses(
    db,
    grouping: AlbumGrouping.defaults,
    baseTitleKeys: titles,
  ),
);

/// Counts the saves; fails or holds them on demand.
class _Service implements TrackEditsService {
  _Service(this.real);

  TrackEditsService Function() real;
  int calls = 0;
  int failures = 0;
  Completer<void>? hold;
  final sent = <List<TrackEditOp>>[];

  @override
  Future<TrackEditsSaved> save(
    List<TrackEditOp> ops, {
    Map<Object?, String?> albums = const {},
  }) async {
    calls++;
    sent.add(ops);
    await hold?.future;
    if (failures > 0) {
      failures--;
      throw StateError('disk full');
    }
    return real().save(ops, albums: albums.cast());
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Holds the names back until the test says so.
class _SlowNames implements TagEditorStore {
  _SlowNames(this.real, this.answer);

  final TagEditorStore real;
  final Completer<List<NameCount>> answer;

  @override
  Future<TagEditorData> load(List<TrackId> ids) => real.load(ids);

  @override
  Future<List<NameCount>> names(NameField field) => answer.future;

  @override
  Future<AlbumTitleCount?> album(AlbumKey key) => real.album(key);
}

const _song = TagFields(
  title: 'Riptide',
  artists: ['Vance Joy'],
  album: 'Dream Your Life Away',
  genres: ['Indie'],
  year: 2014,
  trackNo: 1,
  trackTotal: 4,
);

void main() {
  for (final width in [_mobile, _desktop]) {
    final shell = width == _mobile ? 'mobile' : 'desktop';

    testWidgets('$shell: one song, only the touched field is saved', (
      tester,
    ) async {
      final h = await pumpLibrary(tester, width: width);
      final id = await _add(tester, h, 'a.mp3', _song);
      await _open(tester, h, [id]);
      expect(find.text('Edit song info'), findsOneWidget);
      expect(_text(tester, .title), 'Riptide');
      expect(_canSave(tester), isFalse);
      await _type(tester, .title, 'Riptide (Acoustic)');
      await _tapSave(tester, h);
      expect(await _editsOf(tester, h, id), {
        TrackEditField.title: 'Riptide (Acoustic)',
      });
      expect(find.text('Edit song info'), findsNothing);
      expect(find.text('Song info saved'), findsOneWidget);
    });

    testWidgets('$shell: closing a changed form asks first', (tester) async {
      final h = await pumpLibrary(tester, width: width);
      final id = await _add(tester, h, 'a.mp3', _song);
      await _open(tester, h, [id]);
      await _type(tester, .title, 'Other');
      Future<void> close() async {
        if (width == _mobile) {
          await tester.tap(find.byIcon(KIcons.back));
        } else {
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        }
        await tester.pumpAndSettle();
      }

      await close();
      expect(find.text('Discard changes?'), findsOneWidget);
      await tester.tap(find.text('Keep editing'));
      await tester.pumpAndSettle();
      expect(_text(tester, .title), 'Other');
      await close();
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
      expect(find.text('Edit song info'), findsNothing);
      expect(await _editsOf(tester, h, id), isNull);
    });

    testWidgets('$shell: long text at 200 % does not overflow', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final h = await pumpLibrary(tester, width: width);
      final long = 'Rất dài ' * 20;
      final a = await _add(
        tester,
        h,
        '$long.mp3',
        TagFields(title: long, artists: ['$long & $long'], album: long),
      );
      final b = await _add(tester, h, 'b.mp3', _song);
      await _open(tester, h, [a]);
      expect(tester.takeException(), isNull);
      Navigator.of(tester.element(_save)).pop();
      await tester.pumpAndSettle();
      await _open(tester, h, [a, b]);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('several songs of two sources: mixed values stay per song', (
    tester,
  ) async {
    final h = await pumpLibrary(tester);
    final server = await addSource(
      h.db,
      kind: SourceKind.subsonic,
      name: 'Server',
    );
    final a = await _add(tester, h, 'a.mp3', _song);
    final b = await _add(
      tester,
      h,
      'song-2',
      const TagFields(title: 'Two', artists: ['Other'], genres: ['Indie']),
      sourceId: server,
    );
    await _open(tester, h, [a, b]);
    expect(find.text('Edit 2 songs'), findsOneWidget);
    expect(find.byKey(const ValueKey(TrackEditField.title)), findsNothing);
    expect(
      tester.widget<TextField>(_field(.artist)).decoration!.hintText,
      'Multiple values',
    );
    expect(_text(tester, .genre), 'Indie');
    await _type(tester, .genre, 'Folk');
    expect(find.text('Writes to 2 songs'), findsOneWidget);
    await _tapSave(tester, h);
    for (final id in [a, b]) {
      expect(await _editsOf(tester, h, id), {TrackEditField.genre: 'Folk'});
    }
    expect(find.text('Info of 2 songs saved'), findsOneWidget);
  });

  testWidgets('↶ shows the original and Save gives the field back', (
    tester,
  ) async {
    final h = await pumpLibrary(tester);
    final id = await _add(tester, h, 'a.mp3', _song);
    await _realService(h.db).save([
      TrackEditOp(
        TrackId(id),
        set: {TrackEditField.genre: 'Folk', TrackEditField.title: 'Mine'},
      ),
    ]);
    await _open(tester, h, [id]);
    expect(find.text('In the file: Indie'), findsOneWidget);
    final undo = find.descendant(
      of: find.byKey(const ValueKey(TrackEditField.genre)),
      matching: find.byWidgetPredicate(
        (w) => w is KIconButton && w.tooltip == 'Restore the original value',
      ),
    );
    await tester.ensureVisible(undo);
    await tester.pump();
    await tester.tap(undo);
    await tester.pump();
    expect(_text(tester, .genre), 'Indie');
    expect(find.text('In the file: Indie'), findsNothing);
    expect(find.textContaining('(changed)'), findsOneWidget);
    await _tapSave(tester, h);
    expect(await _editsOf(tester, h, id), {TrackEditField.title: 'Mine'});
  });

  testWidgets('a bad year or a track above the total blocks Save', (
    tester,
  ) async {
    final h = await pumpLibrary(tester);
    final id = await _add(tester, h, 'a.mp3', _song);
    await _open(tester, h, [id]);
    await _type(tester, .releaseDate, '20177');
    expect(
      find.text('Enter a year (2017) or a date (2017-05-12)'),
      findsOneWidget,
    );
    expect(_canSave(tester), isFalse);
    await _type(tester, .releaseDate, '2017');
    expect(_canSave(tester), isTrue);
    await _type(tester, .trackNo, '14');
    expect(find.text('Track number is above the total (4)'), findsOneWidget);
    expect(_canSave(tester), isFalse);
  });

  testWidgets('suggestions: accents ignored, start before word, most songs', (
    tester,
  ) async {
    final h = await pumpLibrary(tester);
    final id = await _add(tester, h, 'a.mp3', _song);
    var n = 0;
    for (final (name, count) in [
      ('Vũ.', 1),
      ('Vũ Cát Tường', 2),
      ('Hoàng Vũ', 3),
    ]) {
      for (var i = 0; i < count; i++) {
        await _add(
          tester,
          h,
          'x${n++}.mp3',
          TagFields(title: 't$n', artists: [name]),
        );
      }
    }
    await _open(tester, h, [id]);
    double top(String name) =>
        tester.getTopLeft(find.text(name, findRichText: true)).dy;

    await _type(tester, .artist, 'Someone; vu');
    await tester.pump(const Duration(milliseconds: 200));
    await h.settle(tester);
    expect(top('Vũ Cát Tường'), lessThan(top('Vũ.')));
    expect(top('Vũ.'), lessThan(top('Hoàng Vũ')));
    await tester.tap(find.text('Vũ.', findRichText: true));
    await tester.pump();
    expect(_text(tester, .artist), 'Someone; Vũ.');
    expect(find.text('Artists in the library'), findsNothing);

    // Right after a separator: the names with the most songs.
    await _type(tester, .artist, 'Someone; ');
    await tester.pump(const Duration(milliseconds: 200));
    await h.settle(tester);
    expect(find.text('Artists with the most songs'), findsOneWidget);
    expect(top('Hoàng Vũ'), lessThan(top('Vũ Cát Tường')));
  });

  testWidgets('desktop: keys pick a suggestion, Esc closes only the list', (
    tester,
  ) async {
    final h = await pumpLibrary(tester, width: _desktop);
    final id = await _add(tester, h, 'a.mp3', _song);
    await _open(tester, h, [id]);
    await tester.tap(_field(.genre));
    await _type(tester, .genre, 'ind');
    await tester.pump(const Duration(milliseconds: 200));
    await h.settle(tester);
    expect(find.text('Genres in the library'), findsNothing);
    expect(find.text('Indie', findRichText: true), findsWidgets);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(_text(tester, .genre), 'Indie');

    await _type(tester, .genre, 'ind');
    await tester.pump(const Duration(milliseconds: 200));
    await h.settle(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Discard changes?'), findsNothing);
    expect(find.text('Edit song info'), findsOneWidget);
    expect(_text(tester, .genre), 'ind');
  });

  testWidgets('a late suggestion answer follows the newer text', (
    tester,
  ) async {
    final names = Completer<List<NameCount>>();
    late LibraryHarness h;
    h = await pumpLibrary(
      tester,
      overrides: [
        tagEditorStoreProvider.overrideWith(
          (ref) => _SlowNames(DriftTagEditorStore(h.db), names),
        ),
      ],
    );
    final id = await _add(tester, h, 'a.mp3', _song);
    await _open(tester, h, [id]);
    await _type(tester, .artist, 'Ad');
    await tester.pump(const Duration(milliseconds: 200));
    await _type(tester, .artist, 'Ed');
    // The answer to "Ad" arrives before "Ed" is asked about.
    names.complete(const [NameCount('Adele', 9), NameCount('Ed Sheeran', 1)]);
    await tester.pump();
    expect(_text(tester, .artist), 'Ed');
    expect(find.text('Ed Sheeran', findRichText: true), findsOneWidget);
    expect(find.text('Adele', findRichText: true), findsNothing);
  });

  testWidgets('a description too long to store is said at its field', (
    tester,
  ) async {
    final h = await pumpLibrary(tester);
    final id = await _add(tester, h, 'a.mp3', _song);
    await _open(tester, h, [id]);
    await _type(tester, .description, 'x' * 20000);
    await _tapSave(tester, h);
    expect(find.text('The description is too long'), findsOneWidget);
    expect(_canSave(tester), isFalse);
    expect(await _editsOf(tester, h, id), isNull);
    await _type(tester, .description, 'short');
    expect(_canSave(tester), isTrue);
  });

  testWidgets("the app's separator page opens over the form and returns", (
    tester,
  ) async {
    // Pages in a navigator of their own with one pushed, as under the shell:
    // the router's own pop would take that page, not the settings page.
    final h = await pumpLibrary(
      tester,
      overrides: [tagSplitPageOverride],
      selectionBar: const SizedBox.shrink(),
    );
    unawaited(h.router.push<void>('/probe'));
    await _io(tester);
    final id = await _add(tester, h, 'a.mp3', _song);
    await _open(tester, h, [id]);
    await _type(tester, .genre, 'Pop; Rock');
    await tester.ensureVisible(find.text('Separators'));
    await tester.pump();
    await tester.tap(find.text('Separators'));
    await _io(tester);
    expect(find.byType(GenreSplitPage), findsOneWidget);
    await tester.tap(find.byIcon(KIcons.back));
    await _io(tester);
    expect(find.byType(GenreSplitPage), findsNothing);
    expect(_text(tester, .genre), 'Pop; Rock');
  });

  testWidgets('desktop: an empty field offers names, none selected', (
    tester,
  ) async {
    final h = await pumpLibrary(tester, width: _desktop);
    final id = await _add(tester, h, 'a.mp3', _song);
    await _add(
      tester,
      h,
      'b.mp3',
      const TagFields(title: 'B', composers: ['Max Martin']),
    );
    await _open(tester, h, [id]);
    await tester.tap(_field(.composer));
    await _io(tester);
    expect(find.text('Composers with the most songs'), findsNothing);
    expect(find.text('Max Martin', findRichText: true), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(_text(tester, .composer), isEmpty);
  });

  testWidgets('split preview uses the running rules and keeps the draft', (
    tester,
  ) async {
    final h = await pumpLibrary(
      tester,
      overrides: [
        tagSplitPageProvider.overrideWithValue(
          (context, {required genre}) =>
              Scaffold(body: Text('split genre=$genre')),
        ),
      ],
    );
    final id = await _add(tester, h, 'a.mp3', _song);
    await _open(tester, h, [id]);
    expect(find.textContaining('Shows as'), findsNothing);
    await _type(tester, .artist, 'The Weeknd feat. Daft Punk');
    expect(find.text('Shows as 2 artists'), findsOneWidget);
    await tester.ensureVisible(find.text('Separators'));
    await tester.pump();
    await tester.tap(find.text('Separators'));
    await tester.pumpAndSettle();
    expect(find.text('split genre=false'), findsOneWidget);
    Navigator.of(tester.element(find.text('split genre=false'))).pop();
    await tester.pumpAndSettle();
    expect(_text(tester, .artist), 'The Weeknd feat. Daft Punk');
  });

  testWidgets('two albums of one name: asks, then saves with the answer', (
    tester,
  ) async {
    final h = await pumpLibrary(tester);
    for (final year in [1994, 2001]) {
      await _add(
        tester,
        h,
        '$year/a.mp3',
        TagFields(
          title: 'Old $year',
          artists: const ['Weezer'],
          album: 'Weezer',
          year: year,
          mbAlbumId: 'mb-$year',
        ),
      );
    }
    final id = await _add(
      tester,
      h,
      'n.mp3',
      const TagFields(title: 'New', artists: ['Weezer'], album: 'Single'),
    );
    await _open(tester, h, [id]);
    await _type(tester, .album, 'Weezer');
    await _tapSave(tester, h);
    expect(find.text('Choose an album'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await h.settle(tester);
    expect(find.text('Edit song info'), findsOneWidget);
    expect(await _editsOf(tester, h, id), isNull);

    await _tapSave(tester, h);
    await tester.tap(find.text('Weezer • 2001'));
    await _io(tester);
    expect(await _editsOf(tester, h, id), {TrackEditField.album: 'Weezer'});
    expect(
      find.text(
        'Saved · The song joined the existing album “Weezer” (2 songs)',
      ),
      findsOneWidget,
    );
  });

  testWidgets('a failed save keeps the draft; a double save sends once', (
    tester,
  ) async {
    late LibraryHarness h;
    final service = _Service(() => _realService(h.db));
    h = await pumpLibrary(
      tester,
      width: _desktop,
      overrides: [trackEditsServiceProvider.overrideWithValue(service)],
    );
    final id = await _add(tester, h, 'a.mp3', _song);
    await _open(tester, h, [id]);
    await _type(tester, .title, 'Mine');
    service
      ..hold = Completer<void>()
      ..failures = 1;
    Future<void> ctrlS() async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
    }

    await tester.tap(_field(.title));
    await ctrlS();
    await ctrlS();
    expect(service.calls, 1);
    expect(tester.widget<TextField>(_field(.title)).enabled, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.text('Edit song info'), findsOneWidget);
    service.hold!.complete();
    service.hold = null;
    await h.settle(tester);
    expect(find.text('Could not save'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await h.settle(tester);
    expect(_text(tester, .title), 'Mine');
    service.failures = 1;
    await _tapSave(tester, h);
    await tester.tap(find.text('Try again'));
    await _io(tester);
    expect(service.calls, 3);
    expect(await _editsOf(tester, h, id), {TrackEditField.title: 'Mine'});
  });

  testWidgets('left out songs are said, at opening and after saving', (
    tester,
  ) async {
    final h = await pumpLibrary(tester);
    final a = await _add(tester, h, 'a.mp3', _song);
    final b = await _add(tester, h, 'b.mp3', const TagFields(title: 'B'));
    final c = await _add(tester, h, 'c.mp3', const TagFields(title: 'C'));
    Future<void> lose(int id) =>
        (h.db.update(h.db.tracks)..where((t) => t.id.equals(id))).write(
          const TracksCompanion(
            status: Value(TrackStatus.missing),
            missingSince: Value(1),
          ),
        );

    await lose(c);
    await _open(tester, h, [a, b, c]);
    expect(
      find.text('Skipped 1 songs: 1 songs with a missing file'),
      findsOneWidget,
    );
    await _type(tester, .genre, 'Folk');
    await lose(b);
    await _tapSave(tester, h);
    expect(
      find.text(
        'Song info saved. Skipped 1 songs: 1 songs with a missing file',
      ),
      findsOneWidget,
    );
  });

  testWidgets('the language is picked and saved as its code', (tester) async {
    final h = await pumpLibrary(tester);
    final id = await _add(tester, h, 'a.mp3', _song);
    await _open(tester, h, [id]);
    await tester.ensureVisible(find.text('Language'));
    await tester.pump();
    await tester.tap(find.text('Language'));
    await _io(tester);
    await tester.tap(find.text('Japanese'));
    await _io(tester);
    expect(find.text('Japanese · jpn'), findsOneWidget);
    await _tapSave(tester, h);
    expect(await _editsOf(tester, h, id), {TrackEditField.language: 'jpn'});
  });

  testWidgets('a plugin song has no track or disc fields', (tester) async {
    final h = await pumpLibrary(tester);
    final plugin = await addSource(
      h.db,
      kind: SourceKind.plugin,
      name: 'Audius',
    );
    final id = await _add(tester, h, 'D7KyD', _song, sourceId: plugin);
    // A plugin song is in the Library once the user added it.
    await (h.db.update(h.db.tracks)..where((t) => t.id.equals(id))).write(
      const TracksCompanion(inLibrary: Value(1)),
    );
    await _open(tester, h, [id]);
    expect(find.text('Edit song info'), findsOneWidget);
    expect(find.byKey(const ValueKey(TrackEditField.trackNo)), findsNothing);
    expect(find.byKey(const ValueKey(TrackEditField.discNo)), findsNothing);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -3000));
    await tester.pumpAndSettle();
    expect(
      find.text('Saved in Hilody. The song on Audius is not changed.'),
      findsOneWidget,
    );
  });

  testWidgets('no editable song: a message and no screen', (tester) async {
    final h = await pumpLibrary(tester);
    await _open(tester, h, [999]);
    expect(find.textContaining('No song left to edit.'), findsOneWidget);
    expect(_save, findsNothing);
  });
}
