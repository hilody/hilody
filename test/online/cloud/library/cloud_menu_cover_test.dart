import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:hilody/src/library/data/cloud/browse/browse_track_writer.dart';
import 'package:hilody/src/library/domain/info/song_details.dart';
import 'package:hilody/src/library/state/browse/song_list_providers.dart';
import 'package:hilody/src/library/state/cloud/browse/browse_track_writer_provider.dart';
import 'package:hilody/src/library/state/favorites_providers.dart';
import 'package:hilody/src/library/state/info/song_details_providers.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody/src/platform/state/file_manager_provider.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/extension/domain/cloud_source_block.dart';
import 'package:hilody/src/extension/domain/license.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart';
import 'package:hilody/src/media/domain/cloud_account_states.dart';
import 'package:hilody/src/playback/ui/track_block.dart';
import 'package:hilody/src/library/state/cloud/browse/cloud_browse_providers.dart';
import 'package:hilody/src/library/ui/menus/menu_page_presenter.dart';
import 'package:hilody/src/online/data/lookup/online_library_locators.dart';
import 'package:hilody/src/online/state/actions/online_library_state.dart';
import 'package:hilody/src/online/ui/cloud/cloud_kinds.dart';
import 'package:hilody/src/online/ui/cloud/library/cloud_cover.dart';
import 'package:hilody/src/online/ui/cloud/library/cloud_menus.dart';
import 'package:hilody/src/online/ui/cloud/library/cloud_play.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../database/support/test_db.dart';
import '../../../support/cloud_kinds.dart';
import '../../../support/fake_cloud_source.dart';
import '../../../support/memory_settings_store.dart';
import '../../../library/ui/menus/menu_fakes.dart' show FakeFileManager;

class _GatedLocators implements OnlineLibraryLocators {
  _GatedLocators(this.gate);

  final Future<void> gate;

  @override
  Future<Set<String>> read(String sourceUid, Iterable<String> locators) async {
    await gate;
    return const {};
  }
}

class _License implements LicenseService {
  var status = LicenseStatus.locked;
  final controller = StreamController<void>.broadcast(sync: true);

  @override
  LicenseStatus statusOf(ProFeature feature) => status;

  @override
  Stream<void> get changes => controller.stream;

  void set(LicenseStatus value) {
    status = value;
    controller.add(null);
  }
}

const _moon = CloudSongItem(
  accountUid: 'sub-1',
  locator: 's-1',
  relPath: '',
  serverTags: CloudSongTags(title: 'Moon', artists: ['Fixture']),
);

final _en = lookupAppLocalizations(const Locale('en'));

