import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/library/domain/cloud/browse/browse_result.dart';
import 'package:hilody/src/library/domain/cloud/cloud_account_prefs.dart';
import 'package:hilody/src/library/state/cloud/browse/cloud_browse_services.dart';
import 'package:hilody/src/library/state/cloud/browse/cloud_search_controller.dart';
import 'package:hilody/src/library/state/cloud/browse/folder_session_entries.dart';
import 'package:hilody/src/library/state/cloud/browse/viewed_cloud_account.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_prefs_provider.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart'
    show CloudAccountView;
import 'package:hilody/src/library/state/cloud/cloud_accounts_providers.dart';
import 'package:hilody/src/online/state/cloud/cloud_account_search.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_source_api/testing.dart';

import '../../../database/support/test_db.dart';
import '../../../support/cloud_account_search_support.dart';
import '../../../support/cloud_kinds.dart';
import '../../../support/cloud_lock.dart';

class _Prefs extends CloudAccountPrefsNotifier {
  @override
  CloudAccountPrefs build() => const CloudAccountPrefs(view: {'subsonic': 'a'});
}

CloudAccountSearchKey _key(
  String uid, [
  String kind = 'subsonic',
  String query = 'quen',
]) => (kind: kind, uid: uid, query: query);

List<String> _songs(CloudSearchState state) => switch (state) {
  CloudSearchLibraryResults(:final result) => [
    for (final song in result.songs.items) song.locator,
  ],
  CloudSearchFolderResults(:final files) => [
    for (final file in files) file.item.locator,
  ],
  _ => fail('no results: $state'),
};

