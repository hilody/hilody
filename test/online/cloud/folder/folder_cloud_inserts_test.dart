import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/extension/state/registry_entries.dart';
import 'package:hilody/src/library/state/browse/selection_providers.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/ui/cloud/cloud_kinds.dart';
import 'package:hilody/src/online/ui/cloud/folder/folder_insert_layout.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/cloud_kinds.dart';
import '../../../support/cloud_lock.dart';
import '../../../support/fake_playback_commands.dart';
import 'folder_cloud_test_support.dart';

const _shells = [
  (name: 'mobile', width: 412.0),
  (name: 'desktop', width: 1300.0),
];

/// What the source has to put between the songs.
class _Rows extends Notifier<List<FolderInsert>> {
  @override
  List<FolderInsert> build() => const [];

  void set(List<FolderInsert> rows) => state = rows;
}

final _rowsProvider = NotifierProvider<_Rows, List<FolderInsert>>(_Rows.new);

FolderInsert _row(String name, int beforeSong, {double height = 40}) =>
    FolderInsert(
      beforeSong: beforeSong,
      key: ValueKey(name),
      builder: (_) => SizedBox(height: height, child: Text(name)),
    );

/// The WebDAV source with rows of its own, and what it was asked for.
CloudKind _kind(List<({String uid, String folderId})> asked) {
  final e = webdavKind.entry;
  return CloudKind(
    CloudSourceEntry(
      source: e.source,
      name: e.name,
      shortName: e.shortName,
      icon: e.icon,
      hint: e.hint,
      emptyText: e.emptyText,
      accountPage: e.accountPage,
      folderInserts: (ref, {required uid, required folderId}) {
        asked.add((uid: uid, folderId: folderId));
        return ref.watch(_rowsProvider);
      },
    ),
  );
}

List<CloudSongItem> _songs(int from, int to) => [
  for (var i = from; i < to; i++) webDavFile('dav-1', 'Song $i.flac'),
];

FakeFolderBrowse _onePage(int songs) => FakeFolderBrowse(
  onLevel: (_, _, _) async =>
      Ok(FolderBrowsePage(folders: const [], files: _songs(0, songs))),
);

Future<void> _show(
  WidgetTester tester,
  FolderCloudEnv env,
  List<FolderInsert> rows,
) async {
  env.container.read(_rowsProvider.notifier).set(rows);
  await tester.pumpAndSettle();
}

/// The texts of [names] as they stand on the page, top to bottom.
List<String> _order(WidgetTester tester, List<String> names) {
  final shown = [
    for (final name in names)
      if (find.text(name).evaluate().isNotEmpty) name,
  ];
  double y(String name) => tester.getTopLeft(find.text(name)).dy;
  return shown..sort((a, b) => y(a).compareTo(y(b)));
}

ScrollPosition _position(WidgetTester tester) => tester
    .state<ScrollableState>(
      find.descendant(
        of: find.byType(CustomScrollView),
        matching: find.byType(Scrollable),
      ),
    )
    .position;

