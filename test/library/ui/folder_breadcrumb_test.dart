import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/l10n/gen/app_localizations_en.dart';
import 'package:hilody/src/library/domain/browse/folder_tree.dart';
import 'package:hilody/src/library/domain/browse/list_view_prefs.dart';
import 'package:hilody/src/library/domain/music_folder.dart';
import 'package:hilody/src/library/ui/folders/folder_breadcrumb.dart';
import 'package:hilody/src/library/ui/folders/folder_locations.dart';
import 'package:hilody/src/library/ui/folders/folder_place.dart';
import 'package:hilody/src/platform/domain/storage_volumes.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

final _l10n = AppLocalizationsEn();

const _home = StorageVolume(root: '/home/u', kind: StorageVolumeKind.home);
const _sd = StorageVolume(
  root: '/storage/ABCD',
  kind: StorageVolumeKind.sdCard,
);
const _internal = StorageVolume(
  root: '/storage/emulated/0',
  kind: StorageVolumeKind.internal,
);

MusicFolder _folder(int id, String name, String root, StorageVolume volume) =>
    MusicFolder(
      sourceId: id,
      sourceUid: 'uid$id',
      root: root,
      volume: volume,
      name: name,
    );

FolderRow _row(int source, String locator) =>
    (sourceId: source, locator: locator, coverKey: null);

List<String> _labels(List<KBreadcrumbSegment> s) => [
  for (final x in s) x.label,
];