/// Opens the menu of [_moon] over [favorites]; the library check waits for
/// [library].
Future<void> _openMoonMenu(
  WidgetTester tester,
  Stream<Set<String>> favorites, {
  Future<void>? library,
  CloudKind? kind,
  ExtensionRegistry? registry,
  CloudSongItem song = _moon,
  List<Override> more = const [],
}) async {
  final db = openTestDb();
  addTearDown(db.close);
  late BuildContext hostContext;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        extensionRegistryProvider.overrideWithValue(
          registry ?? testCloudRegistry,
        ),
        appDatabaseProvider.overrideWithValue(db),
        localLibraryCoverKeyLookupProvider.overrideWithValue(
          (_, {cancel}) async => null,
        ),
        cloudBrowseCoverProvider.overrideWith((ref, request) async => null),
        cloudFavoriteLocatorsProvider('sub-1').overrideWith((_) => favorites),
        onlineLibraryLocatorsProvider.overrideWithValue(
          _GatedLocators(library ?? Future.value()),
        ),
        ...more,
      ],
      child: MaterialApp(
        theme: buildHilodyTheme(brightness: Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Consumer(
            builder: (context, ref, _) {
              // Keeps the provider alive, as the row's heart does.
              ref.watch(cloudFavoriteLocatorsProvider('sub-1'));
              hostContext = context;
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    ),
  );
  unawaited(
    openCloudSongMenu(
      hostContext,
      kind: kind ?? subsonicKind,
      accountUid: 'sub-1',
      accountName: 'Navidrome',
      song: song,
    ),
  );
  await tester.pump();
}

/// Gives every song the same row.
class _Writer implements BrowseTrackWriter {
  @override
  Future<List<TrackId>> ensureTrack(
    String uid,
    List<CloudSongItem> songs, {
    int? priorityIndex,
  }) async => [TrackId(7)];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('the header of a cloud song opens its info over the menu; Back '
      'returns to the menu', (tester) async {
    await _openMoonMenu(
      tester,
      Stream.value(const <String>{}),
      more: [
        browseTrackWriterProvider.overrideWithValue(_Writer()),
        trackRowLoaderProvider.overrideWithValue(
          (ids) async => [
            TrackInfo(
              id: ids.single,
              title: 'Moon',
              status: TrackAvailability.remote,
              relPath: 's-1',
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
        fileManagerProvider.overrideWithValue(FakeFileManager()),
      ],
    );
    await tester.pumpAndSettle();
    // The info page, by the message its "not found" details draw.
    final info = find.text(_en.libraryNotFoundMessage);

    await tester.tap(find.text('Moon'));
    await tester.pumpAndSettle();
    expect(info, findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(info, findsNothing);
    expect(find.byType(KMenuActionBar), findsOneWidget);
  });

  testWidgets('a cloud song copies title, artist and album only, and goes to '
      'its album and artist', (tester) async {
    await _openMoonMenu(
      tester,
      Stream.value(const <String>{}),
      song: const CloudSongItem(
        accountUid: 'sub-1',
        locator: 's-1',
        relPath: 'Moon.flac',
        serverTags: CloudSongTags(
          title: 'Moon',
          artists: ['Fixture'],
          album: 'Tides',
          albumId: 'al-1',
          artistId: 'ar-1',
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text(_en.libraryMenuGoTo));
    await tester.pumpAndSettle();
    expect(find.text('Tides'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await tester.tap(find.text(_en.libraryMenuCopy));
    await tester.pumpAndSettle();
    expect(find.text('Tides'), findsOneWidget);
    expect(find.textContaining('–'), findsNothing);
    expect(find.textContaining('Moon.flac'), findsNothing);
  });

  testWidgets('the song menu says that its source is blocked', (tester) async {
    final db = openTestDb();
    addTearDown(db.close);
    final license = _License();
    addTearDown(license.controller.close);
    final registry = ExtensionRegistry()
      ..addCloudSource(
        fakeCloudEntry(
          FakeCloudServer(),
          requiredFeature: const ProFeature('pro'),
        ),
      );
    final container = ProviderContainer.test(
      overrides: [
        extensionRegistryProvider.overrideWithValue(registry),
        licenseServiceProvider.overrideWithValue(license),
        cloudStatusProvider.overrideWith(
          (ref, uid) =>
              Stream.value(const CloudSyncStatus(SyncPhase.needsLogin)),
        ),
        appDatabaseProvider.overrideWithValue(db),
        localLibraryCoverKeyLookupProvider.overrideWithValue(
          (_, {cancel}) async => null,
        ),
        cloudBrowseCoverProvider.overrideWith((ref, request) async => null),
        cloudFavoriteLocatorsProvider('sub-1')
            .overrideWith((_) => Stream.value(const <String>{})),
        onlineLibraryLocatorsProvider.overrideWithValue(
          _GatedLocators(Future.value()),
        ),
      ],
    );
    late BuildContext hostContext;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildHilodyTheme(brightness: Brightness.light),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) {
                hostContext = context;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      ),
    );
    String line(CloudAvailability availability, CloudSourceBlock? block) =>
        cloudTrackBlock(_en, (
          uid: 'sub-1',
          kind: 'fake-cloud',
          name: 'Navidrome',
          availability: availability,
          block: block,
          refreshesSongs: true,
        ))!.line;
    final locked = line(CloudAvailability.unusable, CloudSourceBlock.locked);
    final signIn = line(CloudAvailability.needsLogin, null);
    Future<void> open() async {
      unawaited(
        openCloudSongMenu(
          hostContext,
          kind: cloudKindOf(registry, 'fake-cloud')!,
          accountUid: 'sub-1',
          accountName: 'Navidrome',
          song: _moon,
        ),
      );
      await tester.pumpAndSettle();
    }

    await open();
    expect(find.text(locked), findsOneWidget);
    expect(find.text(signIn), findsNothing);

    Navigator.of(hostContext).pop();
    await tester.pumpAndSettle();
    license.set(LicenseStatus.granted);
    await tester.pump();
    await open();
    expect(find.byType(KMenuActionBar), findsOneWidget);
    expect(find.text(locked), findsNothing);
  });

  testWidgets('a source that does not scan offers to add the song', (
    tester,
  ) async {
    final registry = ExtensionRegistry()
      ..addCloudSource(fakeCloudEntry(FakeCloudServer()));
    await _openMoonMenu(
      tester,
      Stream.value(const <String>{}),
      registry: registry,
      kind: cloudKindOf(registry, 'fake-cloud'),
    );
    await tester.pumpAndSettle();
    expect(find.text(_en.libraryMenuAddToLibrary), findsOneWidget);
  });

  testWidgets('a scanned source offers no add to library', (tester) async {
    await _openMoonMenu(
      tester,
      Stream.value(const <String>{}),
      kind: webdavKind,
    );
    await tester.pumpAndSettle();
    expect(find.byType(KMenuActionBar), findsOneWidget);
    expect(find.text(_en.libraryMenuAddToLibrary), findsNothing);
  });

  testWidgets('an unreadable favourite state dims the heart of the menu', (
    tester,
  ) async {
    final favorites = StreamController<Set<String>>();
    addTearDown(favorites.close);
    await _openMoonMenu(tester, favorites.stream);
    await tester.pump(menuLoadLimit);
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<KMenuActionBar>(find.byType(KMenuActionBar))
          .actions
          .firstWhere((a) => a.label == _en.libraryMenuBarFavorite)
          .disabledReason,
      _en.libraryMenuBarStatusUnknown,
    );
    await tester.tap(find.text(_en.libraryMenuBarFavorite));
    await tester.pumpAndSettle();
    expect(find.byType(KMenuActionBar), findsOneWidget);
  });

  testWidgets('the cloud song menu waits for the favourite state', (
    tester,
  ) async {
    final favorites = StreamController<Set<String>>();
    addTearDown(favorites.close);
    await _openMoonMenu(tester, favorites.stream);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(KMenuActionBar), findsNothing);

    favorites.add({'s-1'});
    await tester.pumpAndSettle();
    expect(find.text(_en.libraryMenuBarFavorited), findsOneWidget);
  });

  testWidgets('a change while the cloud menu is still loading shows', (
    tester,
  ) async {
    final favorites = StreamController<Set<String>>();
    addTearDown(favorites.close);
    final library = Completer<void>();
    await _openMoonMenu(tester, favorites.stream, library: library.future);
    favorites.add(const {});
    await tester.pump();
    await tester.pump();
    favorites.add({'s-1'});
    await tester.pump();
    expect(find.byType(KMenuActionBar), findsNothing);

    library.complete();
    await tester.pumpAndSettle();
    expect(find.text(_en.libraryMenuBarFavorited), findsOneWidget);
  });

  testWidgets(
    'openCloudSongMenu and openCloudCardMenu render CloudCover when local coverKey is absent',
    (tester) async {
      final db = openTestDb();
      addTearDown(db.close);
      late BuildContext hostContext;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            extensionRegistryProvider.overrideWithValue(testCloudRegistry),
            appDatabaseProvider.overrideWithValue(db),
            localLibraryCoverKeyLookupProvider.overrideWithValue(
              (_, {cancel}) async => null,
            ),
            cloudBrowseCoverProvider.overrideWith((ref, request) async => null),
            cloudFavoriteLocatorsProvider('sub-1')
                .overrideWith((_) => Stream.value(const <String>{})),
          ],
          child: MaterialApp(
            theme: buildHilodyTheme(brightness: Brightness.light),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Builder(
                builder: (context) {
                  hostContext = context;
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        ),
      );

      const song = CloudSongItem(
        accountUid: 'sub-1',
        locator: 's-1',
        relPath: '',
        serverTags: CloudSongTags(
          title: 'Moon',
          artists: ['Fixture'],
          album: 'Moon',
          coverRef: 'al-cover-1',
        ),
      );

      final songFuture = openCloudSongMenu(
        hostContext,
        kind: subsonicKind,
        accountUid: 'sub-1',
        accountName: 'Navidrome',
        song: song,
      );
      await tester.pumpAndSettle();

      final songCover = tester.widget<CloudCover>(find.byType(CloudCover));
      expect(songCover.accountUid, 'sub-1');
      expect(songCover.coverRef, 'al-cover-1');

      Navigator.of(hostContext).pop();
      await tester.pumpAndSettle();
      await songFuture;

      final cardFuture = openCloudCardMenu(
        hostContext,
        kind: subsonicKind,
        accountUid: 'sub-1',
        accountName: 'Navidrome',
        id: 'al-1',
        title: 'Gapless Test',
        subtitle: 'Fixture',
        coverRef: 'al-cover-2',
        isPlaylist: false,
      );
      await tester.pumpAndSettle();

      final cardCover = tester.widget<CloudCover>(find.byType(CloudCover));
      expect(cardCover.accountUid, 'sub-1');
      expect(cardCover.coverRef, 'al-cover-2');

      Navigator.of(hostContext).pop();
      await tester.pumpAndSettle();
      await cardFuture;
    },
  );

  testWidgets(
    'M2: widening past 1200 dp during cloud song menu reverse keeps live favorite valid and disposes after exit',
    (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);

      final db = openTestDb();
      addTearDown(db.close);
      late BuildContext hostContext;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            extensionRegistryProvider.overrideWithValue(testCloudRegistry),
            appDatabaseProvider.overrideWithValue(db),
            localLibraryCoverKeyLookupProvider.overrideWithValue(
              (_, {cancel}) async => null,
            ),
            cloudBrowseCoverProvider.overrideWith((ref, request) async => null),
            cloudFavoriteLocatorsProvider('sub-1')
                .overrideWith((_) => Stream.value(const <String>{})),
          ],
          child: MaterialApp(
            theme: buildHilodyTheme(brightness: Brightness.light),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Builder(
                builder: (context) {
                  hostContext = context;
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        ),
      );

      const song = CloudSongItem(
        accountUid: 'sub-1',
        locator: 's-1',
        relPath: '',
        serverTags: CloudSongTags(title: 'Moon', artists: ['Fixture']),
      );

      final songFuture = openCloudSongMenu(
        hostContext,
        kind: subsonicKind,
        accountUid: 'sub-1',
        accountName: 'Navidrome',
        song: song,
      );
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);

      final liveFav =
          tester
                  .widget<ValueListenableBuilder<bool>>(
                    find.descendant(
                      of: find.byType(KMenuActionBar),
                      matching: find.byType(ValueListenableBuilder<bool>),
                    ),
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

      await songFuture;
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.byType(Dialog), findsNothing);
      expect(() => liveFav.addListener(() {}), throwsFlutterError);
    },
  );
}
