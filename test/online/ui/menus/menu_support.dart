import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/library/domain/info/song_details.dart';
import 'package:hilody/src/library/state/browse/song_list_providers.dart';
import 'package:hilody/src/library/state/info/song_details_providers.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody/src/platform/state/file_manager_provider.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/library/domain/membership/library_membership.dart';
import 'package:hilody/src/library/domain/membership/saved_items.dart';
import 'package:hilody/src/library/state/favorites_providers.dart';
import 'package:hilody/src/library/state/membership/membership_providers.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/data/lookup/online_library_locators.dart';
import 'package:hilody/src/online/data/tracks/online_track_writer.dart';
import 'package:hilody/src/online/domain/contract/online_capabilities.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/state/actions/online_copy_link.dart';
import 'package:hilody/src/online/state/actions/online_favorite_locators_provider.dart';
import 'package:hilody/src/online/state/actions/online_library_state.dart';
import 'package:hilody/src/online/state/online_browse_providers.dart';
import 'package:hilody/src/online/state/online_data_providers.dart';
import 'package:hilody/src/platform/state/link_opener_provider.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../library/ui/info/song_info_online_support.dart'
    show FakeLinkOpener;
import '../../../support/fake_favorites.dart';
import '../../../library/ui/menus/menu_fakes.dart' show FakeFileManager;
import '../../../support/fake_playback_commands.dart';
import '../../../support/memory_settings_store.dart';
import '../../state/browse/browse_test_support.dart' show testScripts;
import '../../state/detail/detail_support.dart' show FakeDetailBrowse;
import '../online_ui_support.dart' show audius, sourceId;

/// Gives every card a stable track id and keeps what it was asked to write.
class CountingWriter implements OnlineTrackWriter {
  final written = <List<String>>[];
  final addedToLibrary = <List<String>>[];
  final savedItems =
      <
        ({
          String installId,
          String kind,
          String remoteId,
          SavedItemSnapshot snapshot,
          List<String> ids,
          bool complete,
          bool capped,
        })
      >[];
  final _idsByLocator = <String, TrackId>{};
  final _locatorsById = <TrackId, String>{};
  Completer<void>? gate;
  Object? failure;
  int? addResultAdded;
  int? saveItemAdded;
  int? saveItemAlready;

  /// Puts a written track into Favorites; true when that also put it into the
  /// library.
  Future<bool> Function(TrackId id)? onFavorite;

  TrackId idOf(String locator) => _idsByLocator.putIfAbsent(locator, () {
    final id = TrackId(100 + _idsByLocator.length);
    _locatorsById[id] = locator;
    return id;
  });

  String? locatorOf(TrackId id) => _locatorsById[id];

  @override
  Future<List<TrackId>> upsertCards(
    String installId,
    List<OnlineCard> cards,
  ) async {
    written.add([for (final c in cards) c.id]);
    await gate?.future;
    if (failure != null) throw failure!;
    return [for (final c in cards) idOf(c.id)];
  }

  @override
  Future<bool> favorite(String installId, OnlineCard card) async =>
      onFavorite!((await upsertCards(installId, [card])).single);

  @override
  Future<RemoteAdd> addToLibrary(
    String installId,
    List<OnlineCard> cards,
  ) async {
    addedToLibrary.add([for (final c in cards) c.id]);
    await gate?.future;
    if (failure != null) throw failure!;
    final added = addResultAdded ?? cards.length;
    return (added: added, already: cards.length - added, notRemote: 0);
  }

