import 'package:flutter/widgets.dart' show BuildContext, Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody_ui/hilody_ui.dart' show KIcons;
import 'package:intl/date_symbol_data_local.dart';
import 'package:hilody/src/database/database.dart' show TrackStatus;
import 'package:hilody/src/library/domain/ask_ai_target.dart';
import 'package:hilody/src/library/domain/playlists/playlist_ids.dart';
import 'package:hilody/src/library/domain/playlists/playlist_models.dart';
import 'package:hilody/src/library/domain/playlists/playlist_text_rules.dart';
import 'package:hilody/src/library/ui/menus/ask_ai_entry.dart';
import 'package:hilody/src/library/ui/menus/menu_model.dart';
import 'package:hilody/src/library/ui/menus/menu_origin.dart';
import 'package:hilody/src/library/ui/playlists/menu/favorites_menu_spec.dart';
import 'package:hilody/src/library/ui/playlists/menu/playlist_menu_spec.dart';
import 'package:hilody/src/media/domain/play_context.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/library/ui/playlists/menu/playlist_menu_rows.dart';

import '../../playlists/support/playlist_fixtures.dart';
import 'support/playlist_menu_support.dart';

final _today = DateTime(2026, 11, 18);

class _RecordingEntry implements AskAiEntry {
  _RecordingEntry(this.asked);

  final List<AskAiTarget> asked;

  @override
  Future<void> ask(BuildContext context, AskAiTarget target) async =>
      asked.add(target);
}

