import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/registry_entries.dart';
import 'package:hilody/src/library/data/favorites_repository.dart';
import 'package:hilody/src/library/data/membership/membership_repository.dart';
import 'package:hilody/src/library/state/favorites_providers.dart';
import 'package:hilody/src/library/state/membership/membership_providers.dart';
import 'package:hilody/src/library/ui/menus/menu_page_presenter.dart'
    show menuLoadLimit;
import 'package:hilody/src/media/domain/remote_sources.dart';
import 'package:hilody/src/online/data/tracks/online_track_writer.dart';
import 'package:hilody/src/online/domain/contract/declared_scripts.dart';
import 'package:hilody/src/online/domain/contract/online_capabilities.dart';
import 'package:hilody/src/online/data/match/play_match_store.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/domain/match/play_result.dart';
import 'package:hilody/src/online/state/actions/online_copy_link.dart';
import 'package:hilody/src/online/state/actions/online_radio.dart';
import 'package:hilody/src/online/state/match/match_states.dart'
    hide StoredMatch;
import 'package:hilody/src/online/state/online_data_providers.dart';
import 'package:hilody/src/online/state/search/online_play.dart';
import 'package:hilody/src/online/state/source/playing_sources_provider.dart';
import 'package:hilody/src/online/ui/menus/online_menu_actions.dart';
import 'package:hilody/src/online/ui/menus/online_menu_present.dart';
import 'package:hilody/src/online/ui/rows/online_card_row.dart';
import 'package:hilody/src/platform/state/network_cost_provider.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/plugins/data/run/run_cancel.dart';
import 'package:hilody/src/plugins/data/store/plugin_rows.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody/src/plugins/state/remote_sources_provider.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../database/support/test_db.dart';
import '../../../library/ui/add_to_playlist/support/flow_harness.dart';
import '../../../library/ui/add_to_playlist/support/picker_host.dart';
import '../../../plugins/data/store_test_support.dart';
import '../../../support/async_settle.dart';
import '../../../support/fake_playback_commands.dart';
import '../../../support/icon_button_finders.dart';
import '../../state/browse/browse_fixtures.dart' show browseKey;
import '../../state/detail/detail_support.dart' show artistKey;
import '../../match/match_fakes.dart';
import '../../tracks/tracks_test_support.dart';
import '../online_ui_support.dart' show audius, sourceId;
import 'menu_support.dart';

const _cardId = 'blinding-lights';

OnlineCard _song({
  Duration? duration = const Duration(minutes: 3, seconds: 20),
  List<CardRef> artists = const [CardRef(id: 'the-weeknd', name: 'The Weeknd')],
  String? webUrl = 'https://music.audius.co/the-weeknd/blinding-lights',
  String? artist = 'The Weeknd',
  String? subtitle,
}) => OnlineCard(
  kind: OnlineCardKind.track,
  id: _cardId,
  title: 'Blinding Lights',
  artist: artist,
  subtitle: subtitle,
  artists: artists,
  duration: duration,
  webUrl: webUrl,
);

final _list = BrowseListKey(browseKey, 0);

Widget _row(OnlineCard card, [OnlineListKey? key]) =>
    OnlineCardRow(card: card, listKey: key ?? _list, onPlay: () {});

AppLocalizations get _en => lookupAppLocalizations(const Locale('en'));

/// The heart in the menu's header: empty, filled, and dimmed for an unread
/// state.
Finder get _heart => bySheetIconButton(_en.libraryFavoriteAdd);
Finder get _hearted => bySheetIconButton(_en.libraryFavoriteRemove);
Finder get _unreadHeart => bySheetIconButton(
  '${_en.libraryFavoriteAdd}, ${_en.libraryMenuBarStatusUnknown}',
);

/// Opens the menu of the row with its ⋮.
Future<void> _openMore(WidgetTester tester) async {
  await tester.tap(find.byIcon(KIcons.moreVert));
  await settleMenu(tester);
}

/// Records radio starts; answers with [result].
class _FakeRadio implements OnlineRadio {
  final starts = <String>[];
  RunCancel? cancel;
  OnlinePlayResult result = OnlinePlayResult.played;