  @override
  Future<SavedItemSave> saveItem(
    String installId, {
    required String kind,
    required String remoteId,
    required SavedItemSnapshot snapshot,
    required List<OnlineCard> cards,
    required bool complete,
    required bool capped,
  }) async {
    savedItems.add((
      installId: installId,
      kind: kind,
      remoteId: remoteId,
      snapshot: snapshot,
      ids: [for (final c in cards) c.id],
      complete: complete,
      capped: capped,
    ));
    await gate?.future;
    if (failure != null) throw failure!;
    final added = saveItemAdded ?? cards.length;
    final already = saveItemAlready ?? (cards.length - added);
    return (added: added, already: already, capped: capped);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// In-memory [SavedItems] stub for online menu tests.
class FakeSavedItems implements SavedItems {
  final saved = <(String kind, String remoteId)>{};
  final unsaved = <SavedRef>[];
  final undone = <Unsave>[];
  final committed = <Unsave>[];
  UnsaveImpact impactResult = (leaving: 0, total: 0);
  bool unsaveReturnsNull = false;
  Object? readFailure;
  Object? unsaveFailure;
  Object? undoFailure;

  @override
  Future<Set<String>> savedRemoteIds(
    String sourceUid,
    String kind,
    Iterable<String> remoteIds,
  ) async {
    if (readFailure != null) throw readFailure!;
    return {
      for (final id in remoteIds)
        if (saved.contains((kind, id))) id,
    };
  }

  @override
  Stream<bool> watchSaved(SavedRef ref) =>
      Stream.value(saved.contains((ref.kind, ref.remoteId)));

  @override
  Future<UnsaveImpact> unsaveImpact(SavedRef ref) async {
    if (unsaveFailure != null) throw unsaveFailure!;
    return impactResult;
  }

  @override
  Future<Unsave?> unsave(SavedRef ref, int now) async {
    if (unsaveFailure != null) throw unsaveFailure!;
    unsaved.add(ref);
    if (unsaveReturnsNull) return null;
    saved.remove((ref.kind, ref.remoteId));
    return Unsave(
      itemId: unsaved.length,
      kind: ref.kind,
      deletedAt: now,
      actionId: 'act-${unsaved.length}',
      oldAddedAt: impactResult.leaving > 0
          ? {for (var i = 1; i <= impactResult.leaving; i++) TrackId(i): 1000}
          : const {},
    );
  }

  @override
  Future<void> undoUnsave(Unsave receipt, int now) async {
    if (undoFailure != null) throw undoFailure!;
    undone.add(receipt);
  }

  @override
  Future<void> commitUnsave(Unsave receipt) async {
    committed.add(receipt);
  }
}

/// Stub for [OnlineLibraryLocators]: returns matching ids from [inLibrary],
/// waits on [gate] or throws [failure].
class FakeLibraryLocators implements OnlineLibraryLocators {
  Set<String> inLibrary = {};
  Completer<Set<String>>? gate;
  Object? failure;

  @override
  Future<Set<String>> read(String sourceUid, Iterable<String> locators) async {
    final waiting = gate;
    if (waiting != null) return waiting.future;
    if (failure != null) throw failure!;
    return {
      for (final locator in locators)
        if (inLibrary.contains(locator)) locator,
    };
  }
}

/// In-memory [LibraryMembership] backed by [MenuRig]'s library/favourite sets.
class FakeMenuMembership implements LibraryMembership {
  FakeMenuMembership(this._rig);

  final MenuRig _rig;
  final removed = <Set<TrackId>>[];
  final undone = <RemoteRemoval>[];
  final committed = <RemoteRemoval>[];
  final added = <List<TrackId>>[];
  Object? failure;

  /// How many of the songs an add finds in the library already.
  var already = 0;

  @override
  Future<RemoteAdd> addRemote(Iterable<TrackId> ids, int now) async {
    added.add(ids.toList());
    return (
      added: ids.toSet().length - already,
      already: already,
      notRemote: 0,
    );
  }

  @override
  Future<MembershipImpact> impactOf(Iterable<TrackId> ids) async {
    if (failure != null) throw failure!;
    final idSet = ids.toSet();
    final inLib = <TrackId>{};
    final favs = <TrackId>{};
    for (final id in idSet) {
      final locator = _rig.writer.locatorOf(id);
      if (locator != null && _rig.libraryLocators.inLibrary.contains(locator)) {
        inLib.add(id);
      }
      if (locator != null && _rig._favorites.contains(locator)) {
        favs.add(id);
      }
    }
    return MembershipImpact(
      localIds: const {},
      remoteIds: idSet,
      remoteInLibrary: inLib,
      favoriteRemote: favs,
      playlistsByTrack: const {},
    );
  }

  @override
  Future<Set<TrackId>> inLibraryOf(Iterable<TrackId> ids) async => {
    for (final id in ids)
      if (_rig.libraryLocators.inLibrary.contains(_rig.writer.locatorOf(id)))
        id,
  };

  @override
  Future<ConfirmedRemoval<RemoteRemoval>> removeRemoteConfirmed(
    Iterable<TrackId> ids,
    int now, {
    required MembershipImpact confirmed,
  }) async {
    if (failure != null) throw failure!;
    final targets = ids.toSet();
    removed.add(targets);
    final nextLib = Set<String>.of(_rig.libraryLocators.inLibrary);
    final nextFav = Set<String>.of(_rig._favorites);
    for (final id in targets) {
      final locator = _rig.writer.locatorOf(id);
      if (locator != null) {
        nextLib.remove(locator);
        nextFav.remove(locator);
      }
    }
    _rig.libraryLocators.inLibrary = nextLib;
    _rig.setFavorites(nextFav);
    return RemovalApplied(
      RemoteRemoval({for (final id in targets) id: 1000}, const []),
    );
  }

  @override
  Future<void> undoRemoteRemoval(RemoteRemoval receipt, int now) async {
    undone.add(receipt);
    final nextLib = Set<String>.of(_rig.libraryLocators.inLibrary);
    for (final id in receipt.oldAddedAt.keys) {
      final locator = _rig.writer.locatorOf(id);
      if (locator != null) nextLib.add(locator);
    }
    _rig.libraryLocators.inLibrary = nextLib;
  }

  @override
  Future<void> commitRemoteRemoval(RemoteRemoval receipt) async {
    committed.add(receipt);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The providers an online row or card reads, answered by fakes that count
/// what is written.
class MenuRig {
  MenuRig({
    this.capabilities = const OnlineCapabilities(album: true, artist: true),
    this.copyable = true,
    this.customWriter,
    this.customSavedItems,
    this.favoritesStream,
    this.pluginRowOverride,
  }) {
    membership = FakeMenuMembership(this);
    writer.onFavorite = (id) async {
      await favorites.setFavorite([id], true);
      return !libraryLocators.inLibrary.contains(writer.locatorOf(id));
    };
  }

  /// Replaces [writer] as the track writer when a test needs to wait or fail.
  final OnlineTrackWriter? customWriter;

  /// Replaces [savedItems] when a test uses a real [SavedItemStore].
  final SavedItems? customSavedItems;

  /// Replaces the default favourites stream (for loading / error tests).
  final Stream<Set<String>>? favoritesStream;

  /// Replaces the default `installedPluginProvider(sourceId)` override.
  final Override? pluginRowOverride;

  OnlineCapabilities capabilities;
  bool copyable;

  /// Holds the link check until completed, to keep the menu from opening.
  Completer<bool>? copyableGate;
  final writer = CountingWriter();
  final libraryLocators = FakeLibraryLocators();
  final savedItems = FakeSavedItems();
  late final FakeMenuMembership membership;
  final favorites = FakeFavorites(set: true);
  final commands = FakePlaybackCommands();
  final client = FakeDetailBrowse();
  final clipboard = <String>[];

  /// What the open-on-source row handed to the system.
  final opener = FakeLinkOpener();

  Set<String> _favorites = {};
  final _more = StreamController<Set<String>>.broadcast();

  /// The favourite ids the source's stream says.
  void setFavorites(Set<String> ids) {
    _favorites = ids;
    _more.add(ids);
  }

  /// The track ids the library lookup says are in the library.
  void setInLibrary(Set<String> ids) {
    libraryLocators.inLibrary = ids;
  }

  Stream<Set<String>> _stream() async* {
    yield _favorites;
    yield* _more.stream;
  }

  List<Override> get overrides => [
    pluginRowOverride ??
        installedPluginProvider(sourceId)
            .overrideWithValue(AsyncData(audius())),
    onlineCapabilitiesProvider(sourceId).overrideWithValue(capabilities),
    onlineFavoriteLocatorsProvider(sourceId)
        .overrideWith((ref) => favoritesStream ?? _stream()),
    onlineLibraryLocatorsProvider.overrideWithValue(libraryLocators),
    savedItemsProvider.overrideWithValue(customSavedItems ?? savedItems),
    libraryMembershipProvider.overrideWithValue(membership),
    onlineTrackWriterProvider.overrideWithValue(customWriter ?? writer),
    favoritesControllerProvider.overrideWithValue(favorites),
    copyableLinkProvider.overrideWith(
      (ref, key) => copyableGate?.future ?? Future.value(copyable),
    ),
    linkOpenerProvider.overrideWithValue(opener),
    playbackCommandsProvider.overrideWithValue(commands),
    nowPlayingProvider.overrideWith((ref) => const Stream.empty()),
    onlineBrowseClientProvider.overrideWithValue(client),
    // A test can change the scripts through `testScripts` (lock, removal).
    onlineSourceScriptsProvider(sourceId)
        .overrideWith((ref) => ref.watch(testScripts)),
  ];

  /// Pumps [host] as the home page of a router that also knows the album and
  /// artist pages (stubs that print their id).
  Future<GoRouter> pump(
    WidgetTester tester,
    Widget host, {
    double width = 412,
    double textScale = 1.0,
    List<Override> extra = const [],
    List<RouteBase> routes = const [],
  }) async {
    tester.view.physicalSize = Size(width, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(_more.close);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            clipboard.add((call.arguments as Map)['text'] as String);
          }
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final router = GoRouter(
      routes: [
        ...routes,
        GoRoute(
          path: '/',
          builder: (_, _) => Scaffold(body: host),
          routes: [
            GoRoute(
              path: 'online/source/:installId/artist/:id',
              builder: (_, s) => Text('artist page ${s.pathParameters['id']}'),
            ),
            GoRoute(
              path: 'online/source/:installId/album/:id',
              builder: (_, s) => Text('album page ${s.pathParameters['id']}'),
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [...overrides, ...extra],
        child: MaterialApp.router(
          theme: buildHilodyTheme(brightness: Brightness.light),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return router;
  }
}

/// Lets an opened menu finish loading and animate in.
Future<void> settleMenu(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pumpAndSettle();
}

/// Focuses the card that shows [title] and presses Alt+Enter.
Future<void> pressAltEnterOn(WidgetTester tester, String title) async {
  Focus.of(tester.element(find.text(title))).requestFocus();
  await tester.pump();
  await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
  await tester.sendKeyEvent(LogicalKeyboardKey.enter);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
  // The info page never settles while it loads: pump by time.
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// What Thông tin bài reads, when the row loader answers [title].
List<Override> songInfoOverrides(String title) => [
  trackRowLoaderProvider.overrideWithValue(
    (ids) async => [
      TrackInfo(
        id: ids.first,
        title: title,
        status: TrackAvailability.remote,
        relPath: title,
      ),
    ],
  ),
  songDetailsProvider.overrideWith(
    (ref, id) => Stream<SongDetails?>.value(null),
  ),
  favoriteTrackIdsProvider.overrideWith(
    (ref) => const Stream<Set<TrackId>>.empty(),
  ),
  settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
  extensionRegistryProvider.overrideWithValue(ExtensionRegistry()),
  fileManagerProvider.overrideWithValue(FakeFileManager()),
];