void main() {
  testWidgets('a source without rows keeps the fixed-height list', (
    tester,
  ) async {
    await pumpFolderCloudPage(tester, adapters: {'dav-1': _onePage(3)});
    expect(find.byType(SliverFixedExtentList), findsOneWidget);
    expect(find.byType(SliverList), findsNothing);
  });

  for (final shell in _shells) {
    testWidgets('rows stand before their songs on ${shell.name}', (
      tester,
    ) async {
      final asked = <({String uid, String folderId})>[];
      final env = await pumpFolderCloudPage(
        tester,
        width: shell.width,
        kind: _kind(asked),
        adapters: {'dav-1': _onePage(3)},
      );
      expect(asked.last, (uid: 'dav-1', folderId: ''));
      await _show(tester, env, [
        _row('top', 0),
        _row('first', 2),
        _row('second', 2),
        _row('end', 3),
        _row('beyond', 4),
        _row('negative', -1),
      ]);
      expect(
        _order(tester, [
          'Song 0',
          'Song 1',
          'Song 2',
          'top',
          'first',
          'second',
          'end',
          'beyond',
          'negative',
        ]),
        ['top', 'Song 0', 'Song 1', 'first', 'second', 'Song 2', 'end'],
      );
    });

    testWidgets('a song below a row plays alone with its folder on '
        '${shell.name}', (tester) async {
      final env = await pumpFolderCloudPage(
        tester,
        width: shell.width,
        kind: _kind([]),
        adapters: {'dav-1': _onePage(3)},
      );
      await _show(tester, env, [_row('top', 0), _row('middle', 1)]);
      await tester.tap(find.text('Song 2'));
      await tester.pumpAndSettle();
      final call = env.playback.calls.single as PlayTracksCall;
      expect(call.tracks, hasLength(3));
      expect(call.startIndex, 2);
      expect(call.tracks.toSet(), hasLength(3));
    });
  }

  testWidgets('a row waits for the page that reaches it', (tester) async {
    final next = Completer<Result<FolderBrowsePage, SourceError>>();
    final browse = FakeFolderBrowse(
      onLevel: (_, pageToken, _) => pageToken == null
          ? Future.value(
              Ok(
                FolderBrowsePage(
                  folders: const [],
                  files: _songs(0, 2),
                  nextPageToken: 'two',
                ),
              ),
            )
          : next.future,
    );
    final env = await pumpFolderCloudPage(
      tester,
      kind: _kind([]),
      adapters: {'dav-1': browse},
      settle: false,
    );
    Future<void> frames() async {
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await frames();
    env.container.read(_rowsProvider.notifier).set([
      _row('one', 1),
      _row('boundary', 2),
      _row('later', 3),
      _row('never', 9),
    ]);
    await frames();
    const all = ['one', 'boundary', 'later', 'never'];
    expect(_order(tester, all), ['one']);

    next.complete(Ok(FolderBrowsePage(folders: const [], files: _songs(2, 4))));
    await tester.pumpAndSettle();
    expect(_order(tester, [...all, 'Song 1', 'Song 2', 'Song 3']), [
      'one',
      'Song 1',
      'boundary',
      'Song 2',
      'later',
      'Song 3',
    ]);
  });

  testWidgets('the top row shows in a folder whose pages hold no song yet', (
    tester,
  ) async {
    var page = 0;
    final env = await pumpFolderCloudPage(
      tester,
      kind: _kind([]),
      adapters: {
        'dav-1': FakeFolderBrowse(
          onLevel: (_, _, _) async => Ok(
            FolderBrowsePage(
              folders: const [],
              files: const [],
              nextPageToken: 'page ${++page}',
            ),
          ),
        ),
      },
    );
    await _show(tester, env, [_row('top', 0), _row('one', 1)]);
    expect(page, greaterThan(1));
    expect(find.text('top'), findsOneWidget);
    expect(find.text('one'), findsNothing);
  });

  testWidgets('rows stay while songs are selected elsewhere', (tester) async {
    final env = await pumpFolderCloudPage(
      tester,
      kind: _kind([]),
      adapters: {'dav-1': _onePage(2)},
    );
    await _show(tester, env, [_row('note', 0)]);

    env.container
        .read(librarySelectionProvider.notifier)
        .toggle(const TrackId(1));
    await tester.pumpAndSettle();
    expect(find.text('note'), findsOneWidget);
  });

  testWidgets('rows hide while the folder is searched', (tester) async {
    final env = await pumpFolderCloudPage(
      tester,
      kind: _kind([]),
      adapters: {'dav-1': _onePage(2)},
    );
    await _show(tester, env, [_row('note', 0)]);

    await tester.enterText(find.byType(TextField), 'Song');
    await tester.pumpAndSettle();
    expect(find.text('note', skipOffstage: false), findsNothing);

    await tester.enterText(find.byType(TextField), '');
    await tester.pumpAndSettle();
    expect(find.text('note'), findsOneWidget);
  });

  testWidgets('a locked source is not asked for rows', (tester) async {
    final locked = ValueNotifier(false);
    addTearDown(locked.dispose);
    final asked = <({String uid, String folderId})>[];
    final env = await pumpFolderCloudPage(
      tester,
      kind: _kind(asked),
      adapters: {'dav-1': _onePage(2)},
      extraOverrides: [cloudLockOverride(locked)],
    );
    await _show(tester, env, [_row('note', 0)]);

    locked.value = true;
    await tester.pumpAndSettle();
    expect(find.text('note', skipOffstage: false), findsNothing);
    asked.clear();
    env.container.read(_rowsProvider.notifier).set([_row('other', 0)]);
    await tester.pumpAndSettle();
    expect(asked, isEmpty);

    locked.value = false;
    await tester.pumpAndSettle();
    expect(find.text('other'), findsOneWidget);
  });

  testWidgets('locked and unlocked, a folder without rows keeps its list', (
    tester,
  ) async {
    final locked = ValueNotifier(false);
    addTearDown(locked.dispose);
    final e = _kind([]).entry;
    await pumpFolderCloudPage(
      tester,
      kind: CloudKind(
        CloudSourceEntry(
          source: e.source,
          name: e.name,
          shortName: e.shortName,
          icon: e.icon,
          hint: e.hint,
          emptyText: e.emptyText,
          accountPage: e.accountPage,
          folderInserts: (_, {required uid, required folderId}) => null,
        ),
      ),
      adapters: {'dav-1': _onePage(60)},
      extraOverrides: [cloudLockOverride(locked)],
    );
    final list = find.byType(SliverFixedExtentList, skipOffstage: false);
    final element = tester.element(list);
    for (final lock in [true, false]) {
      locked.value = lock;
      await tester.pumpAndSettle();
      expect(tester.element(list), same(element));
    }
  });

  testWidgets('a row that fails is left out and only its error type is '
      'logged', (tester) async {
    final logged = <String>[];
    final sub = Logger.root.onRecord.listen(
      (r) => logged.add('${r.loggerName}: ${r.message} ${r.error ?? ''}'),
    );
    addTearDown(sub.cancel);
    final env = await pumpFolderCloudPage(
      tester,
      kind: _kind([]),
      adapters: {'dav-1': _onePage(2)},
    );
    await _show(tester, env, [
      FolderInsert(
        beforeSong: 0,
        key: const ValueKey('broken'),
        builder: (_) => throw StateError('a private title'),
      ),
      _row('good', 0),
    ]);
    expect(tester.takeException(), isNull);
    expect(find.text('good'), findsOneWidget);
    expect(find.text('Song 0'), findsOneWidget);
    expect(
      logged,
      contains(
        'cloud.folder_inserts: folder insert failed: '
        'StateError ',
      ),
    );
    expect(logged.join(), isNot(contains('private')));
  });

  testWidgets('a row that fails further down leaves the songs in reach', (
    tester,
  ) async {
    final env = await pumpFolderCloudPage(
      tester,
      kind: _kind([]),
      adapters: {'dav-1': _onePage(2)},
    );
    env.container.read(_rowsProvider.notifier).set([
      FolderInsert(
        beforeSong: 0,
        key: const ValueKey('broken'),
        builder: (_) => Builder(builder: (_) => throw StateError('deep')),
      ),
    ]);
    await tester.pump();
    expect(tester.takeException(), isStateError);
    await tester.pump();
    final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
    expect(tester.getSize(find.byType(FiniteRow)).height, 800);
    expect(
      tester.getTopLeft(find.text('Song 0', skipOffstage: false)).dy,
      lessThan(2 * screen.longestSide),
    );
  });

  testWidgets('a source that fails to answer leaves the songs', (tester) async {
    final e = _kind([]).entry;
    final kind = CloudKind(
      CloudSourceEntry(
        source: e.source,
        name: e.name,
        shortName: e.shortName,
        icon: e.icon,
        hint: e.hint,
        emptyText: e.emptyText,
        accountPage: e.accountPage,
        folderInserts: (_, {required uid, required folderId}) =>
            throw StateError('no'),
      ),
    );
    await pumpFolderCloudPage(
      tester,
      kind: kind,
      adapters: {'dav-1': _onePage(2)},
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Song 1'), findsOneWidget);
  });

  testWidgets('rows that come and go above keep the song in view', (
    tester,
  ) async {
    final env = await pumpFolderCloudPage(
      tester,
      kind: _kind([]),
      adapters: {'dav-1': _onePage(60)},
    );
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -900));
    await tester.pumpAndSettle();
    final title = find.text('Song 16');
    final card = find.ancestor(of: title, matching: find.byType(KMediaCard));
    final element = tester.element(card);
    final before = tester.getTopLeft(title).dy;

    for (final rows in [
      [_row('far', 0)],
      [_row('far', 0), _row('near', 15)],
      [_row('near', 15)],
      <FolderInsert>[],
    ]) {
      final last = tester.getTopLeft(title).dy;
      await _show(tester, env, rows);
      expect((tester.getTopLeft(title).dy - last).abs(), lessThanOrEqualTo(40));
      expect(tester.element(card), same(element));
    }
    expect((tester.getTopLeft(title).dy - before).abs(), lessThanOrEqualTo(40));
  });

  for (final shell in _shells) {
    testWidgets('a late row above the view moves no song, one at the start '
        'shows, on ${shell.name} at 200 % text', (tester) async {
      final env = await pumpFolderCloudPage(
        tester,
        width: shell.width,
        textScale: 2,
        kind: _kind([]),
        adapters: {'dav-1': _onePage(60)},
      );
      final first = tester.getTopLeft(find.text('Song 0')).dy;
      await _show(tester, env, [_row('head', 0, height: 100)]);
      expect(tester.getTopLeft(find.text('head')).dy, lessThan(first + 1));
      expect(tester.getTopLeft(find.text('Song 0')).dy, first + 100);

      await tester.drag(find.byType(CustomScrollView), const Offset(0, -900));
      await tester.pumpAndSettle();
      final shown = tester
          .widgetList<KMediaCard>(find.byType(KMediaCard))
          .length;
      expect(shown, greaterThan(3));
      final title = find.textContaining(RegExp(r'^Song \d+$')).at(3);
      final name = tester.widget<Text>(title).data!;
      final index = int.parse(name.split(' ').last);
      final before = tester.getTopLeft(find.text(name)).dy;
      for (final rows in [
        // Above the view, in a built item and in one just above the song.
        [_row('head', 0, height: 300), _row('late', index - 4, height: 200)],
        [_row('late', index - 4, height: 20)],
        <FolderInsert>[],
      ]) {
        await _show(tester, env, rows);
        expect(
          tester.getTopLeft(find.text(name)).dy,
          moreOrLessEquals(before),
          reason: '$rows',
        );
      }
    });

    testWidgets('a tall row is shown whole on ${shell.name} at 200 % text', (
      tester,
    ) async {
      final env = await pumpFolderCloudPage(
        tester,
        width: shell.width == 412 ? 360 : shell.width,
        textScale: 2,
        kind: _kind([]),
        adapters: {'dav-1': _onePage(2)},
      );
      await _show(tester, env, [_row('card', 0, height: 939)]);
      final row = find.ancestor(
        of: find.text('card'),
        matching: find.byType(FiniteRow),
      );
      expect(tester.getSize(row).height, 939);
    });
  }

  for (final (name, wrap) in <(String, Widget Function(Widget))>[
    ('an Align', (card) => Align(child: card)),
    ('a Column', (card) => Column(children: [card])),
  ]) {
    testWidgets('a row in $name is as high as its content', (tester) async {
      final env = await pumpFolderCloudPage(
        tester,
        kind: _kind([]),
        adapters: {'dav-1': _onePage(2)},
      );
      for (final height in [939.0, 120.0]) {
        await _show(tester, env, [
          FolderInsert(
            beforeSong: 0,
            key: const ValueKey('card'),
            builder: (_) => wrap(SizedBox(height: height)),
          ),
        ]);
        expect(tester.takeException(), isNull);
        expect(tester.getSize(find.byType(FiniteRow)).height, height);
      }
    });
  }

  testWidgets('a row beside the one at the top of the view leaves that one '
      'where it is', (tester) async {
    final env = await pumpFolderCloudPage(
      tester,
      kind: _kind([]),
      adapters: {'dav-1': _onePage(60)},
    );
    final card = _row('card', 0, height: 500);
    final late = _row('late', 0, height: 100);
    await _show(tester, env, [card]);
    _position(tester).jumpTo(200);
    await tester.pump();
    final at = tester.getTopLeft(find.text('card')).dy;
    for (final rows in [
      [card, late],
      [card],
      [late, card],
      [card, late],
    ]) {
      await _show(tester, env, rows);
      expect(
        tester.getTopLeft(find.text('card', skipOffstage: false)).dy,
        moreOrLessEquals(at),
        reason: '$rows',
      );
    }
  });

  testWidgets('a row taken out near the start leaves no gap above the songs', (
    tester,
  ) async {
    final env = await pumpFolderCloudPage(
      tester,
      kind: _kind([]),
      adapters: {'dav-1': _onePage(60)},
    );
    await _show(tester, env, [_row('card', 0, height: 300)]);
    _position(tester).jumpTo(50);
    await tester.pump();
    env.container.read(_rowsProvider.notifier).set([]);
    await tester.pump();
    expect(_position(tester).pixels, 0);
  });

  testWidgets('scrolling up to rows that came late moves the songs by the '
      'scroll alone', (tester) async {
    final env = await pumpFolderCloudPage(
      tester,
      kind: _kind([]),
      adapters: {'dav-1': _onePage(60)},
    );
    final position = _position(tester)..jumpTo(1500);
    await tester.pump();
    // Above the built items.
    await _show(tester, env, [
      _row('head', 0, height: 300),
      _row('next', 3, height: 200),
    ]);
    final title = find.textContaining(RegExp(r'^Song \d+$'));
    for (var moved = 0; moved < 1400; moved += 40) {
      final name = tester.widget<Text>(title.at(1)).data!;
      final before = tester.getTopLeft(find.text(name)).dy;
      position.jumpTo(position.pixels - 40);
      await tester.pump();
      expect(
        tester.getTopLeft(find.text(name, skipOffstage: false)).dy,
        moreOrLessEquals(before + 40),
        reason: '$name after $moved',
      );
    }
    position.jumpTo(0);
    await tester.pump();
    expect(find.text('head'), findsOneWidget);
  });

  testWidgets('a row without a height of its own gets 800 dp', (tester) async {
    final env = await pumpFolderCloudPage(
      tester,
      kind: _kind([]),
      adapters: {'dav-1': _onePage(2)},
    );
    await _show(tester, env, [
      FolderInsert(
        beforeSong: 0,
        key: const ValueKey('endless'),
        builder: (_) => ListView(children: const [Text('endless')]),
      ),
    ]);
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(FiniteRow)).height, 800);
  });

  testWidgets('rows on both sides of a song leave it as it was', (
    tester,
  ) async {
    final env = await pumpFolderCloudPage(
      tester,
      kind: _kind([]),
      adapters: {'dav-1': _onePage(1)},
    );
    final card = find.byType(KMediaCard);
    final element = tester.element(card);
    await _show(tester, env, [_row('over', 0), _row('under', 1)]);
    expect(tester.element(card), same(element));
  });

  testWidgets('an empty folder shows its rows under the empty line', (
    tester,
  ) async {
    final asked = <({String uid, String folderId})>[];
    final browse = FakeFolderBrowse(
      onLevel: (folderId, _, _) async => Ok(
        folderId == null
            ? const FolderBrowsePage(
                folders: [CloudFolder(id: 'Empty', name: 'Empty')],
                files: [],
              )
            : const FolderBrowsePage(folders: [], files: []),
      ),
    );
    final env = await pumpFolderCloudPage(
      tester,
      kind: _kind(asked),
      adapters: {'dav-1': browse},
    );
    await _show(tester, env, [_row('note', 0), _row('beyond', 1)]);
    // Folders are no songs: the row stands after them.
    expect(_order(tester, ['note', 'beyond', 'Empty']), ['Empty', 'note']);

    await tester.tap(find.text('Empty'));
    await tester.pumpAndSettle();
    expect(asked.last.folderId, 'Empty');
    const line = 'Thư mục này trống.';
    expect(_order(tester, ['note', 'beyond', line]), [line, 'note']);
  });
}
