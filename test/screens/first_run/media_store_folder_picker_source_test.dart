import 'dart:ui' show Locale;

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/l10n/gen/app_localizations.dart';
import 'package:kanaru/src/library/domain/music_folder.dart';
import 'package:kanaru/src/library/domain/scan/folder_picker_tree.dart';
import 'package:kanaru/src/platform/domain/local_audio_catalog.dart';
import 'package:kanaru/src/platform/domain/storage_volumes.dart';
import 'package:kanaru/src/screens/first_run/ui/media_store_folder_picker_source.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

const _internal = StorageVolume(
  root: '/storage/emulated/0',
  kind: StorageVolumeKind.internal,
);
const _sd = StorageVolume(
  root: '/storage/1234-ABCD',
  kind: StorageVolumeKind.sdCard,
);
const _music = '/storage/emulated/0/Music';

class _Volumes implements StorageVolumes {
  _Volumes(this.volumes);

  final List<StorageVolume> volumes;

  @override
  Future<List<StorageVolume>> list() async => volumes;

  @override
  StorageVolume volumeOf(String path) => volumeForPath(volumes, path);
}

AudioFolderSummary _f(String path, int n) =>
    AudioFolderSummary(path: path, audioCount: n);

MusicFolder _root(
  String path, {
  StorageVolume volume = _internal,
  int id = 1,
}) => MusicFolder(
  sourceId: id,
  sourceUid: 'uid$id',
  root: path,
  volume: volume,
  name: path.substring(path.lastIndexOf('/') + 1),
);

final _l10n = lookupAppLocalizations(const Locale('en'));

MediaStoreFolderPickerSource _add(
  List<AudioFolderSummary> raw, {
  List<StorageVolume> volumes = const [_internal],
  List<String> roots = const [],
}) => MediaStoreFolderPickerSource(mode: FolderPickerMode.add, l10n: _l10n)
  ..tree = FolderPickerTree.forAdd(
    raw: raw,
    volumes: _Volumes(volumes),
    liveRoots: roots,
  );

MediaStoreFolderPickerSource _exclude(
  List<AudioFolderSummary> raw,
  List<MusicFolder> roots, {
  List<String> excluded = const [],
}) => MediaStoreFolderPickerSource(mode: FolderPickerMode.exclude, l10n: _l10n)
  ..tree = FolderPickerTree.forExclude(
    raw: raw,
    roots: roots,
    excluded: excluded,
  );

/// A sync source answers at once: its return type is a level, not a future.
KFolderLevel _level(MediaStoreFolderPickerSource source, String? id) =>
    source.level(id, cancelled: () => false);

/// Every level id reachable from the start by tapping entries.
Set<String> _walk(MediaStoreFolderPickerSource source) {
  final seen = <String>{};
  void visit(KFolderLevel level) {
    for (final e in level.entries) {
      if (e.blocked != null || !seen.add(e.id)) continue;
      visit(_level(source, e.id));
    }
  }

  visit(_level(source, null));
  return seen;
}

