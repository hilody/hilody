import 'dart:async';
import 'dart:ui' show SemanticsValidationResult;

import 'package:drift/drift.dart' show Value;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:hilody/hilody.dart' show tagSplitPageOverride;
import 'package:hilody/src/database/database.dart' hide TrackEdits;
import 'package:hilody/src/library/ui/browse/item_covers.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/online/online_extension.dart';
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
import 'package:hilody/src/library/state/browse/song_list_providers.dart';
import 'package:hilody/src/playback/data/track_info_rows.dart';
import 'package:hilody/src/library/state/edit/track_edits_providers.dart';
import 'package:hilody/src/library/state/scan/read_rules_settings.dart';
import 'package:hilody/src/library/ui/edit/tag_editor.dart';
import 'package:hilody/src/library/ui/edit/tag_editor_form.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:material_ui/material_ui.dart';

import '../../../database/support/test_db.dart';
import '../../../support/async_settle.dart';
import '../../../support/icon_button_finders.dart';
import '../../../support/test_cloud_connections.dart';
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
  await pumpFuture(
    tester,
    runLibraryPasses(h.db, grouping: AlbumGrouping.defaults),
  );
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

int? _suggestionRows(WidgetTester tester) => tester
    .widget<ListView>(
      find.descendant(
        of: find.byType(TextFieldTapRegion),
        matching: find.byType(ListView),
      ),
    )
    .childrenDelegate
    .estimatedChildCount;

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
  traitsOf: testTraitsOf,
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

/// Reports a finished save the test describes.
class _Fixed implements TrackEditsService {
  _Fixed(this.result);

  final TrackEditsSaved result;

  @override
  Future<TrackEditsSaved> save(
    List<TrackEditOp> ops, {
    Map<Object?, String?> albums = const {},
  }) async => result;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The real reads, with an album lookup of the test's choosing.
class _Albums implements TagEditorStore {
  _Albums(this.real, this.lookup);

  final TagEditorStore Function() real;
  final Future<AlbumTitleCount?> Function(AlbumKey key) lookup;

  @override
  Future<TagEditorData> load(List<TrackId> ids) => real().load(ids);

  @override
  Future<List<NameCount>> names(NameField field) => real().names(field);

  @override
  Future<AlbumTitleCount?> album(AlbumKey key) => lookup(key);

  @override
  Future<bool> anyEditable(List<TrackId> ids) => real().anyEditable(ids);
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
  Future<bool> anyEditable(List<TrackId> ids) => real.anyEditable(ids);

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

  testWidgets('a Subsonic song shows its title and no empty path row', (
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
      const TagFields(title: 'Two'),
      sourceId: server,
    );
    // The Subsonic scan stores no path.
    await h.db.customStatement("UPDATE tracks SET rel_path = '' WHERE id = $b");
    await _open(tester, h, [b]);
    expect(
      find.byWidgetPredicate((w) => w is Text && w.data == 'Two'),
      findsWidgets,
    );
    expect(find.text('Path'), findsNothing);
    Navigator.of(tester.element(find.byType(TagFileRows))).pop();
    await _io(tester);
    await _open(tester, h, [a, b]);
    // The song list is built as it scrolls into view.
    await tester.dragUntilVisible(
      find.widgetWithText(TagInfoRow, 'Two'),
      find.byType(CustomScrollView).last,
      const Offset(0, -200),
    );
  });

  testWidgets('↶ shows the original and Save gives the field back', (
    tester,
  ) async {
    final h = await pumpLibrary(tester);
    final id = await _add(tester, h, 'a.mp3', _song);
    await pumpFuture(
      tester,
      _realService(h.db).save([
        TrackEditOp(
          TrackId(id),
          set: {TrackEditField.genre: 'Folk', TrackEditField.title: 'Mine'},
        ),
      ]),
    );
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

  Future<void> genreSuggestions(WidgetTester tester) async {
    final h = await pumpLibrary(tester, width: _desktop);
    final id = await _add(tester, h, 'a.mp3', _song);
    await _open(tester, h, [id]);
    await tester.tap(_field(.genre));
    await _type(tester, .genre, 'ind');
    await tester.pump(const Duration(milliseconds: 200));
    await h.settle(tester);
    expect(find.text('Indie', findRichText: true), findsWidgets);
  }

  Future<void> compose(WidgetTester tester) async {
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'ind',
        selection: TextSelection.collapsed(offset: 3),
        composing: TextRange(start: 0, end: 3),
      ),
    );
    await tester.pump();
  }

  testWidgets("the number pad's Enter picks the highlighted name", (
    tester,
  ) async {
    await genreSuggestions(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.numpadEnter);
    await tester.pump();
    expect(_text(tester, .genre), 'Indie');
  });