  @override
  Future<OnlinePlayResult> start(
    String installId,
    DeclaredScripts scripts,
    OnlineCard seed,
    String sourceName, {
    required RunCancel cancel,
  }) async {
    starts.add('${seed.id}@$sourceName');
    this.cancel = cancel;
    return result;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _withRelated = OnlineCapabilities(artist: true, related: true);

/// A store that remembers nothing.
class _NoMatches implements PlayMatchStore {
  @override
  Future<StoredMatch?> chosenOf(PlayKey key) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The installs that play are [installs].
List<Override> _playing(List<String> installs, FakeMatcher matcher) => [
  playMatchStoreProvider.overrideWithValue(_NoMatches()),
  playMatcherProvider.overrideWithValue(matcher),
  playingSourcesProvider.overrideWithValue(
    AsyncData([for (final id in installs) playingRow(id)]),
  ),
];

void main() {
  for (final (name, installs, duration, shown) in [
    ('another source plays', [sourceId, 'yt'], true, true),
    ('only its own source plays', [sourceId], true, false),
    ('a live station', [sourceId, 'yt'], false, false),
  ]) {
    testWidgets('"Listen on another source" when $name: $shown', (
      tester,
    ) async {
      final matcher = FakeMatcher();
      final rig = MenuRig();
      await rig.pump(
        tester,
        _row(_song(duration: duration ? const Duration(seconds: 200) : null)),
        extra: _playing(installs, matcher),
      );
      await _openMore(tester);
      // Opening the menu asks no source.
      expect(matcher.asked, isEmpty);
      final advanced = find.text(_en.libraryMenuAdvanced);
      expect(advanced, shown ? findsOneWidget : findsNothing);
      if (shown) {
        await tester.tap(advanced);
        await settleMenu(tester);
        expect(find.text(_en.onlineOtherSourceRow), findsOneWidget);
      }
    });
  }

  testWidgets('with a related script the menu offers a radio from the song', (
    tester,
  ) async {
    final radio = _FakeRadio();
    final rig = MenuRig(capabilities: _withRelated);
    await rig.pump(
      tester,
      _row(_song()),
      extra: [onlineRadioProvider.overrideWithValue(radio)],
    );
    await _openMore(tester);
    expect(find.text(_en.onlineStartRadio), findsOneWidget);
    expect(find.text(_en.onlineStartRadioHint('Audius')), findsOneWidget);
    await tester.tap(find.text(_en.onlineStartRadio));
    await settleMenu(tester);
    expect(radio.starts, ['$_cardId@Audius']);
  });

  testWidgets('a view-only source offers no radio', (tester) async {
    final rig = MenuRig(
      capabilities: const OnlineCapabilities(
        plays: false,
        artist: true,
        related: true,
      ),
    );
    await rig.pump(tester, _row(_song()));
    await _openMore(tester);
    expect(find.text(_en.onlineStartRadio), findsNothing);
  });

  testWidgets('a failed radio says playback could not start', (tester) async {
    final radio = _FakeRadio()..result = OnlinePlayResult.failed;
    final rig = MenuRig(capabilities: _withRelated);
    await rig.pump(
      tester,
      _row(_song()),
      extra: [onlineRadioProvider.overrideWithValue(radio)],
    );
    await _openMore(tester);
    await tester.tap(find.text(_en.onlineStartRadio));
    await settleMenu(tester);
    expect(find.text(_en.libraryPlayFailed), findsOneWidget);
  });

  testWidgets('a live station (no duration) has no radio or library row', (
    tester,
  ) async {
    final rig = MenuRig(capabilities: _withRelated);
    await rig.pump(tester, _row(_song(duration: null)));
    await _openMore(tester);
    expect(find.text(_en.libraryMenuAddToLibrary), findsNothing);
    expect(find.text(_en.onlineStartRadio), findsNothing);
    expect(find.text(_en.libraryMenuRemoveFromLibrary), findsNothing);
  });

  testWidgets('the menu has the rows of an online song and no others', (
    tester,
  ) async {
    final rig = MenuRig();
    await rig.pump(tester, _row(_song()));
    await _openMore(tester);

    expect(find.text('Blinding Lights'), findsWidgets);
    expect(find.text('3:20 · Audius'), findsOneWidget);
    expect(_heart, findsOneWidget);
    expect(find.text(_en.libraryMenuBarPlaylist), findsOneWidget);
    expect(find.text(_en.libraryMenuAddToLibrary), findsOneWidget);
    expect(find.byIcon(KIcons.addToLibrary), findsOneWidget);
    expect(find.text(_en.libraryMenuGoArtist), findsOneWidget);
    expect(find.text(_en.libraryMenuCopy), findsOneWidget);
    expect(find.text(_en.libraryMenuAdvanced), findsNothing);
    expect(find.text(_en.libraryMenuBarNext), findsOneWidget);
    expect(find.text(_en.libraryMenuBarQueueEnd), findsOneWidget);
    expect(find.text(_en.libraryInfoOpenOn('Audius')), findsOneWidget);
    // Not drawn for online songs.
    expect(find.textContaining('Ask AI'), findsNothing);
    expect(find.textContaining('Download'), findsNothing);
    expect(find.textContaining('radio'), findsNothing);
  });

  testWidgets('a song with a radio and a link shows five rows, no Advanced '
      'and no Select', (tester) async {
    final rig = MenuRig(capabilities: _withRelated)..setInLibrary({_cardId});
    await rig.pump(tester, _row(_song()));
    await _openMore(tester);
    for (final row in [
      _en.onlineStartRadio,
      _en.libraryMenuGoArtist,
      _en.libraryMenuCopy,
      _en.libraryInfoOpenOn('Audius'),
      _en.libraryMenuRemoveFromLibrary,
    ]) {
      expect(find.text(row), findsOneWidget, reason: row);
    }
    expect(find.text(_en.libraryMenuAdvanced), findsNothing);
    expect(find.text(_en.libraryMenuSelect), findsNothing);
  });

  testWidgets('a song with no duration names only the source', (tester) async {
    final rig = MenuRig();
    await rig.pump(tester, _row(_song(duration: null)));
    await _openMore(tester);
    expect(find.text('Audius'), findsOneWidget);
  });

  testWidgets('a song that is a favourite offers to remove it', (tester) async {
    final rig = MenuRig()..setFavorites({_cardId});
    await rig.pump(tester, _row(_song()));
    await tester.pump();
    await _openMore(tester);
    expect(_hearted, findsOneWidget);
  });

  testWidgets('the header of a song without artist says so, not the subtitle', (
    tester,
  ) async {
    final rig = MenuRig();
    await rig.pump(
      tester,
      _row(_song(artist: null, artists: const [], subtitle: 'plugin subtitle')),
    );
    await _openMore(tester);
    // Row line 2 and the menu header; the subtitle is only the row's line 3.
    expect(find.text(_en.libraryInfoUnknownArtist), findsNWidgets(2));
    expect(find.text('plugin subtitle'), findsOneWidget);
  });

  testWidgets('no artist page, no artist id, or no link leave their rows out', (
    tester,
  ) async {
    final rig = MenuRig(
      capabilities: const OnlineCapabilities(),
      copyable: false,
    );
    await rig.pump(tester, _row(_song()));
    await _openMore(tester);
    expect(find.textContaining('Go to artist'), findsNothing);
    expect(find.text(_en.libraryMenuAdvanced), findsNothing);
    expect(find.text(_en.libraryMenuBarPlaylist), findsOneWidget);
  });

  testWidgets('an artist with no id has no "go to artist" row', (tester) async {
    final rig = MenuRig();
    await rig.pump(
      tester,
      _row(_song(artists: const [CardRef(name: 'The Weeknd')])),
    );
    await _openMore(tester);
    expect(find.textContaining('Go to artist'), findsNothing);
  });

  testWidgets('on that artist\'s own page the row is left out', (tester) async {
    final rig = MenuRig();
    await rig.pump(
      tester,
      _row(
        _song(
          artists: const [CardRef(id: 'art-1', name: 'The Weeknd')],
        ),
        DetailListKey(artistKey),
      ),
    );
    await _openMore(tester);
    expect(find.textContaining('Go to artist'), findsNothing);
  });

  testWidgets(
    'on the first artist\'s own page "go to artist" targets the second artist',
    (tester) async {
      final rig = MenuRig();
      await rig.pump(
        tester,
        _row(
          _song(
            artists: const [
              CardRef(id: 'art-1', name: 'The Weeknd'),
              CardRef(id: 'art-2', name: 'Daft Punk'),
            ],
          ),
          DetailListKey(artistKey),
        ),
      );
      await _openMore(tester);
      expect(find.text(_en.libraryMenuGoArtist), findsOneWidget);
      expect(find.text('Daft Punk'), findsOneWidget);
      await tester.tap(find.text(_en.libraryMenuGoArtist));
      await tester.pumpAndSettle();
      expect(find.text('artist page art-2'), findsOneWidget);
    },
  );

  testWidgets('"go to artist" opens the artist page', (tester) async {
    final rig = MenuRig();
    await rig.pump(tester, _row(_song()));
    await _openMore(tester);
    await tester.tap(find.text(_en.libraryMenuGoArtist));
    await tester.pumpAndSettle();
    expect(find.text('artist page the-weeknd'), findsOneWidget);
  });

  testWidgets('opening and closing the menu writes nothing', (tester) async {
    final rig = MenuRig();
    await rig.pump(tester, _row(_song()));
    await _openMore(tester);
    // Close it by tapping outside the panel.
    await tester.tapAt(const Offset(2, 2));
    await tester.pumpAndSettle();
    expect(find.text(_en.libraryMenuBarNext), findsNothing);
    expect(rig.writer.written, isEmpty);
    expect(rig.writer.addedToLibrary, isEmpty);
    expect(rig.favorites.calls, isEmpty);
    expect(rig.commands.calls, isEmpty);
  });

  testWidgets('long press and right click open the same menu', (tester) async {
    final rig = MenuRig();
    await rig.pump(tester, _row(_song()));
    await tester.longPress(find.text('Blinding Lights'));
    await settleMenu(tester);
    expect(find.text(_en.libraryMenuBarNext), findsOneWidget);
    await tester.tapAt(const Offset(2, 2));
    await tester.pumpAndSettle();

    final mouse = await tester.startGesture(
      tester.getCenter(find.text('Blinding Lights')),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryButton,
    );
    await mouse.up();
    await settleMenu(tester);
    expect(find.text(_en.libraryMenuBarNext), findsOneWidget);
  });

  testWidgets(
    'the heart bar action adds through the library flow and announces library entry',
    (tester) async {
      final rig = MenuRig();
      await rig.pump(tester, _row(_song()));
      await _openMore(tester);
      await tester.tap(_heart);
      await settleMenu(tester);
      expect(rig.writer.written, [
        [_cardId],
      ]);
      expect(rig.favorites.calls, hasLength(1));
      expect(rig.favorites.calls.single.$1, [rig.writer.idOf(_cardId)]);
      expect(rig.favorites.calls.single.$2, isTrue);
      expect(find.text(_en.libraryFavoriteAddedWithLibrary), findsOneWidget);
      expect(find.text(_en.libraryMenuBarNext), findsNothing);
    },
  );

  testWidgets(
    'the heart bar action toggles in place when already in library, and closes to ask before removing',
    (tester) async {
      final rig = MenuRig()..setInLibrary({_cardId});
      await rig.pump(tester, _row(_song()));
      await _openMore(tester);
      await tester.tap(_heart);
      await settleMenu(tester);
      expect(find.text(_en.onlineFavoriteAdded).hitTestable(), findsOneWidget);
      // Still open after toggling ♥ on an already-in-library song.
      expect(find.text(_en.libraryMenuBarNext), findsOneWidget);

      await tester.pump(const Duration(seconds: 6));
      rig.setFavorites({_cardId});
      await tester.pump();
      expect(_hearted, findsOneWidget);
      await tester.tap(_hearted);
      await settleMenu(tester);
      // Menu must close before showing the unfavorite confirmation dialog.
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.text(_en.libraryMenuBarNext), findsNothing);
      expect(find.text(_en.libraryUnfavoriteTitleOne), findsOneWidget);
      await tester.tap(find.text(_en.libraryFavoriteRemove));
      await settleMenu(tester);
      expect(rig.favorites.calls.last.$1, [rig.writer.idOf(_cardId)]);
      expect(rig.favorites.calls.last.$2, isFalse);
      expect(find.text(_en.onlineFavoriteRemoved), findsOneWidget);
    },
  );

  testWidgets('a failed favourite write says so', (tester) async {
    final rig = MenuRig();
    rig.writer.failure = const OnlineWriteRefused('plugin gone');
    await rig.pump(tester, _row(_song()));
    await _openMore(tester);
    await tester.tap(_heart);
    await settleMenu(tester);
    expect(find.text(_en.libraryFavoriteFailed), findsOneWidget);
    expect(find.text(_en.onlineFavoriteAdded), findsNothing);
    expect(find.text(_en.libraryFavoriteAddedWithLibrary), findsNothing);
  });

  group('Add / Remove from library row', () {
    testWidgets('adds song when not in library and announces it', (
      tester,
    ) async {
      final rig = MenuRig();
      await rig.pump(tester, _row(_song()));
      await _openMore(tester);
      expect(find.text(_en.libraryMenuAddToLibrary), findsOneWidget);
      expect(find.text(_en.libraryMenuRemoveFromLibrary), findsNothing);
      await tester.tap(find.text(_en.libraryMenuAddToLibrary));
      await settleMenu(tester);
      expect(rig.writer.addedToLibrary, [
        [_cardId],
      ]);
      expect(find.text(_en.libraryAddedToLibrary), findsOneWidget);
    });

    testWidgets('stays quiet when addToLibrary reports zero newly added', (
      tester,
    ) async {
      final rig = MenuRig()..writer.addResultAdded = 0;
      await rig.pump(tester, _row(_song()));
      await _openMore(tester);
      await tester.tap(find.text(_en.libraryMenuAddToLibrary));
      await settleMenu(tester);
      expect(rig.writer.addedToLibrary, [
        [_cardId],
      ]);
      expect(find.text(_en.libraryAddedToLibrary), findsNothing);
    });

    testWidgets('failed add to library shows failure toast', (tester) async {
      final rig = MenuRig()
        ..writer.failure = const OnlineWriteRefused('plugin gone');
      await rig.pump(tester, _row(_song()));
      await _openMore(tester);
      await tester.tap(find.text(_en.libraryMenuAddToLibrary));
      await settleMenu(tester);
      expect(find.text(_en.libraryAddToLibraryFailed), findsOneWidget);
    });

    testWidgets(
      'in-library song shows the remove row, confirms, removes, and supports Undo',
      (tester) async {
        final rig = MenuRig()..setInLibrary({_cardId});
        await rig.pump(tester, _row(_song()));
        await _openMore(tester);
        expect(find.text(_en.libraryMenuAddToLibrary), findsNothing);
        expect(find.text(_en.libraryMenuRemoveFromLibrary), findsOneWidget);
        expect(find.byIcon(KIcons.removeFromLibrary), findsOneWidget);

        await tester.tap(find.text(_en.libraryMenuRemoveFromLibrary));
        await settleMenu(tester);
        expect(find.text(_en.libraryRemoveTitleOne), findsOneWidget);

        await tester.tap(find.text('Cancel'));
        await settleMenu(tester);
        expect(rig.membership.removed, isEmpty);

        await _openMore(tester);
        await tester.tap(find.text(_en.libraryMenuRemoveFromLibrary));
        await settleMenu(tester);
        await tester.tap(find.text(_en.libraryMenuRemoveFromLibrary));
        await settleMenu(tester);
        expect(rig.membership.removed, hasLength(1));
        expect(
          find.text(_en.libraryRemovedOne('Blinding Lights')),
          findsOneWidget,
        );
        expect(find.text(_en.libraryMenuUndo), findsOneWidget);

        await tester.tap(find.text(_en.libraryMenuUndo));
        await settleMenu(tester);
        expect(rig.membership.undone, hasLength(1));
      },
    );

    testWidgets('remove from library dialog stays usable at text scale 2.0', (
      tester,
    ) async {
      final rig = MenuRig()..setInLibrary({_cardId});
      await rig.pump(tester, _row(_song()), textScale: 2.0);
      await _openMore(tester);
      await tester.ensureVisible(find.text(_en.libraryMenuRemoveFromLibrary));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_en.libraryMenuRemoveFromLibrary));
      await settleMenu(tester);
      expect(tester.takeException(), isNull);
      expect(find.text(_en.libraryRemoveTitleOne), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
      expect(find.text(_en.libraryMenuRemoveFromLibrary), findsOneWidget);
      await tester.ensureVisible(find.text('Cancel'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await settleMenu(tester);
    });

    testWidgets('failed upsert before remove shows failure toast', (
      tester,
    ) async {
      final rig = MenuRig()
        ..setInLibrary({_cardId})
        ..writer.failure = const OnlineWriteRefused('plugin gone');
      await rig.pump(tester, _row(_song()));
      await _openMore(tester);
      await tester.tap(find.text(_en.libraryMenuRemoveFromLibrary));
      await settleMenu(tester);
      expect(find.text(_en.libraryRemoveFailed), findsOneWidget);
    });

    testWidgets(
      'failed library lookup disables library row and tap writes nothing',
      (tester) async {
        final rig = MenuRig()..libraryLocators.failure = StateError('db error');
        await rig.pump(tester, _row(_song()));
        await _openMore(tester);
        expect(find.text(_en.libraryMenuAddToLibrary), findsOneWidget);
        expect(find.text(_en.libraryMenuRemoveFromLibrary), findsNothing);
        await tester.tap(find.text(_en.libraryMenuAddToLibrary));
        await settleMenu(tester);
        expect(rig.writer.addedToLibrary, isEmpty);
        expect(rig.writer.written, isEmpty);
        expect(find.text(_en.libraryMenuBarNext), findsOneWidget);
      },
    );

    testWidgets(
      'timed out library lookup disables library row and tap writes nothing',
      (tester) async {
        final rig = MenuRig()..libraryLocators.gate = Completer<Set<String>>();
        await rig.pump(tester, _row(_song()));
        await tester.tap(find.byIcon(KIcons.moreVert));
        await tester.pump();
        await tester.pump(menuLoadLimit);
        await settleMenu(tester);
        expect(find.text(_en.libraryMenuAddToLibrary), findsOneWidget);
        expect(find.text(_en.libraryMenuRemoveFromLibrary), findsNothing);
        await tester.tap(find.text(_en.libraryMenuAddToLibrary));
        await settleMenu(tester);
        expect(rig.writer.addedToLibrary, isEmpty);
        expect(rig.writer.written, isEmpty);
        expect(find.text(_en.libraryMenuBarNext), findsOneWidget);
      },
    );

    testWidgets('erroring plugin row never offers Add to library', (
      tester,
    ) async {
      final rig = MenuRig(
        pluginRowOverride: installedPluginProvider(sourceId).overrideWithValue(
          AsyncError<PluginRow?>(StateError('plugin db'), StackTrace.empty),
        ),
      );
      await rig.pump(tester, _row(_song()));
      await _openMore(tester);
      expect(find.text(_en.libraryMenuAddToLibrary), findsNothing);
      expect(find.text(_en.libraryNotFoundMessage), findsOneWidget);
    });

    testWidgets('never-emitting plugin row never offers Add to library', (
      tester,
    ) async {
      final rig = MenuRig(
        pluginRowOverride: installedPluginProvider(sourceId)
            .overrideWithValue(const AsyncLoading<PluginRow?>()),
      );
      await rig.pump(tester, _row(_song()));
      await tester.tap(find.byIcon(KIcons.moreVert));
      await tester.pump();
      await tester.pump(menuLoadLimit);
      await settleMenu(tester);
      expect(find.text(_en.libraryMenuAddToLibrary), findsNothing);
      expect(find.text(_en.libraryNotFoundMessage), findsOneWidget);
    });

    testWidgets(
      'loading plugin row resolves in-library song as Remove from library',
      (tester) async {
        final plugins = StreamController<List<PluginRow>>.broadcast();
        addTearDown(plugins.close);
        final rig = MenuRig(
          pluginRowOverride: installedPluginProvider(sourceId).overrideWith(
            (ref) => ref
                .watch(installedPluginsProvider)
                .whenData(
                  (rows) =>
                      rows.where((r) => r.installId == sourceId).firstOrNull,
                ),
          ),
        )..setInLibrary({_cardId});
        await rig.pump(
          tester,
          _row(_song()),
          extra: [
            installedPluginsProvider.overrideWith((ref) => plugins.stream),
          ],
        );
        await tester.tap(find.byIcon(KIcons.moreVert));
        await tester.pump();
        plugins.add([audius()]);
        await settleMenu(tester);
        expect(find.text(_en.libraryMenuAddToLibrary), findsNothing);
        expect(find.text(_en.libraryMenuRemoveFromLibrary), findsOneWidget);
      },
    );

    testWidgets(
      'real DB: adding to library updates reopened menu to Remove from library',
      (tester) async {
        late AppDatabase db;
        late PluginRows rows;
        late String installId;
        late PluginRow pluginRow;
        late OnlineTrackWriter writer;
        await tester.runAsync(() async {
          db = openTestDb();
          rows = PluginRows(db, clock: () => 1000);
          installId = testInstallId();
          pluginRow = await installStreaming(rows, installId: installId);
          writer = OnlineTrackWriter(
            db,
            rows,
            configOf(db, rows),
            storageOf(db),
            now: () => 1000,
          );
        });
        addTearDown(db.close);

        tester.view.physicalSize = const Size(412, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final container = ProviderContainer(
          retry: (_, _) => null,
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            pluginRowsProvider.overrideWithValue(rows),
            onlineTrackWriterProvider.overrideWithValue(writer),
            libraryMembershipProvider.overrideWithValue(
              MembershipRepository(db),
            ),
            favoritesControllerProvider.overrideWithValue(
              FavoritesRepository(db, now: () => 2000),
            ),
            onlineCapabilitiesProvider(installId).overrideWithValue(
              const OnlineCapabilities(album: true, artist: true),
            ),
            copyableLinkProvider.overrideWith((ref, key) async => true),
            playbackCommandsProvider.overrideWithValue(FakePlaybackCommands()),
            nowPlayingProvider.overrideWith((ref) => const Stream.empty()),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: buildHilodyTheme(brightness: Brightness.light),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: OnlineCardRow(
                  card: _song(),
                  listKey: BrowseListKey((
                    installId: installId,
                    installedAt: pluginRow.installedAt,
                    packageSha256: pluginRow.packageSha256,
                  ), 0),
                  onPlay: () {},
                ),
              ),
            ),
          ),
        );
        await settleIo(tester, andSettle: true);

        Future<void> openMenu() async {
          await tester.tap(find.byIcon(KIcons.moreVert));
          // The menu reads the database several times, then looks for another
          // place to play, itself capped by a timer.
          await pumpUntil(
            tester,
            () => find.byType(KMenuActionBar).evaluate().isNotEmpty,
            step: const Duration(milliseconds: 10),
            maxFake: const Duration(seconds: 2),
            what: 'the song menu',
          );
          await settleIo(tester, andSettle: true);
        }

        // Initially not in library.
        await openMenu();
        expect(find.text(_en.libraryMenuAddToLibrary), findsOneWidget);
        expect(find.text(_en.libraryMenuRemoveFromLibrary), findsNothing);

        // Add to library -> reopen -> now shows "Remove from library".
        await tester.tap(find.text(_en.libraryMenuAddToLibrary));
        await settleIo(tester, andSettle: true);
        expect(find.text(_en.libraryAddedToLibrary), findsOneWidget);

        await openMenu();
        expect(find.text(_en.libraryMenuAddToLibrary), findsNothing);
        expect(find.text(_en.libraryMenuRemoveFromLibrary), findsOneWidget);

        // Remove from library -> confirm -> reopen -> shows "Add to library".
        await tester.tap(find.text(_en.libraryMenuRemoveFromLibrary));
        await settleIo(tester, andSettle: true);
        await tester.tap(find.text(_en.libraryMenuRemoveFromLibrary));
        await settleIo(tester, andSettle: true);

        await openMenu();
        expect(find.text(_en.libraryMenuAddToLibrary), findsOneWidget);
        expect(find.text(_en.libraryMenuRemoveFromLibrary), findsNothing);

        // Add to Favorites -> K4 trigger adds to library -> reopen shows both.
        await tester.tap(_heart);
        await settleIo(tester, andSettle: true);

        await openMenu();
        expect(_hearted, findsOneWidget);
        expect(find.text(_en.libraryMenuRemoveFromLibrary), findsOneWidget);
      },
    );
  });

  group('Unknown favourite state in menu', () {
    testWidgets(
      'never-emitting favourites stream disables favourite bar action after limit',
      (tester) async {
        final controller = StreamController<Set<String>>();
        addTearDown(controller.close);
        final rig = MenuRig(favoritesStream: controller.stream);
        await rig.pump(tester, _row(_song()));
        await tester.tap(find.byIcon(KIcons.moreVert));
        await tester.pump();
        await tester.pump(menuLoadLimit);
        await settleMenu(tester);

        expect(_unreadHeart, findsOneWidget);
        await tester.tap(_unreadHeart);
        await settleMenu(tester);
        expect(rig.writer.written, isEmpty);
        expect(rig.favorites.calls, isEmpty);
        // Menu stays open because the disabled action has no callback.
        expect(find.text(_en.libraryMenuBarNext), findsOneWidget);
      },
    );

    testWidgets(
      'erroring favourites stream disables favourite bar action and tap writes nothing',
      (tester) async {
        final rig = MenuRig(
          favoritesStream: Stream<Set<String>>.error(StateError('db')),
        );
        await rig.pump(tester, _row(_song()));
        await _openMore(tester);
        expect(_unreadHeart, findsOneWidget);
        await tester.tap(_unreadHeart);
        await settleMenu(tester);
        expect(rig.writer.written, isEmpty);
        expect(rig.favorites.calls, isEmpty);
        expect(find.text(_en.libraryMenuBarNext), findsOneWidget);
      },
    );

    testWidgets(
      'delayed favourites emission within limit resolves enabled bar action',
      (tester) async {
        final controller = StreamController<Set<String>>();
        addTearDown(controller.close);
        final rig = MenuRig(favoritesStream: controller.stream);
        await rig.pump(tester, _row(_song()));
        await tester.tap(find.byIcon(KIcons.moreVert));
        await tester.pump();
        controller.add({_cardId});
        await settleMenu(tester);
        expect(_hearted, findsOneWidget);
      },
    );

    testWidgets('a change while the menu is still loading shows on the bar', (
      tester,
    ) async {
      final rig = MenuRig()..copyableGate = Completer<bool>();
      await rig.pump(tester, _row(_song()));
      await tester.tap(find.byIcon(KIcons.moreVert));
      await tester.pump();
      await tester.pump();
      rig.setFavorites({_cardId});
      await tester.pump();
      expect(find.byType(KMenuActionBar), findsNothing);

      rig.copyableGate!.complete(true);
      await settleMenu(tester);
      expect(_hearted, findsOneWidget);
    });
  });

  testWidgets(
    'the action bar writes the one row when pressed, then queues it',
    (tester) async {
      final rig = MenuRig();
      await rig.pump(
        tester,
        _row(_song()),
        extra: [
          networkOfflineProvider.overrideWithValue(false),
          remoteSourcesProvider.overrideWithValue(
            RemoteSources({
              sourceId: const RemoteSourceEntry(
                name: 'Audius',
                live: true,
                account: null,
                locked: false,
              ),
            }),
          ),
        ],
      );
      await _openMore(tester);
      expect(rig.writer.written, isEmpty);
      await tester.tap(find.text(_en.libraryMenuBarNext));
      await settleMenu(tester);
      expect(rig.writer.written, [
        [_cardId],
      ]);
      expect(rig.commands.calls, hasLength(1));
      expect(find.text(_en.libraryMenuPlayingNext), findsOneWidget);

      await tester.pump(const Duration(seconds: 6));
      await _openMore(tester);
      await tester.tap(find.text(_en.libraryMenuBarQueueEnd));
      await settleMenu(tester);
      expect(rig.writer.written, hasLength(2));
      expect(find.text(_en.libraryMenuQueued), findsOneWidget);
    },
  );

  testWidgets('Copy sub-page puts the link on the clipboard and says so', (
    tester,
  ) async {
    final rig = MenuRig();
    await rig.pump(tester, _row(_song()));
    await _openMore(tester);
    await tester.tap(find.text(_en.libraryMenuCopy));
    await settleMenu(tester);
    await tester.tap(
      find.text('https://music.audius.co/the-weeknd/blinding-lights'),
    );
    await settleMenu(tester);
    expect(rig.clipboard, [
      'https://music.audius.co/the-weeknd/blinding-lights',
    ]);
    expect(find.text(_en.libraryMenuCopied), findsOneWidget);
  });

  testWidgets('open on the source hands the link to the system', (
    tester,
  ) async {
    final rig = MenuRig();
    await rig.pump(tester, _row(_song()));
    await _openMore(tester);
    await tester.tap(find.text(_en.libraryInfoOpenOn('Audius')));
    await settleMenu(tester);
    expect(rig.opener.opened, [
      Uri.parse('https://music.audius.co/the-weeknd/blinding-lights'),
    ]);
    expect(find.text(_en.libraryInfoOpenLinkFailed), findsNothing);
  });

  testWidgets('a link the system cannot open says so', (tester) async {
    final rig = MenuRig();
    rig.opener.answer = Completer<bool>()..complete(false);
    await rig.pump(tester, _row(_song()));
    await _openMore(tester);
    await tester.tap(find.text(_en.libraryInfoOpenOn('Audius')));
    await settleMenu(tester);
    expect(find.text(_en.libraryInfoOpenLinkFailed), findsOneWidget);
  });

  testWidgets('two quick presses open one menu', (tester) async {
    final rig = MenuRig();
    await rig.pump(tester, _row(_song()));
    final context = tester.element(find.byType(OnlineCardRow));
    final first = openOnlineSongMenu(
      context,
      card: _song(),
      installId: sourceId,
    );
    final second = openOnlineSongMenu(
      context,
      card: _song(),
      installId: sourceId,
    );
    await settleMenu(tester);
    await second;
    expect(find.text(_en.libraryMenuBarNext), findsOneWidget);
    await tester.tapAt(const Offset(2, 2));
    await tester.pumpAndSettle();
    await first;
  });

  group('Thêm vào playlist…', () {
    testWidgets('a refused write closes the menu, so its message is seen', (
      tester,
    ) async {
      final rig = MenuRig();
      rig.writer.failure = StateError('refused');
      await rig.pump(tester, _row(_song()));
      await _openMore(tester);
      await tester.tap(find.text(_en.libraryMenuBarPlaylist));
      await settleMenu(tester);
      expect(find.byType(KMenuActionBar), findsNothing);
      expect(find.text(_en.playlistAddFailed).hitTestable(), findsOneWidget);
    });

    testWidgets('writes the one row, then a cancelled picker changes no '
        'playlist', (tester) async {
      final env = await FlowEnv.open(tester);
      final writer = CountingWriter();
      await pumpOpener(
        tester,
        overrides: [
          ...env.overrides,
          onlineTrackWriterProvider.overrideWithValue(writer),
          // Else the plugin rows' stream starts on the env's database.
          onlineCapabilitiesProvider(sourceId)
              .overrideWithValue(const OnlineCapabilities()),
        ],
        onOpen: (context) => unawaited(
          OnlineMenuActions(
            ProviderScope.containerOf(context),
            sourceId,
          ).addToPlaylist(context, _song()),
        ),
      );
      await tester.tap(find.text('open'));
      await pumpFlowUntil(
        tester,
        () => find.text(_en.playlistPickerTitle).evaluate().isNotEmpty,
        reason: 'the picker',
      );
      expect(writer.written, [
        [_cardId],
      ]);
      await settleBusy(tester);
      await tester.tap(find.text(_en.playlistCancel));
      await tester.pumpAndSettle();
      expect(find.text(_en.playlistPickerTitle), findsNothing);
      final summaries = await env.db(
        tester,
        () => env.store.watchSummaries().first,
      );
      expect(summaries.playlists, isEmpty);
      expect(summaries.favorites.trackCount, 0);
    });
  });

  testWidgets(
    'M2: widening past 1200 dp during online song menu reverse keeps live favorite valid and disposes after exit',
    (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);

      final rig = MenuRig();
      await rig.pump(tester, _row(_song()));
      await _openMore(tester);
      expect(find.byType(BottomSheet), findsOneWidget);

      final liveFav =
          tester
                  .widget<ValueListenableBuilder<bool>>(
                    find
                        .ancestor(
                          of: _heart,
                          matching: find.byType(ValueListenableBuilder<bool>),
                        )
                        .first,
                  )
                  .valueListenable
              as ValueNotifier<bool>;

      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.takeException(), isNull);
      expect(find.byType(BottomSheet), findsOneWidget);

      tester.view.physicalSize = const Size(1280, 800);
      await tester.pump(const Duration(milliseconds: 25));
      expect(tester.takeException(), isNull);
      // Still reversing in the overlay: liveFav must remain undisposed so any
      // remounting listener during exit stays valid.
      void noop() {}
      liveFav.addListener(noop);
      liveFav.removeListener(noop);
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 25));
        expect(tester.takeException(), isNull);
      }

      expect(find.byType(BottomSheet), findsNothing);
      expect(find.byType(Dialog), findsNothing);
      expect(() => liveFav.addListener(() {}), throwsFlutterError);
    },
  );

  testWidgets('a song with no row yet offers the keep row of its plugin, and '
      'writes only once it is chosen', (tester) async {
    final targets = <KeepTarget>[];
    final rig = MenuRig();
    await rig.pump(tester, _row(_song()), extra: [_keeping(targets)]);
    await _openMore(tester);
    expect(targets.single.installId, sourceId);
    expect(targets.single.trackIds, isEmpty);
    expect(rig.writer.written, isEmpty);
    expect(await targets.single.loadIds!(), hasLength(1));
    expect(rig.writer.written, [
      [_cardId],
    ]);
  });

  testWidgets('a live station has no keep row', (tester) async {
    final targets = <KeepTarget>[];
    await MenuRig().pump(
      tester,
      _row(_song(duration: null)),
      extra: [_keeping(targets)],
    );
    await _openMore(tester);
    expect(targets, isEmpty);
  });
}

Override _keeping(List<KeepTarget> targets) =>
    localCopiesUiProvider.overrideWithValue(
      LocalCopiesUi(
        menuRows: (target, locale) async {
          targets.add(target);
          return const [];
        },
      ),
    );