void main() {
  test('with no tree the level has no rows and the top id', () {
    final source = MediaStoreFolderPickerSource(
      mode: FolderPickerMode.add,
      l10n: _l10n,
    );
    final level = _level(source, null);
    expect(level.id, MediaStoreFolderPickerSource.topId);
    expect(level.entries, isEmpty);
    expect(level.parentId, isNull);
  });

  group('add', () {
    final raw = [
      _f('$_music/Pop/The Weeknd', 2),
      _f('$_music/Pop', 1),
      _f('/storage/emulated/0/Download', 3),
    ];

    test('one volume: the start is the volume, with no level above', () {
      final source = _add(raw);
      final start = _level(source, null);
      expect(start.id, '/storage/emulated/0');
      expect(start.title, 'Internal storage');
      expect(start.parentId, isNull);
      expect(start.parentPath, isNull);
      expect(start.kind, KFolderKind.internal);
      expect([for (final e in start.entries) e.name], ['Download', 'Music']);
      expect(start.entries.last.detail, '3 songs · 1 folder');
      // The list id means the same when there is no list.
      expect(_level(source, MediaStoreFolderPickerSource.topId).id, start.id);
    });

    test('a folder: parents joined with the volume word first, crumbs and '
        'the full path', () {
      final level = _level(_add(raw), '$_music/Pop/The Weeknd');
      expect(level.title, 'The Weeknd');
      expect(level.parentPath, 'Internal storage › Music › Pop');
      expect(level.parentId, '$_music/Pop');
      expect(level.fullPath, '$_music/Pop/The Weeknd');
      expect(level.kind, KFolderKind.folder);
      expect(
        [for (final c in level.trail) c.label],
        ['Internal storage', 'Music', 'Pop'],
      );
      expect(level.trail.last.id, '$_music/Pop');
    });

    test('an unknown id opens the nearest folder that exists', () {
      final source = _add(raw);
      expect(_level(source, '$_music/Pop/Gone/Deeper').id, '$_music/Pop');
      expect(_level(source, '/nowhere').id, '/storage/emulated/0');
    });

    test('two volumes: a list first, each volume one level below it', () {
      final source = _add(
        [...raw, _f('/storage/1234-ABCD/Albums', 2)],
        volumes: const [_internal, _sd],
      );
      final top = _level(source, null);
      expect(top.id, MediaStoreFolderPickerSource.topId);
      expect(top.title, 'Storage');
      expect(top.parentId, isNull);
      expect(
        [for (final e in top.entries) e.name],
        ['Internal storage', 'SD card'],
      );
      expect(
        [for (final e in top.entries) e.kind],
        [KFolderKind.internal, KFolderKind.sdCard],
      );
      final sd = _level(source, '/storage/1234-ABCD');
      expect(sd.parentId, MediaStoreFolderPickerSource.topId);
      expect(sd.parentPath, 'Storage');
      expect(sd.trail.map((c) => c.label), ['Storage']);
      // A folder two levels down still goes up through its volume.
      expect(_level(source, '/storage/1234-ABCD/Albums').parentPath, 'SD card');
    });

    test('an orphan sits in the list under its full path', () {
      final source = _add([...raw, _f('/mnt/disk/Music', 2)]);
      final top = _level(source, null);
      expect(
        [for (final e in top.entries) e.name],
        ['Internal storage', '/mnt/disk/Music'],
      );
      final orphan = _level(source, '/mnt/disk/Music');
      expect(orphan.title, '/mnt/disk/Music');
      expect(orphan.parentId, MediaStoreFolderPickerSource.topId);
      expect(orphan.entries, isEmpty);
    });

    test('every folder listed is reachable by taps from the start', () {
      final source = _add(
        [
          ...raw,
          _f('/storage/1234-ABCD/Albums/Adele/25', 2),
          _f('/mnt/disk/Music/Old', 1),
        ],
        volumes: const [_internal, _sd],
      );
      expect(
        _walk(source),
        containsAll([
          '$_music/Pop/The Weeknd',
          '$_music/Pop',
          '/storage/emulated/0/Download',
          '/storage/1234-ABCD/Albums/Adele/25',
          '/mnt/disk/Music/Old',
        ]),
      );
    });

    test('a chosen folder says so on its row', () {
      final source = _add(raw, roots: [_music]);
      final music = _level(source, null).entries.last;
      expect(music.detail, 'Already a music folder · 3 songs · 1 folder');
      // Its sub-folders are plain rows.
      expect(
        _level(source, _music).entries.single.detail,
        '3 songs · 1 folder',
      );
    });
  });

  group('exclude', () {
    final raw = [
      _f('$_music/Rock/Queen', 2),
      _f('$_music/Ringtones', 3),
      _f('/storage/emulated/0/Podcasts/Tech', 1),
    ];

    test('one music folder: the start is that folder, its volume above', () {
      final source = _exclude(raw, [_root(_music)]);
      final start = _level(source, null);
      expect(start.id, _music);
      expect(start.title, 'Music');
      expect(start.parentPath, 'Internal storage');
      expect(start.parentId, isNull);
      expect([for (final e in start.entries) e.name], ['Ringtones', 'Rock']);
      expect(_level(source, MediaStoreFolderPickerSource.topId).id, _music);
    });

    test('inside a music folder the path starts at its volume', () {
      final level = _level(
        _exclude(raw, [_root(_music)]),
        '$_music/Rock/Queen',
      );
      expect(level.parentPath, 'Internal storage › Music › Rock');
      expect(
        _level(_exclude(raw, [_root(_music)]), '$_music/Rock').parentPath,
        'Internal storage › Music',
      );
      expect(level.parentId, '$_music/Rock');
    });

    test('several music folders: a list of them, each one level below', () {
      final source = _exclude(raw, [
        _root(_music),
        _root('/storage/emulated/0/Podcasts', id: 2),
      ]);
      final top = _level(source, null);
      expect(top.id, MediaStoreFolderPickerSource.topId);
      expect(top.title, 'All folders');
      expect([for (final e in top.entries) e.name], ['Music', 'Podcasts']);
      expect(top.entries.first.detail, startsWith('Internal storage · '));
      expect(top.entries.first.detail, contains('5 songs'));
      final music = _level(source, _music);
      expect(music.parentId, MediaStoreFolderPickerSource.topId);
      expect(music.parentPath, 'All folders');
    });

    test('same-named music folders say where they are, in the list and in '
        'the header', () {
      final source = _exclude(const [], [
        _root('/storage/emulated/0/A/Music'),
        _root('/storage/1234-ABCD/Music', volume: _sd, id: 2),
      ]);
      final top = _level(source, null);
      expect(
        [for (final e in top.entries) e.name],
        ['SD card · Music', 'Internal storage › A · Music'],
      );
      expect(
        _level(source, '/storage/1234-ABCD/Music').title,
        'SD card · Music',
      );
    });

    test('an excluded folder is a blocked row with the reason', () {
      final source = _exclude(
        raw,
        [_root(_music)],
        excluded: ['$_music/Ringtones'],
      );
      final entries = _level(source, null).entries;
      final blocked = entries.firstWhere((e) => e.name == 'Ringtones');
      expect(blocked.blocked, 'Excluded');
      expect(blocked.detail, isNull);
      expect(entries.firstWhere((e) => e.name == 'Rock').blocked, isNull);
      expect(_walk(source), isNot(contains('$_music/Ringtones')));
      expect(_walk(source), contains('$_music/Rock/Queen'));
    });

    test('a music folder with nothing listed has an empty level', () {
      final source = _exclude(const [], [_root(_music)]);
      expect(_level(source, null).entries, isEmpty);
    });
  });
}
