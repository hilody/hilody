import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/database/remote_library_folders.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/library/data/cloud/cloud_account_repository.dart';
import 'package:hilody/src/library/data/cloud/cloud_connections.dart';
import 'package:hilody/src/library/domain/cloud/library_folder_cover.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart';
import 'package:hilody/src/library/state/scan/album_grouping_settings.dart';
import 'package:hilody/src/online/ui/cloud/accounts/library_section.dart';
import 'package:hilody/src/online/ui/cloud/cloud_folder_picker_page.dart';
import 'package:hilody/src/online/ui/cloud/cloud_kinds.dart';
import 'package:hilody/src/online/ui/cloud/folder/folder_cloud_menu.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_source_api/net.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../database/support/test_db.dart';
import '../../../library/cloud/fixture.dart';
import '../../../support/cloud_kinds.dart';
import '../../../library/ui/menus/menu_pump.dart';
import '../../../support/memory_settings_store.dart';

class _Chats extends Fixture {
  @override
  Future<Result<CloudFolderPage, SourceError>> browseFolders(
    String? folderId, {
    String? pageToken,
    required CancelToken cancel,
  }) async => Ok(
    CloudFolderPage(
      // A chat named like the folder the picker opens by itself.
      folders: folderId == null
          ? const [CloudFolder(id: '100', name: 'Music')]
          : const [],
    ),
  );
}

void main() {
  testWidgets('the picker adds a chat by its name and the section keeps it', (
    tester,
  ) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(420, 1000);
    addTearDown(tester.view.reset);
    final f = _Chats();
    addTearDown(f.db.close);
    final registry = thirdCloudRegistry(scans: true, songsDirectly: true);
    final http = SourceHttpClient();
    addTearDown(http.close);
    final repo = CloudAccountRepository(
      f.db,
      CloudConnections(
        http: http,
        sourceOf: (kind) => registry.cloudSource(kind)?.source,
        blockOf: (_) => null,
      ),
      f,
      f,
    );
    final source = await addSource(
      f.db,
      kind: 'fake-cloud',
      uid: 'c',
      name: 'Account',
    );
    await addMount(f.db, source, root: '');
    final kind = cloudKindOf(registry, 'fake-cloud')!;

    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, _) => Scaffold(
            body: Consumer(
              builder: (context, ref, _) {
                final account = ref
                    .watch(cloudAccountsProvider)
                    .value
                    ?.firstOrNull;
                return account == null
                    ? const SizedBox()
                    : CloudLibrarySection(
                        account: account,
                        kind: kind,
                        status: const CloudSyncStatus(SyncPhase.idle),
                        busy: false,
                        setupPath: '/pick',
                      );
              },
            ),
          ),
        ),
        GoRoute(
          path: '/pick',
          builder: (_, _) =>
              const Scaffold(body: CloudFolderPickerPage(uid: 'c')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          extensionRegistryProvider.overrideWithValue(registry),
          appDatabaseProvider.overrideWithValue(f.db),
          cloudAccountRepositoryProvider.overrideWithValue(repo),
          cloudStorageProvider.overrideWith((_, _) => f),
          settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
          cloudSongCountProvider.overrideWith((_, _) => Stream.value(0)),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          theme: buildHilodyTheme(brightness: Brightness.light),
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await tester.pumpAndSettle();
    // Albums group the songs of one chat as one folder.
    expect(
      ProviderScope.containerOf(tester.element(find.byType(Scaffold)))
          .read(currentAlbumGroupingProvider)
          .songsDirectlyKinds,
      {'fake-cloud'},
    );
    final l = await AppLocalizations.delegate.load(const Locale('en'));

    router.push('/pick');
    await tester.pumpAndSettle();
    // Still at the top, where the whole account cannot be taken.
    expect(
      tester
          .widget<ButtonStyleButton>(
            find.ancestor(
              of: find.text(l.cloudUse),
              matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
            ),
          )
          .onPressed,
      isNull,
    );
    await tester.tap(find.text('Music'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.cloudUse));
    await tester.pumpAndSettle();
    final folder = (await liveRemoteLibraryFolders(f.db, source)).single;
    expect((folder.folderKey, folder.displayPath), ('100', 'Music'));

    await repo.addLibraryFolder('c', '100', displayPath: 'AC/DC');
    await tester.pumpAndSettle();
    expect(find.text('AC/DC'), findsOneWidget);
    expect(find.text('Account › AC/DC'), findsOneWidget);

    // The folder's ⋮ menu passes the name it shows, too.
    unawaited(
      openCloudFolderMenu(
        tester.element(find.byType(CloudLibrarySection)),
        kind: kind,
        accountUid: 'c',
        accountName: 'Account',
        folder: const CloudFolder(id: '200', name: 'Podcasts'),
        cover: NoCover(),
        trail: const [],
      ),
    );
    await pumpMenu(tester);
    await tester.tap(find.text(l.cloudFolderMenuAdd));
    await pumpMenu(tester);
    expect(
      (await liveRemoteLibraryFolders(f.db, source)).map((f) => f.displayPath),
      ['AC/DC', 'Podcasts'],
    );
  });
}