  testWidgets('Enter while composing does not pick a name', (tester) async {
    await genreSuggestions(tester);
    await compose(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(_text(tester, .genre), 'ind');
    expect(find.text('Indie', findRichText: true), findsWidgets);
  });

  testWidgets('Esc while composing keeps the list', (tester) async {
    await genreSuggestions(tester);
    await compose(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Indie', findRichText: true), findsWidgets);
    expect(find.text('Edit song info'), findsOneWidget);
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
          (ref) => _SlowNames(
            DriftTagEditorStore(h.db, traitsOf: testTraitsOf),
            names,
          ),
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

  testWidgets('Esc on the separators page returns to the form', (tester) async {
    final h = await pumpLibrary(tester, overrides: [tagSplitPageOverride]);
    final id = await _add(tester, h, 'a.mp3', _song);
    await _open(tester, h, [id]);
    await _type(tester, .genre, 'Pop; Rock');
    await tester.ensureVisible(find.text('Separators'));
    await tester.pump();
    await tester.tap(find.text('Separators'));
    await _io(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await _io(tester);
    expect(find.byType(GenreSplitPage), findsNothing);
    expect(_text(tester, .genre), 'Pop; Rock');
  });

  testWidgets('a form opened as a page stays a page in a wider window', (
    tester,
  ) async {
    final h = await pumpLibrary(tester, width: 900);
    final id = await _add(tester, h, 'a.mp3', _song);
    await _open(tester, h, [id]);
    await _type(tester, .title, 'Other');
    Color? fill() =>
        tester.widget<TextField>(_field(.title)).decoration!.fillColor;
    final before = fill();
    tester.view.physicalSize = Size(1400, tester.view.physicalSize.height);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(_text(tester, .title), 'Other');
    expect(fill(), before);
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
      find.text('Saved · The song joined the existing album “Weezer” (1 song)'),
      findsOneWidget,
    );
  });

  Future<void> askWhichAlbum(WidgetTester tester, double width) async {
    final h = await pumpLibrary(tester, width: width);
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
  }

  testWidgets('the album question lines its covers up with the title', (
    tester,
  ) async {
    await askWhichAlbum(tester, 393);
    final title = tester.getTopLeft(find.text('Choose an album')).dx;
    final cover = find.descendant(
      of: find.widgetWithText(KMediaCard, 'Weezer • 2001').last,
      matching: find.byType(AlbumCover),
    );
    expect(title, 24);
    expect(tester.getTopLeft(cover).dx, title);
  });

  testWidgets('the album rows keep off the dialog edges on desktop', (
    tester,
  ) async {
    await askWhichAlbum(tester, _desktop);
    final card = find.widgetWithText(KMediaCard, 'Weezer • 2001').last;
    final list = find.ancestor(of: card, matching: find.byType(ListView)).first;
    expect(tester.getTopLeft(card).dx - tester.getTopLeft(list).dx, KSpace.x2);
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

  testWidgets('Save keeps its size and says it is saving', (tester) async {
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
    service.hold = Completer<void>();
    final button = find.ancestor(of: _save, matching: find.byType(Tooltip));
    final size = tester.getSize(button);
    await tester.tap(_save);
    await tester.pump();
    expect(tester.getSize(button), size);
    expect(find.bySemanticsLabel(RegExp(r'^Saving$')), findsOneWidget);
    service.hold!.complete();
    await _io(tester);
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
      find.text('Skipped 1 song: 1 song with a missing file'),
      findsOneWidget,
    );
    await _type(tester, .genre, 'Folk');
    await lose(b);
    await _tapSave(tester, h);
    expect(
      find.text('Song info saved. Skipped 1 song: 1 song with a missing file'),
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

  testWidgets('a plugin song keeps the number fields it has an edit on', (
    tester,
  ) async {
    final h = await pumpLibrary(tester);
    final plugin = await addSource(
      h.db,
      kind: SourceKind.plugin,
      name: 'Audius',
    );
    final id = await _add(tester, h, 'D7KyD', _song, sourceId: plugin);
    await (h.db.update(h.db.tracks)..where((t) => t.id.equals(id))).write(
      const TracksCompanion(inLibrary: Value(1)),
    );
    await pumpFuture(
      tester,
      _realService(h.db).save([
        TrackEditOp(TrackId(id), set: {TrackEditField.discTotal: '2'}),
      ]),
    );
    await _open(tester, h, [id]);
    expect(
      find.byKey(const ValueKey(TrackEditField.discTotal)),
      findsOneWidget,
    );
  });

  testWidgets('no editable song: a message and no screen', (tester) async {
    final h = await pumpLibrary(tester);
    await _open(tester, h, [999]);
    expect(find.textContaining('No song left to edit.'), findsOneWidget);
    expect(_save, findsNothing);
  });

  Finder undoIn(TrackEditField f) => find.descendant(
    of: find.byKey(ValueKey(f)),
    matching: find.byType(KIconButton),
  );

  Future<void> blur(WidgetTester tester) async {
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
  }

  Future<void> suggest(WidgetTester tester, LibraryHarness h) async {
    await tester.pump(const Duration(milliseconds: 200));
    await h.settle(tester);
  }

  Future<void> saveEdit(
    WidgetTester tester,
    LibraryHarness h,
    int id,
    Map<TrackEditField, String?> set,
  ) => pumpFuture(
    tester,
    _realService(h.db).save([TrackEditOp(TrackId(id), set: set)]),
  );

  Future<(LibraryHarness, int, int)> mixedGenres(WidgetTester tester) async {
    final h = await pumpLibrary(tester);
    final a = await _add(tester, h, 'a.mp3', _song);
    final b = await _add(
      tester,
      h,
      'b.mp3',
      const TagFields(title: 'B', genres: ['Folk']),
    );
    await _open(tester, h, [a, b]);
    return (h, a, b);
  }

  testWidgets('album covers that cannot be read still ask, then unlock', (
    tester,
  ) async {
    final h = await pumpLibrary(
      tester,
      overrides: [
        trackRowLoaderProvider.overrideWithValue(
          (ids) async => throw StateError('no rows'),
        ),
      ],
    );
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
    expect(tester.widget<TextField>(_field(.album)).enabled, isTrue);
    expect(_canSave(tester), isTrue);
  });

  testWidgets('a failing read after the write never says nothing changed', (
    tester,
  ) async {
    late LibraryHarness h;
    h = await pumpLibrary(
      tester,
      overrides: [
        trackEditsServiceProvider.overrideWithValue(
          _Fixed(
            TrackEditsSaved(
              saved: [TrackId(1)],
              mergedInto: {AlbumKey('a', 'b'): 1},
            ),
          ),
        ),
        tagEditorStoreProvider.overrideWith(
          (ref) => _Albums(
            () => DriftTagEditorStore(h.db, traitsOf: testTraitsOf),
            (key) async => throw StateError('busy'),
          ),
        ),
      ],
    );
    final id = await _add(tester, h, 'a.mp3', _song);
    await _open(tester, h, [id]);
    await _type(tester, .genre, 'Folk');
    await _tapSave(tester, h);
    expect(find.text('Could not save'), findsNothing);
    expect(find.text('Song info saved'), findsOneWidget);
  });

  testWidgets('several albums joined: every saved song is counted', (
    tester,
  ) async {
    late LibraryHarness h;
    h = await pumpLibrary(
      tester,
      overrides: [
        trackEditsServiceProvider.overrideWithValue(
          _Fixed(
            TrackEditsSaved(
              saved: [TrackId(1), TrackId(2), TrackId(3)],
              mergedInto: {AlbumKey('a', 'hits'): 1, AlbumKey('b', 'hits'): 1},
            ),
          ),
        ),
        tagEditorStoreProvider.overrideWith(
          (ref) => _Albums(
            () => DriftTagEditorStore(h.db, traitsOf: testTraitsOf),
            (key) async => (title: 'Hits', songs: key.artistKey == 'a' ? 3 : 2),
          ),
        ),
      ],
    );
    final ids = [
      for (final n in ['a', 'b', 'c'])
        await _add(tester, h, '$n.mp3', TagFields(title: n)),
    ];
    await _open(tester, h, ids);
    await _type(tester, .album, 'Hits');
    await _tapSave(tester, h);
    expect(
      find.text(
        'Info of 3 songs saved'
        ' · 1 song joined the existing album “Hits” (2 songs)'
        ' · 1 song joined the existing album “Hits” (1 song)',
      ),
      findsOneWidget,
    );
  });

  testWidgets('one album joined by part of the songs: all are counted', (
    tester,
  ) async {
    late LibraryHarness h;
    h = await pumpLibrary(
      tester,
      overrides: [
        trackEditsServiceProvider.overrideWithValue(
          _Fixed(
            TrackEditsSaved(
              saved: [TrackId(1), TrackId(2), TrackId(3)],
              mergedInto: {AlbumKey('a', 'hits'): 2},
            ),
          ),
        ),
        tagEditorStoreProvider.overrideWith(
          (ref) => _Albums(
            () => DriftTagEditorStore(h.db, traitsOf: testTraitsOf),
            (key) async => (title: 'Hits', songs: 3),
          ),
        ),
      ],
    );
    final ids = [
      for (final n in ['a', 'b', 'c'])
        await _add(tester, h, '$n.mp3', TagFields(title: n)),
    ];
    await _open(tester, h, ids);
    await _type(tester, .album, 'Hits');
    await _tapSave(tester, h);
    expect(
      find.text(
        'Info of 3 songs saved'
        ' · 2 songs joined the existing album “Hits” (1 song)',
      ),
      findsOneWidget,
    );
  });

  testWidgets('more than three albums joined are one total, unread', (
    tester,
  ) async {
    late LibraryHarness h;
    var reads = 0;
    h = await pumpLibrary(
      tester,
      overrides: [
        trackEditsServiceProvider.overrideWithValue(
          _Fixed(
            TrackEditsSaved(
              saved: [TrackId(1), TrackId(2), TrackId(3), TrackId(4)],
              mergedInto: {
                for (final a in ['a', 'b', 'c', 'd']) AlbumKey(a, 'hits'): 1,
              },
            ),
          ),
        ),
        tagEditorStoreProvider.overrideWith(
          (ref) => _Albums(
            () => DriftTagEditorStore(h.db, traitsOf: testTraitsOf),
            (key) async {
              reads++;
              return (title: 'Hits', songs: 2);
            },
          ),
        ),
      ],
    );
    final ids = [
      for (final n in ['a', 'b', 'c', 'd'])
        await _add(tester, h, '$n.mp3', TagFields(title: n)),
    ];
    await _open(tester, h, ids);
    await _type(tester, .album, 'Hits');
    await _tapSave(tester, h);
    expect(
      find.text('Info of 4 songs saved · 4 songs joined 4 existing albums'),
      findsOneWidget,
    );
    expect(reads, 0);
  });

  for (final (moved, line) in [
    (true, 'Song info saved · The custom album cover moved to the new name'),
    (
      false,
      'Song info saved · The album split in 2; the custom cover stays on the '
          'old name',
    ),
  ]) {
    testWidgets('a custom cover ${moved ? 'moves' : 'stays'}: said', (
      tester,
    ) async {
      final h = await pumpLibrary(
        tester,
        overrides: [
          trackEditsServiceProvider.overrideWithValue(
            _Fixed(
              TrackEditsSaved(
                saved: [TrackId(1)],
                albumCoversMoved: moved
                    ? {AlbumKey('a', 'b'): AlbumKey('a', 'c')}
                    : const {},
                albumCoversKept: moved ? const {} : {AlbumKey('a', 'b')},
              ),
            ),
          ),
        ],
      );
      final id = await _add(tester, h, 'a.mp3', _song);
      await _open(tester, h, [id]);
      await _type(tester, .album, 'Other');
      await _tapSave(tester, h);
      expect(find.text(line), findsOneWidget);
    });
  }

  testWidgets('blanks do not touch a mixed field; emptying it clears', (
    tester,
  ) async {
    final (h, a, b) = await mixedGenres(tester);
    await _type(tester, .genre, '  ');
    expect(_canSave(tester), isFalse);
    expect(find.textContaining('Writes to'), findsNothing);
    await _type(tester, .genre, 'x');
    await _type(tester, .genre, ' ');
    expect(find.text('Clears it in 2 songs'), findsOneWidget);
    await _tapSave(tester, h);
    for (final id in [a, b]) {
      expect(await _editsOf(tester, h, id), {TrackEditField.genre: null});
    }
  });

  testWidgets('after ↶ blanks on a mixed field still give the original', (
    tester,
  ) async {
    final h = await pumpLibrary(tester);
    final a = await _add(
      tester,
      h,
      'a.mp3',
      const TagFields(title: 'A', genres: ['Rock']),
    );
    final b = await _add(
      tester,
      h,
      'b.mp3',
      const TagFields(title: 'B', genres: ['Pop']),
    );
    await saveEdit(tester, h, b, {TrackEditField.genre: 'Rock'});
    await _open(tester, h, [a, b]);
    await tester.ensureVisible(undoIn(.genre));
    await tester.pump();
    await tester.tap(undoIn(.genre));
    await tester.pump();
    await _type(tester, .genre, ' ');
    expect(find.textContaining('Clears it'), findsNothing);
    await blur(tester);
    await _tapSave(tester, h);
    expect(await _editsOf(tester, h, b), isNot(contains(TrackEditField.genre)));
    expect(await _editsOf(tester, h, a), isNull);
  });

  testWidgets('after ↶ emptying a shared original clears every song', (
    tester,
  ) async {
    final h = await pumpLibrary(tester);
    final a = await _add(
      tester,
      h,
      'a.mp3',
      const TagFields(title: 'A', genres: ['Rock']),
    );
    final b = await _add(
      tester,
      h,
      'b.mp3',
      const TagFields(title: 'B', genres: ['Rock']),
    );
    await saveEdit(tester, h, b, {TrackEditField.genre: 'Pop'});
    await _open(tester, h, [a, b]);
    await tester.ensureVisible(undoIn(.genre));
    await tester.pump();
    await tester.tap(undoIn(.genre));
    await tester.pump();
    expect(_text(tester, .genre), 'Rock');
    await _type(tester, .genre, '');
    await _tapSave(tester, h);
    for (final id in [a, b]) {
      expect(await _editsOf(tester, h, id), {TrackEditField.genre: null});
    }
  });

  testWidgets('blanks at the ends are no change and go on leaving', (
    tester,
  ) async {
    final h = await pumpLibrary(tester);
    final id = await _add(tester, h, 'a.mp3', _song);
    await _open(tester, h, [id]);
    await _type(tester, .title, 'Riptide ');
    expect(_text(tester, .title), 'Riptide ');
    expect(_canSave(tester), isFalse);
    expect(find.textContaining('(changed)'), findsNothing);
    await blur(tester);
    expect(_text(tester, .title), 'Riptide');
  });

  testWidgets('a leading zero is no change to a number', (tester) async {
    final h = await pumpLibrary(tester);
    final id = await _add(tester, h, 'a.mp3', _song);
    await _open(tester, h, [id]);
    await _type(tester, .trackTotal, '04');
    expect(_canSave(tester), isFalse);
    expect(find.textContaining('(changed)'), findsNothing);
  });

  testWidgets('a song already holding the value is not counted as saved', (
    tester,
  ) async {
    final (h, _, _) = await mixedGenres(tester);
    await _type(tester, .genre, 'Folk');
    await _tapSave(tester, h);
    expect(
      find.text('Song info saved. 1 song was already like that'),
      findsOneWidget,
    );
  });

  testWidgets('nothing written and a song left out: both are said', (
    tester,
  ) async {
    final h = await pumpLibrary(
      tester,
      overrides: [
        trackEditsServiceProvider.overrideWithValue(
          _Fixed(TrackEditsSaved(skipped: {TrackId(2): .gone})),
        ),
      ],
    );
    final a = await _add(tester, h, 'a.mp3', _song);
    final b = await _add(tester, h, 'b.mp3', const TagFields(title: 'B'));
    await _open(tester, h, [a, b]);
    await _type(tester, .genre, 'Folk');
    await _tapSave(tester, h);
    expect(
      find.text(
        'No song was saved. 1 song was already like that. '
        'Skipped 1 song: 1 song no longer in the library',
      ),
      findsOneWidget,
    );
  });

  testWidgets('nothing to change closes without a message', (tester) async {
    final h = await pumpLibrary(
      tester,
      overrides: [
        pluginTrackRebuilderProvider.overrideWithValue(
          TagTrackRebuilder(() => LibraryReadRules.defaults),
        ),
      ],
    );
    final plugin = await addSource(
      h.db,
      kind: SourceKind.plugin,
      name: 'Audius',
    );
    final id = await _add(tester, h, 'D7KyD', _song, sourceId: plugin);
    await (h.db.update(h.db.tracks)..where((t) => t.id.equals(id))).write(
      const TracksCompanion(inLibrary: Value(1)),
    );
    await _open(tester, h, [id]);
    await _type(tester, .title, '');
    // A plugin song has no file name to show instead.
    expect(find.textContaining('file name'), findsNothing);
    await _tapSave(tester, h);
    expect(find.text('Edit song info'), findsNothing);
    expect(find.text('Could not save'), findsNothing);
    expect(find.textContaining('saved'), findsNothing);
  });

  testWidgets('desktop: a list made for older text picks nothing', (
    tester,
  ) async {
    final h = await pumpLibrary(tester, width: _desktop);
    final id = await _add(tester, h, 'a.mp3', _song);
    await _add(
      tester,
      h,
      'b.mp3',
      const TagFields(title: 'B', artists: ['Adam Lambert']),
    );
    await _open(tester, h, [id]);
    await tester.tap(_field(.artist));
    await _type(tester, .artist, 'Ad');
    await suggest(tester, h);
    // A row is selected, so Enter would pick it.
    expect(
      find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.selected == true,
      ),
      findsOneWidget,
    );
    await _type(tester, .artist, 'Adele; ');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(_text(tester, .artist), 'Adele; ');
  });

  testWidgets('a stale row is not picked, and ↶ closes the list', (
    tester,
  ) async {
    final h = await pumpLibrary(tester);
    final id = await _add(tester, h, 'a.mp3', _song);
    await _add(
      tester,
      h,
      'b.mp3',
      const TagFields(title: 'B', artists: ['Adam Lambert']),
    );
    await _open(tester, h, [id]);
    final row = find.text('Adam Lambert', findRichText: true);
    await _type(tester, .artist, 'Ad');
    await suggest(tester, h);
    await _type(tester, .artist, 'Adele; Ada');
    await tester.tap(row);
    await tester.pump();
    expect(_text(tester, .artist), 'Adele; Ada');
    await suggest(tester, h);
    expect(row, findsOneWidget);
    await tester.tap(undoIn(.artist));
    await tester.pump();
    expect(row, findsNothing);
    expect(_text(tester, .artist), 'Vance Joy');
  });

  testWidgets('several songs: ↶ on Total never touches a track number', (
    tester,
  ) async {
    final h = await pumpLibrary(tester);
    final a = await _add(tester, h, 'a.mp3', _song);
    final b = await _add(tester, h, 'b.mp3', _song);
    await saveEdit(tester, h, a, {TrackEditField.trackNo: '3'});
    await _open(tester, h, [a, b]);
    // Only the hidden number is edited: nothing to take back here.
    expect(undoIn(.trackTotal), findsNothing);
    expect(
      find.byWidgetPredicate(
        (w) => w is KIconButton && w.tooltip == 'Restore the original value',
      ),
      findsNothing,
    );
    Navigator.of(tester.element(_save)).pop();
    await tester.pumpAndSettle();
    await saveEdit(tester, h, a, {TrackEditField.trackTotal: '12'});
    await _open(tester, h, [a, b]);
    final undo = find.byWidgetPredicate(
      (w) => w is KIconButton && w.tooltip == 'Restore the original value',
    );
    await tester.ensureVisible(undo);
    await tester.pump();
    await tester.tap(undo);
    await tester.pump();
    await _tapSave(tester, h);
    expect(await _editsOf(tester, h, a), {TrackEditField.trackNo: '3'});
  });

  for (final several in [false, true]) {
    testWidgets('after ↶ a blank added keeps the ↶, several: $several', (
      tester,
    ) async {
      final h = await pumpLibrary(tester);
      const rock = TagFields(title: 'A', genres: ['Rock']);
      final a = await _add(tester, h, 'a.mp3', rock);
      final b = several ? await _add(tester, h, 'b.mp3', rock) : a;
      await saveEdit(tester, h, b, {TrackEditField.genre: 'Pop'});
      await _open(tester, h, {a, b}.toList());
      await tester.ensureVisible(undoIn(.genre));
      await tester.pump();
      await tester.tap(undoIn(.genre));
      await tester.pump();
      await _type(tester, .genre, 'Rock ');
      await blur(tester);
      await _tapSave(tester, h);
      expect(await _editsOf(tester, h, b), isNull);
    });
  }

  testWidgets('after ↶ picking the language already shown keeps the ↶', (
    tester,
  ) async {
    final h = await pumpLibrary(tester);
    final id = await _add(tester, h, 'a.mp3', _song);
    await saveEdit(tester, h, id, {TrackEditField.language: 'jpn'});
    await _open(tester, h, [id]);
    // The language field has no key: its ↶ is the only one on the form.
    final undo = find.byWidgetPredicate(
      (w) => w is KIconButton && w.icon == KIcons.undo,
    );
    await tester.ensureVisible(undo);
    await tester.pump();
    await tester.tap(undo);
    await tester.pump();
    await tester.ensureVisible(find.text('Not set'));
    await tester.pump();
    await tester.tap(find.text('Not set'));
    await _io(tester);
    await tester.tap(find.text('Not set').last);
    await _io(tester);
    await _tapSave(tester, h);
    expect(await _editsOf(tester, h, id), isNull);
  });

  testWidgets('choosing the guessed language saves it', (tester) async {
    final h = await pumpLibrary(tester);
    final id = await _add(tester, h, 'a.mp3', _song);
    await (h.db.update(h.db.tracks)..where((t) => t.id.equals(id))).write(
      const TracksCompanion(language: Value('eng'), languageDetected: Value(1)),
    );
    await _open(tester, h, [id]);
    await tester.ensureVisible(find.text('Language'));
    await tester.pump();
    await tester.tap(find.text('Language'));
    await _io(tester);
    await tester.tap(find.text('English'));
    await _io(tester);
    await _tapSave(tester, h);
    expect(await _editsOf(tester, h, id), {TrackEditField.language: 'eng'});
    final row = await (h.db.select(
      h.db.tracks,
    )..where((t) => t.id.equals(id))).getSingle();
    expect(row.languageDetected, 0);
  });

  testWidgets('a total below any song number is refused', (tester) async {
    final h = await pumpLibrary(tester);
    final ids = [
      for (final n in [3, 10])
        await _add(
          tester,
          h,
          '$n.mp3',
          TagFields(title: '$n', trackNo: n, trackTotal: 12),
        ),
    ];
    await _open(tester, h, ids);
    await _type(tester, .trackTotal, '5');
    expect(find.text('Track number is above the total (5)'), findsOneWidget);
    expect(_canSave(tester), isFalse);
    await _type(tester, .trackTotal, '10');
    expect(_canSave(tester), isTrue);
    await _type(tester, .trackTotal, '');
    expect(_canSave(tester), isTrue);
  });

  testWidgets('a ↶ that puts a number above its total is refused', (
    tester,
  ) async {
    final h = await pumpLibrary(tester);
    final ids = [
      for (final total in [4, 8])
        await _add(
          tester,
          h,
          '$total.mp3',
          TagFields(title: '$total', trackNo: 1, trackTotal: total),
        ),
    ];
    const edits = [
      {TrackEditField.trackNo: '3', TrackEditField.trackTotal: '12'},
      {TrackEditField.trackNo: '9', TrackEditField.trackTotal: '12'},
    ];
    for (final (i, id) in ids.indexed) {
      await saveEdit(tester, h, id, edits[i]);
    }
    await _open(tester, h, ids);
    expect(find.textContaining('above the total'), findsNothing);
    final undo = find.byWidgetPredicate(
      (w) => w is KIconButton && w.tooltip == 'Restore the original value',
    );
    await tester.ensureVisible(undo);
    await tester.pump();
    await tester.tap(undo);
    await tester.pump();
    // Song by song: 3 of 4 holds, 9 of 8 does not.
    expect(find.text('Track number is above the total (8)'), findsOneWidget);
    expect(_canSave(tester), isFalse);
    for (final (i, id) in ids.indexed) {
      expect(await _editsOf(tester, h, id), edits[i]);
    }
  });

  testWidgets('the original line reads every song', (tester) async {
    final h = await pumpLibrary(tester);
    final a = await _add(
      tester,
      h,
      'a.mp3',
      const TagFields(title: 'A', genres: ['Rock']),
    );
    final b = await _add(
      tester,
      h,
      'b.mp3',
      const TagFields(title: 'B', genres: ['Pop']),
    );
    await saveEdit(tester, h, b, {TrackEditField.genre: 'Rock'});
    await _open(tester, h, [a, b]);
    expect(find.text('In the file: multiple values'), findsOneWidget);
  });

  testWidgets('songs of two sources say "Original"; a number pair too', (
    tester,
  ) async {
    final h = await pumpLibrary(tester);
    final server = await addSource(
      h.db,
      kind: SourceKind.subsonic,
      name: 'Server',
    );
    final a = await _add(tester, h, 'a.mp3', _song);
    final b = await _add(tester, h, 'song-2', _song, sourceId: server);
    await saveEdit(tester, h, a, {
      TrackEditField.genre: 'Folk',
      TrackEditField.discNo: '2',
    });
    await _open(tester, h, [a, b]);
    expect(
      find.text('Each song keeps its own value · Original: Indie'),
      findsOneWidget,
    );
    expect(
      find.text('Each song keeps its own value · Original: (empty)'),
      findsOneWidget,
    );
  });

  testWidgets('a song gone between the two reads is said', (tester) async {
    late LibraryHarness h;
    h = await pumpLibrary(
      tester,
      overrides: [
        tagEditorStoreProvider.overrideWith(
          (ref) => DriftTagEditorStore(
            h.db,
            traitsOf: testTraitsOf,
            infos: (db, ids) async => [
              for (final i in await loadTrackInfos(db, ids))
                if (i.id != ids.last) i,
            ],
          ),
        ),
      ],
    );
    final a = await _add(tester, h, 'a.mp3', _song);
    final b = await _add(tester, h, 'b.mp3', const TagFields(title: 'B'));
    await _open(tester, h, [a, b]);
    expect(
      find.text('Skipped 1 song: 1 song no longer in the library'),
      findsOneWidget,
    );
  });

  testWidgets('a short mobile screen keeps the typed field above the list', (
    tester,
  ) async {
    final h = await pumpLibrary(tester, width: 915, height: 412);
    final id = await _add(tester, h, 'a.mp3', _song);
    for (final n in ['Ad One', 'Ad Two', 'Ad Three', 'Ad Four', 'Ad Five']) {
      await _add(tester, h, '$n.mp3', TagFields(title: n, artists: [n]));
    }
    await _open(tester, h, [id]);
    tester.view.viewInsets = const FakeViewPadding(bottom: 200);
    await tester.pumpAndSettle();
    await tester.tap(_field(.artist));
    await _type(tester, .artist, 'Ad');
    await suggest(tester, h);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final list = tester.getTopLeft(find.text('Artists in the library'));
    final field = tester.getRect(_field(.artist));
    expect(field.top, greaterThanOrEqualTo(64));
    expect(field.bottom, lessThanOrEqualTo(list.dy + 1));
  });

  testWidgets('desktop: the list stays in the window and follows ↓', (
    tester,
  ) async {
    final h = await pumpLibrary(tester, width: _desktop, height: 900);
    final id = await _add(tester, h, 'a.mp3', _song);
    for (var i = 1; i <= 6; i++) {
      await _add(tester, h, '$i.mp3', TagFields(title: '$i', genres: ['G$i']));
    }
    await _open(tester, h, [id]);
    await tester.ensureVisible(_field(.genre));
    await tester.pump();
    await _type(tester, .genre, '');
    await blur(tester);
    // At the foot of the form: no room for the list below it.
    await Scrollable.ensureVisible(
      tester.element(_field(.genre)),
      alignment: 1,
    );
    await tester.pumpAndSettle();
    await tester.tap(_field(.genre));
    await suggest(tester, h);
    final list = find.ancestor(
      of: find.text('G1', findRichText: true),
      matching: find.byType(ListView),
    );
    final rect = tester.getRect(list);
    expect(rect.top, greaterThanOrEqualTo(0));
    expect(rect.bottom, lessThanOrEqualTo(tester.getRect(_field(.genre)).top));
    for (var i = 0; i < 6; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
    }
    final row = tester.getRect(find.text('G6', findRichText: true));
    expect(row.bottom, lessThanOrEqualTo(rect.bottom));
  });

  testWidgets('desktop: a new list starts at its first row', (tester) async {
    final h = await pumpLibrary(tester, width: _desktop, height: 900);
    final id = await _add(tester, h, 'a.mp3', _song);
    for (var i = 1; i <= 6; i++) {
      await _add(
        tester,
        h,
        '$i.mp3',
        TagFields(title: '$i', artists: ['Anna $i']),
      );
    }
    await _open(tester, h, [id]);
    await tester.tap(_field(.artist));
    await _type(tester, .artist, 'An');
    await suggest(tester, h);
    for (var i = 0; i < 5; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
    }
    final scroll = tester
        .widget<ListView>(
          find.descendant(
            of: find.byType(TextFieldTapRegion),
            matching: find.byType(ListView),
          ),
        )
        .controller!;
    expect(scroll.offset, greaterThan(0));
    await _type(tester, .artist, 'Ann');
    await suggest(tester, h);
    await tester.pumpAndSettle();
    expect(scroll.offset, 0);
  });

  testWidgets('a long album name never pushes the album rows out', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final h = await pumpLibrary(tester);
    final name = 'A very long album name ' * 12;
    for (final year in [1994, 2001]) {
      await _add(
        tester,
        h,
        '$year/a.mp3',
        TagFields(
          title: 'Old $year',
          artists: const ['Weezer'],
          album: name.trim(),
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
    await _type(tester, .album, name.trim());
    await _tapSave(tester, h);
    final own = find.text('Another album of the same name');
    await tester.scrollUntilVisible(
      own,
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(own);
    await _io(tester);
    expect(await _editsOf(tester, h, id), isNotNull);
  });

  testWidgets('a refused clipboard never says the path was copied', (
    tester,
  ) async {
    final h = await pumpLibrary(tester);
    final id = await _add(tester, h, 'a.mp3', _song);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          throw PlatformException(code: 'denied');
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await _open(tester, h, [id]);
    final copy = byIconButton('Copy path');
    await tester.scrollUntilVisible(
      copy,
      300,
      scrollable: find
          .descendant(
            of: find.byType(CustomScrollView).last,
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    await tester.tap(copy);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNotNull);
    expect(find.text('Could not copy'), findsOneWidget);
    expect(find.text('Path copied'), findsNothing);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('labels sit inside their fields; full path; down arrow', (
    tester,
  ) async {
    final h = await pumpLibrary(tester);
    final id = await _add(tester, h, 'a.mp3', _song);
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    await _open(tester, h, [id]);
    for (final f in [TrackEditField.title, TrackEditField.comment]) {
      final label = f == .title ? 'Title' : 'Comment';
      final top = tester.getTopLeft(find.text(label, findRichText: true)).dy;
      final box = tester.getTopLeft(
        find.descendant(
          of: find.byKey(ValueKey(f)),
          matching: find.byType(InputDecorator),
        ),
      );
      expect(top, greaterThanOrEqualTo(box.dy), reason: label);
    }
    // The number pair is as high as the year.
    Size box(TrackEditField f) => tester.getSize(
      find
          .ancestor(
            of: find.byKey(ValueKey(f)),
            matching: find.byType(InputDecorator),
          )
          .last,
    );
    expect(
      box(.trackNo).height,
      tester
          .getSize(
            find.descendant(
              of: find.byKey(const ValueKey(TrackEditField.releaseDate)),
              matching: find.byType(InputDecorator),
            ),
          )
          .height,
    );
    expect(find.byIcon(KIcons.collapse), findsOneWidget);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -3000));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(KIcons.copy));
    await tester.pump();
    expect(copied, '/music/${h.sourceId}/a.mp3');
  });

  testWidgets('a mark that is a separator is not said to keep', (tester) async {
    final h = await pumpLibrary(
      tester,
      overrides: [
        currentReadRulesProvider.overrideWithValue(
          LibraryReadRules(separators: [...defaultArtistSeparators, '&']),
        ),
      ],
    );
    final id = await _add(tester, h, 'a.mp3', _song);
    await _open(tester, h, [id]);
    await _type(tester, .artist, 'A & B');
    expect(find.text('Shows as 2 artists'), findsOneWidget);
    expect(find.textContaining('does not split'), findsNothing);
  });

  testWidgets('the split note names only the marks that do not split', (
    tester,
  ) async {
    final h = await pumpLibrary(tester);
    final id = await _add(tester, h, 'a.mp3', _song);
    await _open(tester, h, [id]);
    await _type(tester, .artist, 'A & B');
    expect(find.textContaining('“&” does not split'), findsOneWidget);
    await _type(tester, .artist, 'A, B & C');
    expect(find.textContaining('“,” and “&” do not split'), findsOneWidget);
  });

  testWidgets('a mark inside a longer separator is not said to keep', (
    tester,
  ) async {
    final h = await pumpLibrary(
      tester,
      overrides: [
        currentReadRulesProvider.overrideWithValue(
          LibraryReadRules(separators: [...defaultArtistSeparators, '&&']),
        ),
      ],
    );
    final id = await _add(tester, h, 'a.mp3', _song);
    await _open(tester, h, [id]);
    await _type(tester, .artist, 'A && B');
    expect(find.text('Shows as 2 artists'), findsOneWidget);
    expect(find.textContaining('does not split'), findsNothing);
  });

  testWidgets('a field in error says so to a screen reader', (tester) async {
    final handle = tester.ensureSemantics();
    final h = await pumpLibrary(tester);
    final id = await _add(tester, h, 'a.mp3', _song);
    await _open(tester, h, [id]);
    await _type(tester, .releaseDate, '1');
    SemanticsValidationResult said(TrackEditField f) =>
        tester.getSemantics(_field(f)).validationResult;
    expect(said(.releaseDate), SemanticsValidationResult.invalid);
    expect(said(.title), SemanticsValidationResult.none);
    handle.dispose();
  });

  testWidgets('a year typed digit by digit keeps its keyboard', (tester) async {
    final h = await pumpLibrary(tester);
    final id = await _add(tester, h, 'a.mp3', _song);
    await _open(tester, h, [id]);
    await tester.ensureVisible(_field(.releaseDate));
    await tester.showKeyboard(_field(.releaseDate));
    final editable = find.descendant(
      of: _field(.releaseDate),
      matching: find.byType(EditableText),
    );
    final before = tester.state<EditableTextState>(editable);
    for (final text in ['2', '20', '202', '2026']) {
      tester.testTextInput.updateEditingValue(
        TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
        ),
      );
      await tester.pump();
      expect(tester.state<EditableTextState>(editable), same(before));
    }
    expect(_text(tester, .releaseDate), '2026');
  });

  testWidgets('a number pair keeps its ring while typing', (tester) async {
    final h = await pumpLibrary(tester);
    final id = await _add(tester, h, 'a.mp3', _song);
    await _open(tester, h, [id]);
    bool ring() => tester
        .widget<InputDecorator>(
          find
              .ancestor(
                of: _field(.trackNo),
                matching: find.byType(InputDecorator),
              )
              .last,
        )
        .isFocused;
    await tester.ensureVisible(_field(.trackNo));
    await tester.pump();
    await tester.tap(_field(.trackNo));
    await tester.pump();
    expect(ring(), isTrue);
    await _type(tester, .trackNo, '2');
    expect(ring(), isTrue);
    await blur(tester);
    expect(ring(), isFalse);
  });

  testWidgets('both numbers of a wrong pair say they are invalid', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final h = await pumpLibrary(tester);
    final id = await _add(tester, h, 'a.mp3', _song);
    await _open(tester, h, [id]);
    await _type(tester, .trackNo, '14');
    for (final f in [TrackEditField.trackNo, TrackEditField.trackTotal]) {
      expect(
        tester.getSemantics(_field(f)).validationResult,
        SemanticsValidationResult.invalid,
        reason: f.name,
      );
    }
    handle.dispose();
  });

  testWidgets('names already in the field are not offered; five at most', (
    tester,
  ) async {
    final h = await pumpLibrary(tester);
    final id = await _add(tester, h, 'a.mp3', _song);
    for (var i = 1; i <= 7; i++) {
      await _add(tester, h, '$i.mp3', TagFields(title: '$i', artists: ['N$i']));
    }
    await _open(tester, h, [id]);
    await _type(tester, .artist, 'N1; ');
    await suggest(tester, h);
    expect(find.text('N1', findRichText: true), findsNothing);
    // The heading and the rows, built or not.
    expect(_suggestionRows(tester), 1 + 5);
  });

  testWidgets('desktop: six suggestions at most', (tester) async {
    final h = await pumpLibrary(tester, width: _desktop);
    final id = await _add(tester, h, 'a.mp3', _song);
    for (var i = 1; i <= 8; i++) {
      await _add(tester, h, '$i.mp3', TagFields(title: '$i', artists: ['N$i']));
    }
    await _open(tester, h, [id]);
    await tester.tap(_field(.artist));
    await _type(tester, .artist, 'N');
    await suggest(tester, h);
    expect(_suggestionRows(tester), 6);
  });

  testWidgets('from an album the Album group comes first', (tester) async {
    final h = await pumpLibrary(tester);
    final id = await _add(tester, h, 'a.mp3', _song);
    await _open(tester, h, [id], albumTitle: 'Dream Your Life Away');
    double top(TrackEditField f) =>
        tester.getTopLeft(find.byKey(ValueKey(f))).dy;
    expect(top(.album), lessThan(top(.artist)));
  });

  test('only a source with file names shows one, only a scanned one is '
      'unread', () async {
    final db = openTestDb();
    addTearDown(db.close);
    final ids = <int>[];
    for (final kind in [
      SourceKind.local,
      SourceKind.webdav,
      SourceKind.subsonic,
      SourceKind.plugin,
      'x-gone',
    ]) {
      final source = await addSource(db, kind: kind);
      ids.add(await addTrack(db, source, locator: 'a.mp3', title: 'a'));
    }
    await db.customStatement('UPDATE tracks SET in_library = 1');
    final data = await DriftTagEditorStore(
      db,
      traitsOf: testTraitsOf,
    ).load([for (final id in ids) TrackId(id)]);
    expect(
      {for (final s in data.songs) s.sourceKind: (s.hasFileName, s.unread)},
      {
        SourceKind.local: (true, false),
        SourceKind.webdav: (true, true),
        SourceKind.subsonic: (false, false),
        SourceKind.plugin: (false, false),
        'x-gone': (false, false),
      },
    );
  });

  testWidgets('a cloud song not read yet says so', (tester) async {
    final h = await pumpLibrary(
      tester,
      registry: ExtensionRegistry()..install(const [OnlineExtension()]),
    );
    final dav = await addSource(h.db, kind: SourceKind.webdav, name: 'Cloud');
    final id = await _add(
      tester,
      h,
      '01.m4a',
      const TagFields(title: '01'),
      sourceId: dav,
    );
    await (h.db.update(h.db.tracks)..where((t) => t.id.equals(id))).write(
      const TracksCompanion(tagsVersion: Value(0)),
    );
    await _open(tester, h, [id]);
    expect(find.text('Waiting to read the info from Cloud'), findsOneWidget);
  });

  testWidgets('the screen opens in the field asked for', (tester) async {
    final h = await pumpLibrary(tester);
    final id = await _add(tester, h, 'a.mp3', _song);
    unawaited(
      openTagEditor(
        h.router.routerDelegate.navigatorKey.currentContext!,
        trackIds: [TrackId(id)],
        focus: .genre,
      ),
    );
    await _io(tester);
    expect(
      tester
          .widget<EditableText>(
            find.descendant(
              of: _field(.genre),
              matching: find.byType(EditableText),
            ),
          )
          .focusNode
          .hasFocus,
      isTrue,
    );
  });

  testWidgets('the sample rate has its unit', (tester) async {
    final h = await pumpLibrary(tester);
    final id = await _add(tester, h, 'a.mp3', _song);
    await pumpFuture(
      tester,
      (h.db.update(h.db.tracks)..where((t) => t.id.equals(id))).write(
        const TracksCompanion(sampleRate: Value(44100)),
      ),
    );
    await _open(tester, h, [id]);
    expect(find.text('44.1 kHz', skipOffstage: false), findsOneWidget);
  });

  test('a match at a word start beats an earlier one inside a word', () {
    final found = suggestNames(const [
      NameCount('Candy', 9),
      NameCount('Ban An', 1),
    ], 'an');
    expect([for (final m in found) m.name.name], ['Ban An', 'Candy']);
    expect(found.first.start, 4);
  });

  for (final (kind, name) in [
    (SourceKind.subsonic, 'Subsonic'),
    ('telegram', 'telegram'),
  ]) {
    testWidgets('a $kind song is named after its source', (tester) async {
      final h = await pumpLibrary(
        tester,
        registry: ExtensionRegistry()..install(const [OnlineExtension()]),
      );
      final server = await addSource(h.db, kind: kind, name: 'Server');
      final id = await _add(
        tester,
        h,
        'song-2',
        const TagFields(title: 'Two'),
        sourceId: server,
      );
      await _open(tester, h, [id]);
      expect(find.textContaining('Server · $name'), findsWidgets);
    });
  }

  for (final width in [412.0, _desktop]) {
    for (final (kind, locator, name) in [
      (SourceKind.subsonic, 'song-9', 'Blinding Lights'),
      (SourceKind.webdav, 'dir/dav.mp3', 'dav.mp3'),
      (SourceKind.local, 'dir/file.mp3', 'file.mp3'),
    ]) {
      testWidgets('width $width: a $kind song shows $name', (tester) async {
        final h = await pumpLibrary(
          tester,
          width: width,
          registry: ExtensionRegistry()..install(const [OnlineExtension()]),
        );
        final source = await addSource(h.db, kind: kind, name: 'Other');
        final id = await _add(
          tester,
          h,
          locator,
          const TagFields(title: 'Blinding Lights'),
          sourceId: source,
        );
        await _open(tester, h, [id]);
        // Under the page title at desktop width, next to the cover at 412.
        final box = width == _desktop
            ? find.ancestor(
                of: find.text('Edit song info'),
                matching: find.byType(Column),
              )
            : find.ancestor(
                of: find.byType(TagCovers),
                matching: find.byType(Row),
              );
        expect(
          find.descendant(of: box.first, matching: find.text(name)),
          findsOneWidget,
        );
      });
    }
  }
}