/// A context the recording entry never touches.
class _NoContext implements BuildContext {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

Future<PlaylistDetail> _load(PlaylistFixture fx, String uid) async =>
    (await fx.repo.loadPlaylist(uid))!;

MenuSpec _playlist(
  PlaylistDetail d, {
  bool own = false,
  bool desktop = false,
}) => buildPlaylistMenu(d, menuEnv(), onOwnPage: own, desktop: desktop);

MenuSpec _favorites(
  PlaylistDetail d, {
  bool own = false,
  bool desktop = false,
}) => buildFavoritesMenu(
  d,
  menuEnv(),
  onOwnPage: own,
  desktop: desktop,
  today: _today,
);

void main() {
  late PlaylistFixture fx;

  // The app gets this from its Material localizations; a pure test does not.
  setUpAll(() async {
    await initializeDateFormatting('en');
    await initializeDateFormatting('vi');
  });

  setUp(() async {
    fx = await PlaylistFixture.open();
  });

  Future<PlaylistDetail> playlist({
    String name = 'Chill',
    String description = '',
    int songs = 3,
    bool duplicates = false,
    bool missing = false,
  }) async {
    final tracks = [for (var i = 0; i < songs; i++) await fx.track('$name-$i')];
    final all = [
      ...tracks,
      if (duplicates) tracks.first,
      if (missing) await fx.track('$name-gone', status: TrackStatus.missing),
    ];
    final uid = await fx.repo.createPlaylist(
      name: name,
      description: description,
      tracks: all,
    );
    return _load(fx, uid);
  }

  group('playlist menu', () {
    for (final duplicate in [false, true]) {
      for (final missing in [false, true]) {
        test(
          'page rows stay fixed with duplicates=$duplicate and missing=$missing',
          () async {
            final detail = await playlist(
              duplicates: duplicate,
              missing: missing,
            );
            final spec = buildPlaylistMenu(
              detail,
              MenuEnv(
                l10n: enL10n,
                canReveal: true,
                pathOf: (_) => null,
                askAi: _RecordingEntry([]),
              ),
              onOwnPage: true,
              desktop: false,
            );
            expect(idsOf(spec.groups).expand((g) => g), <MenuItemId>[
              .play,
              .shuffle,
              .playlistEdit,
              .playlistAskAi,
            ]);
            expect(idsOf(spec.advanced).expand((g) => g), <MenuItemId>[
              .copy,
              .playlistDuplicate,
              .playlistExportM3u,
              .playlistExportM3uRelative,
              if (duplicate) .playlistRemoveDuplicates,
              if (missing) .playlistRemoveMissing,
              .playlistDelete,
            ]);
            expect(spec.advanced.last.last.danger, isTrue);
          },
        );
      }
    }
    void expectEmptyBar(MenuSpec spec) {
      expect(spec.tiles, <MenuItemId>[.playNext, .queueAppend, .playlist]);
      expect(hasRow(spec, MenuItemId.playlist), isFalse);
      expect(hasRow(spec, MenuItemId.playlistFavoriteAll), isFalse);
      final tile = spec.tileRows.singleWhere(
        (row) => row.id == MenuItemId.playlist,
      );
      expect(tile.active, isFalse);
      expect(tile.subtitle, enL10n.libraryNothingToPlay);
      final bar = spec.actionBar!;
      expect(bar.favoriteDisabledReason, enL10n.libraryNothingToPlay);
      expect(bar.playNextDisabledReason, enL10n.libraryNothingToPlay);
      expect(bar.enqueueDisabledReason, enL10n.libraryNothingToPlay);
    }

    test(
      'groups and rows elsewhere: canonical order with action bar and Advanced',
      () async {
        final spec = _playlist(await playlist());
        expect(idsOf(spec.groups), [
          [MenuItemId.play, MenuItemId.shuffle],
          [MenuItemId.playlistEdit],
          [MenuItemId.goTo],
        ]);
        expect(idsOf(spec.advanced), [
          [MenuItemId.copy],
          [
            MenuItemId.playlistDuplicate,
            MenuItemId.playlistExportM3u,
            MenuItemId.playlistExportM3uRelative,
          ],
          [MenuItemId.playlistDelete],
        ]);
        expect(spec.actionBar?.kind, MenuBarKind.collection);
        expect(spec.actionBar?.playlistAction, isA<AddToPlaylistAction>());
        final copy = rowOf(spec, MenuItemId.copy);
        expect(copy.icon, KIcons.copy);
        expect(copy.page, isNull);
        expect(copy.subtitle, 'Chill');
      },
    );

    test('on its own page: Play and Shuffle without Go to', () async {
      final spec = _playlist(await playlist(), own: true);
      expect(idsOf(spec.groups), [
        [MenuItemId.play, MenuItemId.shuffle],
        [MenuItemId.playlistEdit],
      ]);
      expect(idsOf(spec.advanced), [
        [MenuItemId.copy],
        [
          MenuItemId.playlistDuplicate,
          MenuItemId.playlistExportM3u,
          MenuItemId.playlistExportM3uRelative,
        ],
        [MenuItemId.playlistDelete],
      ]);
    });

    test(
      'Delete is only in Advanced, danger, with the files-stay line',
      () async {
        final spec = _playlist(await playlist());
        final main = [for (final g in spec.groups) ...g].map((r) => r.id);
        expect(main, isNot(contains(MenuItemId.playlistDelete)));
        final del = rowOf(spec, MenuItemId.playlistDelete);
        expect(del.danger, isTrue);
        expect(del.subtitle, enL10n.playlistMenuDeleteHint);
      },
    );

    test('no Ask AI row without an entry', () async {
      final spec = _playlist(await playlist());
      expect(hasRow(spec, MenuItemId.playlistAskAi), isFalse);
    });

    test('Ask AI hands over the playlist uid and its name', () async {
      final detail = await playlist();
      final asked = <AskAiTarget>[];
      final spec = buildPlaylistMenu(
        detail,
        MenuEnv(
          l10n: enL10n,
          canReveal: true,
          pathOf: (_) => null,
          askAi: _RecordingEntry(asked),
        ),
        onOwnPage: false,
        desktop: false,
      );
      final row = rowOf(spec, MenuItemId.playlistAskAi);
      expect(row.soon, isFalse);
      await ((row.action! as RunAction).run(_NoContext()));
      final target = asked.single as AskAiPlaylist;
      expect(target.uid, detail.summary.uid);
      expect(target.label, 'Chill');
    });

    test('explanations are the rows hint, never the subtitle', () async {
      final spec = _playlist(await playlist(songs: 2));
      final edit = rowOf(spec, MenuItemId.playlistEdit);
      expect(edit.hint, enL10n.playlistMenuEditHint);
      expect(edit.subtitle, isNull);
      final relative = rowOf(spec, MenuItemId.playlistExportM3uRelative);
      expect(relative.hint, enL10n.playlistMenuExportM3uRelativeHint);
      expect(relative.subtitle, isNull);
    });

    test('Duplicate shows the name of the copy as its value', () async {
      final spec = _playlist(await playlist(name: 'x' * 200));
      final dup = rowOf(spec, MenuItemId.playlistDuplicate);
      expect(dup.subtitle, capPlaylistName(enL10n.playlistCopyName('x' * 200)));
      expect(dup.subtitle!.length, 200);
    });

    test(
      'cleanup rows appear only for a count above 0, with the count',
      () async {
        final clean = _playlist(await playlist());
        expect(hasRow(clean, MenuItemId.playlistRemoveDuplicates), isFalse);
        expect(hasRow(clean, MenuItemId.playlistRemoveMissing), isFalse);

        final dirty = _playlist(
          await playlist(name: 'Dirty', duplicates: true, missing: true),
        );
        expect(
          rowOf(dirty, MenuItemId.playlistRemoveDuplicates).subtitle,
          enL10n.playlistMenuRemoveDuplicatesHint(1),
        );
        expect(
          rowOf(dirty, MenuItemId.playlistRemoveMissing).subtitle,
          enL10n.playlistMenuRemoveUnavailableHint(1),
        );
      },
    );

    test(
      'a playlist of missing songs only: nothing to play, cleanup offered',
      () async {
        final uid = await fx.repo.createPlaylist(
          name: 'Lost',
          tracks: [await fx.track('a', status: TrackStatus.missing)],
        );
        final spec = _playlist(await _load(fx, uid));
        expect(rowOf(spec, MenuItemId.play).enabled, isFalse);
        expectEmptyBar(spec);
        expect(rowOf(spec, MenuItemId.playlistExportM3u).enabled, isTrue);
        expect(hasRow(spec, MenuItemId.playlistRemoveMissing), isTrue);
        expect(spec.queueIds, isEmpty);
      },
    );

    test(
      'an empty playlist: rows dimmed, disabled tiles, head says empty',
      () async {
        final uid = await fx.repo.createPlaylist(name: 'Void');
        final spec = _playlist(await _load(fx, uid));
        expect(spec.header.subtitle, enL10n.playlistTrackCount(0));
        expect(spec.queueIds, isEmpty);
        for (final id in [
          MenuItemId.play,
          MenuItemId.shuffle,

          MenuItemId.playlistExportM3u,
          MenuItemId.playlistExportM3uRelative,
        ]) {
          expect(rowOf(spec, id).enabled, isFalse, reason: '$id');
        }
        expectEmptyBar(spec);
        expect(rowOf(spec, MenuItemId.playlistEdit).enabled, isTrue);
      },
    );

    test(
      'Play and the queue buttons take the playable songs in saved order',
      () async {
        final detail = await playlist(missing: true);
        // The last song moves to the top: saved order is not insertion order.
        final entries = await fx.live(detail.summary.uid);
        await fx.repo.moveEntry(
          detail.summary.uid,
          entries[2].uid,
          afterEntryUid: null,
        );
        final expected = [
          TrackId(entries[2].track),
          TrackId(entries[0].track),
          TrackId(entries[1].track),
        ];
        final spec = _playlist(await _load(fx, detail.summary.uid));
        expect(spec.queueIds, expected);
        final play = rowOf(spec, MenuItemId.play).action! as PlayAction;
        final shuffle = rowOf(spec, MenuItemId.shuffle).action! as PlayAction;
        expect(play.ids, expected);
        expect(play.shuffle, isFalse);
        expect(shuffle.ids, expected);
        expect(shuffle.shuffle, isTrue);
        expect(
          play.context,
          PlayContext(
            PlayContextKind.playlist,
            ref: detail.summary.uid,
            label: 'Chill',
          ),
        );
      },
    );

    test('Add to playlist hands the picker the playable songs, this playlist excluded', () async {
      final detail = await playlist(missing: true);
      final request = playlistCopyRequest(detail, enL10n);
      final entries = await fx.live(detail.summary.uid);
      expect(request.tracks, [
        for (final e in entries.take(3)) TrackId(e.track),
      ]);
      expect(request.excludePlaylistUid, detail.summary.uid);
      expect(request.sourceLabel, enL10n.playlistPickerFrom('Chill'));
    });

    test('head: the playlist row, description or desktop edit date', () async {
      final withNote = _playlist(await playlist(description: 'Rainy days'));
      expect(withNote.header.image, MenuImage.playlist);
      expect(withNote.header.title, 'Chill');
      expect(withNote.header.note, 'Rainy days');
      expect(withNote.header.subtitle, contains('3 songs'));
      expect(withNote.header.action!.tooltip, enL10n.playlistMenuChangeCover);

      final bare = await playlist(name: 'Bare');
      expect(_playlist(bare).header.note, isNull);
      final desk = _playlist(bare, desktop: true).header.note!;
      expect(desk, startsWith('Edited '));
    });

    test('origin is the playlist page', () async {
      final detail = await playlist();
      expect(_playlist(detail).origin, MenuOrigin.playlist(detail.summary.uid));
    });

    test(
      'M3U rows are live (not "coming soon") with the export hint',
      () async {
        final spec = _playlist(await playlist());
        expect(rowOf(spec, MenuItemId.playlistExportM3u).soon, isFalse);
        expect(
          rowOf(spec, MenuItemId.playlistExportM3u).subtitle,
          enL10n.playlistMenuExportM3uHint,
        );
      },
    );
  });

  group('edited date', () {
    String? note(String language) => playlistMenuHeader(
      PlaylistSummary(
        id: 1,
        uid: 'p',
        name: 'Chill',
        description: '',
        isFavorites: false,
        trackCount: 0,
        durationMs: 0,
        createdAt: 0,
        updatedAt: DateTime(2025, 6, 8, 12).millisecondsSinceEpoch,
        autoCovers: const [],
      ),
      lookupAppLocalizations(Locale(language)),
      desktop: true,
    ).note;

    test('the edited date reads day first in English', () {
      expect(note('en'), contains('08/06/2025'));
    });

    test('the edited date keeps two digits in Vietnamese', () {
      expect(note('vi'), contains('08/06/2025'));
    });
  });

  group('Favorites menu', () {
    Future<PlaylistDetail> favorites({
      int songs = 2,
      bool missing = false,
    }) async {
      final tracks = [
        ...await fx.tracks(songs),
        if (missing) await fx.track('gone', status: TrackStatus.missing),
      ];
      if (tracks.isNotEmpty) {
        await fx.repo.addToPlaylists(
          tracks: tracks,
          playlistUids: [PlaylistUids.favorites],
        );
      }
      return _load(fx, PlaylistUids.favorites);
    }

    test(
      'rows: no Edit, Delete, cover button, Ask AI; Thích hết dimmed on bar',
      () async {
        final spec = _favorites(await favorites());
        expect(idsOf(spec.groups), [
          [MenuItemId.play, MenuItemId.shuffle],
          [MenuItemId.playlistSaveAs],
          [MenuItemId.goTo],
        ]);
        expect(idsOf(spec.advanced), [
          [MenuItemId.copy],
          [MenuItemId.playlistExportM3u],
          [MenuItemId.playlistClearFavorites],
        ]);
        expect(spec.actionBar?.kind, MenuBarKind.collection);
        expect(
          spec.actionBar?.favoriteDisabledReason,
          enL10n.libraryMenuBarAlreadyFavorites,
        );
        expect(spec.header.action, isNull);
        expect(spec.header.title, enL10n.playlistFavoritesName);
        expect(spec.header.itemKey, PlaylistUids.favorites);
        expect(hasRow(spec, MenuItemId.playlistExportM3uRelative), isFalse);
        expect(hasRow(spec, MenuItemId.playlistDelete), isFalse);
      },
    );

    test('on its own page only Go to is left out', () async {
      final spec = _favorites(await favorites(), own: true);
      expect(idsOf(spec.groups), [
        [MenuItemId.play, MenuItemId.shuffle],
        [MenuItemId.playlistSaveAs],
      ]);
      expect(idsOf(spec.advanced), [
        [MenuItemId.copy],
        [MenuItemId.playlistExportM3u],
        [MenuItemId.playlistClearFavorites],
      ]);
    });

    test('three Favorites page rows stay outside when Keep is added', () async {
      final detail = await favorites(missing: true);
      for (final withKeep in [false, true]) {
        final spec = buildFavoritesMenu(
          detail,
          menuEnv(),
          onOwnPage: true,
          desktop: false,
          today: _today,
          keep: [
            if (withKeep)
              const MenuItemSpec(
                MenuItemId.keepOffline,
                icon: KIcons.heart,
                title: 'Keep',
              ),
          ],
        );
        expect(idsOf(spec.groups).expand((g) => g), <MenuItemId>[
          .play,
          .shuffle,
          .playlistSaveAs,
        ]);
        expect(idsOf(spec.advanced).expand((g) => g), <MenuItemId>[
          if (withKeep) .keepOffline,
          .copy,
          .playlistExportM3u,
          .playlistRemoveMissing,
          .playlistClearFavorites,
        ]);
      }
    });
    test('Save as names the copy "Favorites (date)"', () async {
      final spec = _favorites(await favorites());
      final save = rowOf(spec, MenuItemId.playlistSaveAs);
      expect(save.subtitle, startsWith('Favorites ('));
      expect(save.subtitle, contains('2026'));
      expect(save.action, isA<RunAction>());
    });

    test('Remove all is danger with the count, dimmed at 0', () async {
      final full = _favorites(await favorites(songs: 3));
      final clear = rowOf(full, MenuItemId.playlistClearFavorites);
      expect(clear.danger, isTrue);
      expect(clear.enabled, isTrue);
      expect(clear.subtitle, enL10n.playlistMenuClearFavoritesHint(3));
    });

    test(
      'empty Favorites: Remove all and export are dimmed, no queue',
      () async {
        final empty = _favorites(await favorites(songs: 0));
        expect(
          rowOf(empty, MenuItemId.playlistClearFavorites).enabled,
          isFalse,
        );
        expect(rowOf(empty, MenuItemId.playlistExportM3u).enabled, isFalse);
        expect(empty.queueIds, isEmpty);
      },
    );

    test('Remove missing songs only when some are missing', () async {
      expect(
        hasRow(_favorites(await favorites()), MenuItemId.playlistRemoveMissing),
        isFalse,
      );
    });

    test(
      'Remove missing songs appears with the count when some are missing',
      () async {
        final spec = _favorites(await favorites(missing: true));
        expect(
          rowOf(spec, MenuItemId.playlistRemoveMissing).subtitle,
          enL10n.playlistMenuRemoveUnavailableHint(1),
        );
        expect(spec.queueIds, hasLength(2));
      },
    );

    test('Play carries the favorites context', () async {
      final spec = _favorites(await favorites());
      final play = rowOf(spec, MenuItemId.play).action! as PlayAction;
      expect(play.context.kind, PlayContextKind.favorites);
    });
  });
}