void main() {
  final rows = [
    _row(1, 'V-Pop/Singles/a.flac'),
    _row(1, 'V-Pop/b.flac'),
    _row(2, 'c.flac'),
  ];

  List<KBreadcrumbSegment> segments(
    List<MusicFolder> folders,
    FolderLocation at, {
    required bool mobile,
    FolderView view = FolderView.tree,
    void Function(FolderLocation)? jump,
  }) {
    final roots = buildFolderTrees(folders, rows);
    return folderSegments(
      _l10n,
      resolveFolderPlace(roots, at, view),
      mobile: mobile,
      jump: jump ?? (_) {},
    );
  }

  test(
    'one music folder starts at its location on desktop, its name on mobile',
    () {
      final one = [_folder(1, 'Music', '/home/u/Music', _home)];
      const at = FolderLocation(sourceUid: 'uid1', key: 'V-Pop/Singles');
      expect(_labels(segments(one, at, mobile: false)), [
        '~/Music',
        'V-Pop',
        'Singles',
      ]);
      expect(_labels(segments(one, at, mobile: true)), [
        'Music',
        'V-Pop',
        'Singles',
      ]);
      final phone = [
        _folder(1, 'Music', '/storage/emulated/0/Music', _internal),
      ];
      expect(_labels(segments(phone, at, mobile: true)), [
        'Music',
        'V-Pop',
        'Singles',
      ]);
    },
  );

  test('several music folders start with "All folders"', () {
    final two = [
      _folder(1, 'Music', '/home/u/Music', _home),
      _folder(2, 'Other', '/mnt/Other', otherVolume),
    ];
    expect(
      _labels(
        segments(
          two,
          const FolderLocation(sourceUid: 'uid1', key: 'V-Pop'),
          mobile: false,
        ),
      ),
      ['All folders', 'Music', 'V-Pop'],
    );
    expect(_labels(segments(two, FolderLocation.top, mobile: false)), [
      'All folders',
    ]);
  });

  test('music folders with one name are told apart by their location', () {
    final two = [
      _folder(1, 'Music', '/home/u/Music', _home),
      _folder(2, 'Music', '/storage/ABCD/Music', _sd),
    ];
    expect(
      _labels(
        segments(two, const FolderLocation(sourceUid: 'uid2'), mobile: false),
      ),
      ['All folders', '/storage/ABCD/Music'],
    );
    expect(
      _labels(
        segments(two, const FolderLocation(sourceUid: 'uid2'), mobile: true),
      ),
      ['All folders', 'SD card · Music'],
    );
  });

  test('every level but the open one jumps to itself', () {
    final one = [_folder(1, 'Music', '/home/u/Music', _home)];
    final jumps = <FolderLocation>[];
    final s = segments(
      one,
      const FolderLocation(sourceUid: 'uid1', key: 'V-Pop/Singles'),
      mobile: false,
      jump: jumps.add,
    );
    for (final seg in s) {
      seg.onTap?.call();
    }
    expect(s.last.onTap, isNull);
    expect(jumps, const [
      FolderLocation(sourceUid: 'uid1'),
      FolderLocation(sourceUid: 'uid1', key: 'V-Pop'),
    ]);
  });

  test(
    'a folder opened from the flat list: "All folders" returns to the list',
    () {
      final one = [_folder(1, 'Music', '/home/u/Music', _home)];
      final jumps = <FolderLocation>[];
      final s = segments(
        one,
        const FolderLocation(sourceUid: 'uid1', key: 'V-Pop', flat: true),
        mobile: false,
        view: FolderView.flat,
        jump: jumps.add,
      );
      expect(_labels(s), ['All folders', 'V-Pop']);
      s.first.onTap!();
      expect(jumps, [FolderLocation.flatList]);
    },
  );

  testWidgets(
    'desktop: the "..." button picks a hidden level with the open one selected',
    (tester) async {
      final one = [_folder(1, 'Music', '/home/u/Music', _home)];
      final jumps = <FolderLocation>[];
      final s = segments(
        one,
        const FolderLocation(
          sourceUid: 'uid1',
          key: 'V-Pop/Singles/Deep/Deeper',
        ),
        mobile: false,
        jump: jumps.add,
      );
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 800);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildHilodyTheme(brightness: Brightness.light),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: FolderBreadcrumb(segments: s)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Hidden levels'));
      await tester.pumpAndSettle();
      expect(find.text('Go to folder'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(SelectionRow),
          matching: find.text('Singles'),
        ),
        findsOneWidget,
      );
      // The open level is listed too, and is the selected row.
      expect(find.byType(SelectionRow), findsWidgets);
      final selected = tester
          .widgetList<SelectionRow>(find.byType(SelectionRow))
          .where((r) => r.selected);
      expect(selected.length, 1);
      await tester.tap(find.text('V-Pop'));
      await tester.pumpAndSettle();
      expect(
        jumps.single,
        const FolderLocation(sourceUid: 'uid1', key: 'V-Pop'),
      );
    },
  );

  testWidgets('"Go to folder" lists every level, the open one selected', (
    tester,
  ) async {
    final one = [_folder(1, 'Music', '/storage/emulated/0/Music', _internal)];
    final jumps = <FolderLocation>[];
    final s = segments(
      one,
      const FolderLocation(sourceUid: 'uid1', key: 'V-Pop/Singles'),
      mobile: true,
      jump: jumps.add,
    );
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 800);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildHilodyTheme(brightness: Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showGoToFolder(context, all: s),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final rows = tester
        .widgetList<SelectionRow>(find.byType(SelectionRow))
        .toList();
    expect(rows, hasLength(3));
    expect(
      find.descendant(
        of: find.byType(SelectionRow),
        matching: find.text('Internal storage'),
      ),
      findsNothing,
    );
    expect([for (final r in rows) r.selected], [false, false, true]);
    await tester.tap(find.text('Music'));
    await tester.pumpAndSettle();
    expect(jumps.single, const FolderLocation(sourceUid: 'uid1'));
  });

  testWidgets(
    '"Go to folder" on mobile for one cloud music folder starts at its folder name',
    (tester) async {
      const subCloud = CloudFolderRoot(
        sourceId: 1,
        sourceUid: 'cloud1',
        kind: 'webdav',
        accountName: 'My Drive',
        folderKey: 'Music',
        displayPath: 'Music',
      );
      final subRoots = buildSourceTrees(
        [subCloud],
        [_row(1, 'Music/V-Pop/Singles/a.flac')],
      );
      final jumps = <FolderLocation>[];
      final s = folderSegments(
        _l10n,
        resolveFolderPlace(
          subRoots,
          const FolderLocation(sourceUid: 'cloud1', key: 'Music/V-Pop/Singles'),
          FolderView.tree,
        ),
        mobile: true,
        jump: jumps.add,
      );
      expect(_labels(s), ['Music', 'V-Pop', 'Singles']);

      const wholeCloud = CloudFolderRoot(
        sourceId: 2,
        sourceUid: 'cloud2',
        kind: 'webdav',
        accountName: 'My Drive',
        folderKey: '',
        displayPath: '',
      );
      final wholeRoots = buildSourceTrees(
        [wholeCloud],
        [_row(2, 'V-Pop/a.flac')],
      );
      final wholeSegs = folderSegments(
        _l10n,
        resolveFolderPlace(
          wholeRoots,
          const FolderLocation(sourceUid: 'cloud2', key: 'V-Pop'),
          FolderView.tree,
        ),
        mobile: true,
        jump: (_) {},
      );
      expect(_labels(wholeSegs), ['My Drive', 'V-Pop']);

      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 800);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildHilodyTheme(brightness: Brightness.light),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showGoToFolder(context, all: s),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      final rows = tester
          .widgetList<SelectionRow>(find.byType(SelectionRow))
          .toList();
      expect(rows, hasLength(3));
      expect(
        find.descendant(
          of: find.byType(SelectionRow),
          matching: find.text('My Drive'),
        ),
        findsNothing,
      );
      expect([for (final r in rows) r.selected], [false, false, true]);
      await tester.tap(find.text('Music'));
      await tester.pumpAndSettle();
      expect(
        jumps.single,
        const FolderLocation(sourceUid: 'cloud1', key: 'Music'),
      );
    },
  );

  test('desktop breadcrumb keeps the folder name of a cloud root and drops it for a whole account', () {
    const subCloud = CloudFolderRoot(
      sourceId: 1,
      sourceUid: 'cloud1',
      kind: 'webdav',
      accountName: 'Nextcloud',
      host: '192.168.1.20',
      folderKey: 'Music/Albums',
      displayPath: 'Music/Albums',
    );
    const wholeCloud = CloudFolderRoot(
      sourceId: 2,
      sourceUid: 'cloud2',
      kind: 'webdav',
      accountName: 'Nextcloud',
      host: '192.168.1.20',
      folderKey: '',
      displayPath: '',
    );
    final localAlbums = LocalFolderRoot(
      _folder(3, 'Albums', '/home/u/Albums', _home),
    );
    final localNextcloud = LocalFolderRoot(
      _folder(4, 'Nextcloud', '/home/u/Nextcloud', _home),
    );
    final cloudRows = [
      _row(1, 'Music/Albums/Adele/21/a.flac'),
      _row(2, 'Adele/b.flac'),
      _row(3, 'c.flac'),
      _row(4, 'd.flac'),
    ];

    List<KBreadcrumbSegment> desktopSegs(
      List<FolderRootSource> sources,
      FolderLocation at, {
      void Function(FolderLocation)? jump,
    }) => folderSegments(
      _l10n,
      resolveFolderPlace(
        buildSourceTrees(sources, cloudRows),
        at,
        FolderView.tree,
      ),
      mobile: false,
      jump: jump ?? (_) {},
    );

    // One cloud folder root: account · folder name, then subfolders.
    final jumps = <FolderLocation>[];
    final single = desktopSegs(
      [subCloud],
      const FolderLocation(sourceUid: 'cloud1', key: 'Music/Albums/Adele/21'),
      jump: jumps.add,
    );
    expect(_labels(single), ['Nextcloud · Albums', 'Adele', '21']);
    single.first.onTap!();
    expect(
      jumps.single,
      const FolderLocation(sourceUid: 'cloud1', key: 'Music/Albums'),
    );

    // Multi-root with an ambiguous cloud folder root keeps the folder name.
    expect(
      _labels(
        desktopSegs(
          [localAlbums, subCloud],
          const FolderLocation(sourceUid: 'cloud1', key: 'Music/Albums/Adele'),
        ),
      ),
      ['All folders', 'Nextcloud · Albums', 'Adele'],
    );

    // Whole-account cloud root uses only the account name (single & multi-root).
    expect(
      _labels(
        desktopSegs([
          wholeCloud,
        ], const FolderLocation(sourceUid: 'cloud2', key: 'Adele')),
      ),
      ['Nextcloud', 'Adele'],
    );
    expect(
      _labels(
        desktopSegs([
          localNextcloud,
          wholeCloud,
        ], const FolderLocation(sourceUid: 'cloud2', key: 'Adele')),
      ),
      ['All folders', 'Nextcloud', 'Adele'],
    );
  });
}