void main() {
  late AppDatabase db;

  setUp(() => db = openTestDb());
  tearDown(() => db.close());

  ProviderContainer containerOf({
    required Map<String, Object?> adapters,
    List<CloudAccountView>? accounts,
    Stream<List<CloudAccountView>>? stream,
    Set<String>? needsLogin,
    List<String>? reported,
    ValueNotifier<bool>? locked,
    bool third = false,
  }) {
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        cloudAccountPrefsProvider.overrideWith(_Prefs.new),
        ...cloudSearchOverrides(
          accounts: () =>
              stream ??
              Stream.value(
                accounts ??
                    [for (final uid in adapters.keys) cloudAccount(uid)],
              ),
          adapter: (uid) => adapters[uid],
          needsLogin: needsLogin,
          reportedAuthFailed: reported,
          registry: third ? thirdCloudRegistry(scans: true) : null,
        ),
        if (locked != null) cloudLockOverride(locked),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  Future<ProviderSubscription<CloudSearchState>> search(
    ProviderContainer container,
    CloudAccountSearchKey key,
  ) async {
    container.listen(cloudAccountsProvider, (_, _) {});
    await pumpEventQueue();
    final sub = container.listen(cloudAccountSearchProvider(key), (_, _) {});
    await pumpEventQueue();
    return sub;
  }

  test('two accounts of one kind answer each for itself, and the viewed one '
      'stays', () async {
    final asked = <String>[];
    FakeCloudBrowse browse(String uid) => FakeCloudBrowse(
      onLibrarySearch: (query, _, _) async {
        asked.add('$uid:$query');
        return libraryAnswer(uid, ['$uid-1']);
      },
    );
    final container = containerOf(
      adapters: {'a': browse('a'), 'b': browse('b')},
    );
    container.listen(viewedCloudAccountUidProvider('subsonic'), (_, _) {});
    final b = await search(container, _key('b'));
    final a = await search(container, _key('a'));

    expect(_songs(a.read()), ['a-1']);
    expect(_songs(b.read()), ['b-1']);
    expect(asked, ['b:quen', 'a:quen']);
    expect(container.read(viewedCloudAccountUidProvider('subsonic')), 'a');
    expect(container.read(cloudAccountPrefsProvider).view, {'subsonic': 'a'});
  });

  test('the next page is of songs, from the same account', () async {
    final container = containerOf(
      adapters: {
        'a': FakeCloudBrowse(
          onLibrarySearch: (_, token, _) async => token == null
              ? libraryAnswer('a', ['1'], next: 'n')
              : libraryAnswer('a', ['2']),
        ),
      },
    );
    final sub = await search(container, _key('a'));
    await container
        .read(cloudAccountSearchProvider(_key('a')).notifier)
        .loadMore();
    expect(_songs(sub.read()), ['1', '2']);
  });

  for (final (kind, third) in [('webdav', false), ('fake-cloud', true)]) {
    test('a $kind source of folders that cannot search its server is searched '
        'on the device and asked nothing', () async {
      var calls = 0;
      Future<Result<FolderBrowsePage, SourceError>> count() async {
        calls++;
        return const Ok(FolderBrowsePage(folders: [], files: []));
      }

      final sourceId = await addSource(db, kind: kind, uid: 'f', name: 'F');
      await addMount(db, sourceId, root: 'https://f.example/music');
      await db
          .into(db.tracks)
          .insert(
            TracksCompanion.insert(
              uid: 'quen',
              sourceId: sourceId,
              locator: 'Pop/Quen.mp3',
              relPath: 'Pop/Quen.mp3',
              title: 'Quen',
              titleSearch: const Value('quen'),
              addedAt: 1,
              updatedAt: 1,
            ),
          );
      final container = containerOf(
        third: third,
        accounts: [cloudAccount('f', kind)],
        adapters: {
          'f': FakeCloudBrowse(
            onLevel: (_, _, _) => count(),
            onFolderSearch: (_, _, _) => count(),
            onLibrarySearch: (_, _, _) async {
              calls++;
              return libraryAnswer('f', []);
            },
          ),
        },
      );
      container
          .read(folderSessionEntriesProvider)
          .appendPage(
            'f',
            null,
            const FolderBrowseLevel(
              folders: [],
              files: [
                BrowsedFile(
                  item: CloudSongItem(
                    accountUid: 'f',
                    locator: 'Rock/Quen Nhau.mp3',
                    relPath: 'Rock/Quen Nhau.mp3',
                  ),
                  title: 'Quen Nhau',
                ),
              ],
            ),
          );
      final sub = await search(container, _key('f', kind));

      expect(_songs(sub.read()), ['Rock/Quen Nhau.mp3', 'Pop/Quen.mp3']);
      expect((sub.read() as CloudSearchFolderResults).isLocalFilter, isTrue);
      expect(calls, 0);
    });
  }

  test('what stood in for a server that did not answer is not kept', () async {
    var asks = 0;
    final sourceId = await addSource(db, kind: 'webdav', uid: 'f', name: 'F');
    await addMount(db, sourceId, root: 'https://f.example/music');
    await db
        .into(db.tracks)
        .insert(
          TracksCompanion.insert(
            uid: 'quen',
            sourceId: sourceId,
            locator: 'Pop/Quen.mp3',
            relPath: 'Pop/Quen.mp3',
            title: 'Quen',
            titleSearch: const Value('quen'),
            addedAt: 1,
            updatedAt: 1,
          ),
        );
    final container = containerOf(
      accounts: [cloudAccount('f', 'webdav')],
      adapters: {
        'f': FakeCloudBrowse(
          supportsServerSearch: true,
          onFolderSearch: (_, _, _) async {
            asks++;
            return const Err(SourceError(SourceErrorKind.unreachable));
          },
        ),
      },
    );
    final first = await search(container, _key('f', 'webdav'));
    expect(_songs(first.read()), ['Pop/Quen.mp3']);
    first.close();
    await pumpEventQueue();
    await search(container, _key('f', 'webdav'));
    expect(asks, 2);
  });

  test('a refused sign-in fails that account only, and it is then not asked '
      'again', () async {
    final needsLogin = <String>{};
    final reported = <String>[];
    var asks = 0;
    final container = containerOf(
      needsLogin: needsLogin,
      reported: reported,
      adapters: {
        'a': FakeCloudBrowse(
          onLibrarySearch: (_, _, _) async => libraryAnswer('a', ['1']),
        ),
        'b': FakeCloudBrowse(
          onLibrarySearch: (_, _, _) async {
            asks++;
            return const Err(SourceError(SourceErrorKind.authFailed));
          },
        ),
      },
    );
    final a = await search(container, _key('a'));
    final b = await search(container, _key('b'));
    expect(
      (b.read() as CloudSearchFailure).error.kind,
      SourceErrorKind.authFailed,
    );
    expect(_songs(a.read()), ['1']);
    expect(reported, ['b']);
    expect(needsLogin, {'b'});

    await search(container, _key('b', 'subsonic', 'other'));
    expect(asks, 1);
  });

  test('an account deleted while it is searched leaves quietly', () async {
    final accounts = StreamController<List<CloudAccountView>>();
    addTearDown(accounts.close);
    final gate = Completer<Result<CloudLibrarySearchResult, SourceError>>();
    CancelToken? token;
    final container = containerOf(
      stream: accounts.stream,
      adapters: {
        'a': FakeCloudBrowse(
          onLibrarySearch: (_, _, cancel) {
            token = cancel;
            return gate.future;
          },
        ),
      },
    );
    accounts.add([cloudAccount('a')]);
    final sub = await search(container, _key('a'));
    expect(sub.read(), isA<CloudSearchLoading>());

    accounts.add(const []);
    await pumpEventQueue();
    expect(token!.isCancelled, isTrue);
    expect(sub.read(), isA<CloudSearchIdle>());
    gate.complete(libraryAnswer('a', ['1']));
    await pumpEventQueue();
    expect(sub.read(), isA<CloudSearchIdle>());
  });

  test('leaving a search that runs cancels it', () async {
    CancelToken? token;
    final container = containerOf(
      adapters: {
        'a': FakeCloudBrowse(
          onLibrarySearch: (_, _, cancel) {
            token = cancel;
            return Completer<Result<CloudLibrarySearchResult, SourceError>>()
                .future;
          },
        ),
      },
    );
    final sub = await search(container, _key('a'));
    expect(token!.isCancelled, isFalse);
    sub.close();
    await pumpEventQueue();
    expect(token!.isCancelled, isTrue);
  });

  test('a sign-in renewed while away is asked again on return', () async {
    final needsLogin = <String>{};
    var asks = 0;
    final container = containerOf(
      needsLogin: needsLogin,
      adapters: {
        'a': FakeCloudBrowse(
          onLibrarySearch: (_, _, _) async => ++asks == 1
              ? const Err(SourceError(SourceErrorKind.authFailed))
              : libraryAnswer('a', ['1']),
        ),
      },
    );
    final sub = await search(container, _key('a'));
    expect(sub.read(), isA<CloudSearchFailure>());

    // Back without having signed in: nothing is asked.
    sub.pause();
    await pumpEventQueue();
    sub.resume();
    await pumpEventQueue();
    expect(sub.read(), isA<CloudSearchFailure>());

    sub.pause();
    await pumpEventQueue();
    needsLogin.clear();
    sub.resume();
    await pumpEventQueue();
    expect(_songs(sub.read()), ['1']);
    expect(asks, 2);
  });

  test(
    'a next page refused before a new sign-in is asked again on return',
    () async {
      final needsLogin = <String>{};
      var pages = 0;
      final container = containerOf(
        needsLogin: needsLogin,
        adapters: {
          'a': FakeCloudBrowse(
            onLibrarySearch: (_, token, _) async {
              if (token == null) return libraryAnswer('a', ['1'], next: 'n');
              return ++pages == 1
                  ? const Err(SourceError(SourceErrorKind.authFailed))
                  : libraryAnswer('a', ['2']);
            },
          ),
        },
      );
      final sub = await search(container, _key('a'));
      await container
          .read(cloudAccountSearchProvider(_key('a')).notifier)
          .loadMore();
      await pumpEventQueue();
      expect(_songs(sub.read()), ['1']);

      // Back without having signed in: the server is not asked.
      sub.pause();
      await pumpEventQueue();
      sub.resume();
      await pumpEventQueue();
      expect(pages, 1);

      sub.pause();
      await pumpEventQueue();
      needsLogin.clear();
      sub.resume();
      await pumpEventQueue();
      expect(_songs(sub.read()), ['1', '2']);
    },
  );

  test('songs of a folder listed on the Cloud page are found by the search of '
      'its account', () async {
    final sourceId = await addSource(db, kind: 'webdav', uid: 'f', name: 'F');
    await addMount(db, sourceId, root: 'https://f.example/music');
    await db
        .into(db.tracks)
        .insert(
          TracksCompanion.insert(
            uid: 'quen',
            sourceId: sourceId,
            locator: 'Pop/Quen.mp3',
            relPath: 'Pop/Quen.mp3',
            title: 'Quen',
            titleSearch: const Value('quen'),
            // Outside the Library: only a listed folder shows it.
            status: const Value(TrackStatus.hidden),
            inLibrary: const Value(0),
            addedAt: 1,
            updatedAt: 1,
          ),
        );
    final container = containerOf(
      accounts: [cloudAccount('f', 'webdav')],
      adapters: {'f': FakeCloudBrowse()},
    );
    container.read(folderListedProvider).add(('f', 'Pop'));

    final sub = await search(container, _key('f', 'webdav'));
    expect(_songs(sub.read()), ['Pop/Quen.mp3']);
  });

  test('a locked source is not asked', () async {
    var asks = 0;
    final container = containerOf(
      locked: ValueNotifier(true),
      adapters: {
        'a': FakeCloudBrowse(
          onLibrarySearch: (_, _, _) async {
            asks++;
            return libraryAnswer('a', ['1']);
          },
        ),
      },
    );
    final sub = await search(container, _key('a'));
    expect(sub.read(), isA<CloudSearchIdle>());
    expect(asks, 0);
  });

  testWidgets('results are kept 5 minutes, a failure is not', (tester) async {
    var asks = 0;
    var failing = false;
    final container = containerOf(
      adapters: {
        'a': FakeCloudBrowse(
          onLibrarySearch: (_, _, _) async {
            asks++;
            return failing
                ? const Err(SourceError(SourceErrorKind.protocol))
                : libraryAnswer('a', ['1']);
          },
        ),
      },
    );
    container.listen(cloudAccountsProvider, (_, _) {});
    await tester.pump();

    Future<void> visit(String query, Duration away) async {
      final sub = container.listen(
        cloudAccountSearchProvider(_key('a', 'subsonic', query)),
        (_, _) {},
      );
      await tester.pump();
      await tester.pump();
      sub.close();
      await tester.pump(away);
      await tester.pump();
    }

    await visit('kept', const Duration(minutes: 4));
    await visit('kept', const Duration(minutes: 6));
    expect(asks, 1);
    await visit('kept', Duration.zero);
    expect(asks, 2);

    failing = true;
    await visit('broken', Duration.zero);
    await visit('broken', Duration.zero);
    expect(asks, 4);
    await tester.pump(const Duration(minutes: 10));
  });
}
