import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/online/online_extension.dart';
import 'package:hilody/src/library/data/cloud/browse/browse_track_writer.dart';
import 'package:hilody/src/library/data/cloud/cloud_credentials.dart';
import 'package:hilody/src/library/data/cloud/lyrics/cloud_lyrics_impl.dart';
import 'package:hilody/src/library/data/cloud/playback/cloud_account_sessions.dart';
import 'package:hilody/src/library/domain/cloud/cloud_lyrics.dart';
import 'package:hilody/src/lyrics/data/lyrics_facts_query.dart';
import 'package:hilody/src/lyrics/data/online/pin_store.dart';
import 'package:hilody/src/lyrics/domain/lyrics.dart';
import 'package:hilody/src/lyrics/domain/lyrics_facts.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/state/stored_track_lyrics_provider.dart';
import 'package:hilody/src/lyrics/state/track_lyrics_providers.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/platform/domain/settings_store.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/playback/domain/playable.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';
import 'package:hilody/src/playback/state/playback_data_providers.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody/src/storage/data/subsonic/subsonic_client.dart';
import 'package:hilody/src/storage/data/subsonic/subsonic_provider.dart';

import 'package:hilody_source_api/hilody_source_api.dart';

import 'package:hilody_source_api/net.dart';

import '../../../database/support/test_db.dart';
import '../../../support/test_cloud_connections.dart';

class _MemSettings implements SettingsStore {
  final _data = <String, Object?>{};
  final _changes = StreamController<String>.broadcast();
  @override
  Object? read(String key) => _data[key];
  @override
  Future<void> write(String key, Object? value) async {
    _data[key] = value;
    _changes.add(key);
  }

  @override
  Stream<String> get changes => _changes.stream;
  @override
  Future<void> flush() async {}
}

class _FakeLyricsProvider implements StorageProvider {
  _FakeLyricsProvider(this.onFetch);
  final Future<Result<String?, SourceError>> Function(
    String locator,
    CancelToken cancel,
  )
  onFetch;

  @override
  Future<Result<String?, SourceError>> fetchLyrics(
    String locator, {
    required CancelToken cancel,
  }) => onFetch(locator, cancel);

  @override
  Future<Result<ConnectionResult, SourceError>> connect({
    required CancelToken cancel,
  }) async => const Ok(ConnectionResult(auth: {}));

  @override
  Future<Result<SourceStreamResponse, SourceError>> openRange(
    String locator, {
    required int start,
    int? endInclusive,
    SourcePriority priority = SourcePriority.playback,
    required CancelToken cancel,
  }) async => const Err(SourceError(SourceErrorKind.notFound));

  @override
  Future<Result<Uint8List?, SourceError>> fetchCover(
    String locator, {
    required CancelToken cancel,
  }) async => const Ok(null);

  @override
  Future<Result<CloudFolderPage, SourceError>> browseFolders(
    String? folderId, {
    String? pageToken,
    required CancelToken cancel,
  }) async => const Ok(CloudFolderPage(folders: []));
}

class _CloudAllowPort extends NoRemotePlayback {
  @override
  Future<Playable> urlFor(RemoteTrackRef ref) async => RemoteStream(
    Uri.parse('http://127.0.0.1:9999/tok/source-cloud/uid/1'),
    ref.durationMs,
    origin: ref.origin,
    sourceName: 'Cloud',
  );
}

void main() {
  group('CloudLyricsImpl', () {
    test(
      'returns synced and plain text with sidecar flag by account kind',
      () async {
        final sub = _FakeLyricsProvider(
          (_, _) async => const Ok('[00:01.00]Hello\n[00:02.00]World'),
        );
        final dav = _FakeLyricsProvider(
          (_, _) async => const Ok('Plain line one\nPlain line two'),
        );
        final impl = CloudLyricsImpl(
          providerFor: (uid) => uid == 'src:sub' ? sub : dav,
          hasFileNames: (uid) => uid != 'src:sub',
          reportAuthFailed: (_) {},
        );

        final subText = await impl.fetch(
          'src:sub',
          's1',
          cancel: CancelToken(),
        );
        expect(subText, const LyricsText('[00:01.00]Hello\n[00:02.00]World'));
        expect(subText!.fromSidecar, isFalse);

        final davText = await impl.fetch(
          'src:dav',
          'Album/a.lrc',
          cancel: CancelToken(),
        );
        expect(
          davText,
          const LyricsText('Plain line one\nPlain line two', fromSidecar: true),
        );
        expect(davText!.fromSidecar, isTrue);
      },
    );

    test('the source of a live account decides the sidecar flag', () async {
      final db = openTestDb();
      addTearDown(db.close);
      for (final kind in [SourceKind.webdav, SourceKind.subsonic]) {
        final id = await addSource(
          db,
          kind: kind,
          uid: kind,
          root: 'https://$kind.example/',
        );
        await addMount(db, id, root: 'https://$kind.example/');
      }
      await db.customStatement(
        "UPDATE sources SET config_json = '{\"auth\":{\"token\":\"t\"}}'",
      );
      final sessions = CloudAccountSessions(
        db,
        testCloudConnections(
          (_, _) => _FakeLyricsProvider((_, _) async => const Ok('line')),
        ),
        isNeedsLogin: (_) => false,
        onAuthFailed: (_) {},
      );
      addTearDown(sessions.close);
      await sessions.ready;
      final impl = CloudLyricsImpl.fromSessions(sessions);
      addTearDown(impl.dispose);

      for (final kind in [SourceKind.webdav, SourceKind.subsonic]) {
        final text = await impl.fetch(kind, 'a', cancel: CancelToken());
        expect(text!.fromSidecar, kind == SourceKind.webdav, reason: kind);
      }
    });

    test(
      'remembers misses in session LRU and evicts oldest past limit',
      () async {
        var calls = 0;
        final provider = _FakeLyricsProvider((_, _) async {
          calls++;
          return const Ok(null);
        });
        final impl = CloudLyricsImpl(
          providerFor: (_) => provider,
          hasFileNames: (_) => false,
          reportAuthFailed: (_) {},
          maxMissed: 3,
        );

        expect(await impl.fetch('src:1', 'a', cancel: CancelToken()), isNull);
        expect(await impl.fetch('src:1', 'a', cancel: CancelToken()), isNull);
        expect(calls, 1, reason: 'second fetch hits negative cache');

        // Fill cache to capacity (3): a, b, c; touch a so b becomes oldest.
        await impl.fetch('src:1', 'b', cancel: CancelToken());
        await impl.fetch('src:1', 'c', cancel: CancelToken());
        await impl.fetch('src:1', 'a', cancel: CancelToken());
        expect(calls, 3);

        // Adding d evicts b (LRU); a and c remain cached.
        await impl.fetch('src:1', 'd', cancel: CancelToken());
        expect(calls, 4);
        await impl.fetch('src:1', 'a', cancel: CancelToken());
        await impl.fetch('src:1', 'c', cancel: CancelToken());
        expect(calls, 4);
        await impl.fetch('src:1', 'b', cancel: CancelToken());
        expect(calls, 5, reason: 'evicted entry refetched');

        impl.clearAccount('src:1');
        await impl.fetch('src:1', 'd', cancel: CancelToken());
        expect(calls, 6);
      },
    );

    test(
      'does not cache transient errors and reports 401 auth failure',
      () async {
        final authFailed = <String>[];
        var calls = 0;
        late Result<String?, SourceError> reply;
        final provider = _FakeLyricsProvider((_, _) async {
          calls++;
          return reply;
        });
        final impl = CloudLyricsImpl(
          providerFor: (_) => provider,
          hasFileNames: (_) => true,
          reportAuthFailed: authFailed.add,
        );

        reply = const Err(SourceError(SourceErrorKind.offline));
        expect(
          await impl.fetch('src:1', 'a.lrc', cancel: CancelToken()),
          isNull,
        );
        expect(impl.missedCount, 0);

        reply = const Err(
          SourceError(SourceErrorKind.authFailed, statusCode: 401),
        );
        expect(
          await impl.fetch('src:1', 'a.lrc', cancel: CancelToken()),
          isNull,
        );
        expect(authFailed, ['src:1']);
        expect(impl.missedCount, 0);

        reply = const Ok('[00:05.00]Recovered');
        final text = await impl.fetch('src:1', 'a.lrc', cancel: CancelToken());
        expect(text?.text, '[00:05.00]Recovered');
        expect(calls, 3);
      },
    );

    test('account edit while lyrics request is pending cancels it and drops late 401/results/misses', () async {
      final db = openTestDb();
      addTearDown(db.close);
      final sourceId = await addSource(
        db,
        kind: SourceKind.subsonic,
        name: 'Nav',
        root: 'https://nav.local',
      );
      await (db.update(db.sources)..where((s) => s.id.equals(sourceId))).write(
        SourcesCompanion(
          account: const Value('alice'),
          configJson: Value(cloudConfig('{}', {'password': 'old-pw'})),
        ),
      );
      await db
          .into(db.sourceMounts)
          .insert(
            SourceMountsCompanion.insert(sourceId: Value(sourceId), addedAt: 1),
          );
      final uid = (await (db.select(
        db.sources,
      )..where((s) => s.id.equals(sourceId))).getSingle()).uid;

      final authFailed = <String>[];
      final pending401 = Completer<Result<String?, SourceError>>();
      final pendingOldText = Completer<Result<String?, SourceError>>();
      final pendingOldMiss = Completer<Result<String?, SourceError>>();
      CancelToken? capturedToken;
      var providerVersion = 0;

      final sessions = CloudAccountSessions(
        db,
        testCloudConnections((kind, request) {
          providerVersion++;
          final version = providerVersion;
          return _FakeLyricsProvider((locator, cancel) {
            if (version == 1) {
              if (locator == 'late-401') {
                capturedToken = cancel;
                return pending401.future;
              }
              if (locator == 'late-text') return pendingOldText.future;
              if (locator == 'late-miss') return pendingOldMiss.future;
            }
            return Future.value(const Ok('[00:09.00]Fresh account lyrics'));
          });
        }),
        isNeedsLogin: (_) => false,
        onAuthFailed: authFailed.add,
      );
      addTearDown(sessions.close);
      await sessions.ready;

      final impl = CloudLyricsImpl.fromSessions(sessions);
      addTearDown(impl.dispose);

      final f401 = impl.fetch(uid, 'late-401', cancel: CancelToken());
      final fText = impl.fetch(uid, 'late-text', cancel: CancelToken());
      final fMiss = impl.fetch(uid, 'late-miss', cancel: CancelToken());
      await pumpEventQueue();
      expect(capturedToken?.isCancelled, isFalse);

      // Account credentials are edited -> session drops old provider and bumps generation.
      await (db.update(db.sources)..where((s) => s.id.equals(sourceId))).write(
        SourcesCompanion(
          configJson: Value(cloudConfig('{}', {'password': 'new-pw'})),
        ),
      );
      await pumpEventQueue();
      expect(capturedToken?.isCancelled, isTrue);

      // Late responses from the old provider arrive after the replacement account is live.
      pending401.complete(
        const Err(SourceError(SourceErrorKind.authFailed, statusCode: 401)),
      );
      pendingOldText.complete(const Ok('[00:01.00]Stale lyrics'));
      pendingOldMiss.complete(const Ok(null));

      expect(await f401, isNull);
      expect(await fText, isNull);
      expect(await fMiss, isNull);
      expect(
        authFailed,
        isEmpty,
        reason: 'late 401 must not invalidate replacement credentials',
      );
      expect(
        impl.missedCount,
        0,
        reason: 'late miss must not pollute replacement session cache',
      );

      // Fresh fetch on replacement account succeeds cleanly.
      final fresh = await impl.fetch(uid, 'late-miss', cancel: CancelToken());
      expect(fresh?.text, '[00:09.00]Fresh account lyrics');
    });
  });

  group('watchLyricsFacts cloudItem', () {
    late AppDatabase db;

    setUp(() => db = openTestDb());
    tearDown(() => db.close());

    test('selects source_uid and builds cloudItem for Subsonic remote and WebDAV present/remote with lrc_locator', () async {
      final subId = await addSource(
        db,
        kind: SourceKind.subsonic,
        name: 'Nav',
        root: 'https://nav.local',
      );
      final davId = await addSource(
        db,
        kind: SourceKind.webdav,
        name: 'Dav',
        root: 'https://dav.local',
      );
      final subUid = (await (db.select(
        db.sources,
      )..where((s) => s.id.equals(subId))).getSingle()).uid;
      final davUid = (await (db.select(
        db.sources,
      )..where((s) => s.id.equals(davId))).getSingle()).uid;

      final subTrack = TrackId(
        await addTrack(
          db,
          subId,
          locator: 'song-7',
          status: TrackStatus.remote,
        ),
      );
      final davPresentWithLrc = TrackId(
        await addTrack(db, davId, locator: 'a/song.flac'),
      );
      final davPresentNoLrc = TrackId(
        await addTrack(db, davId, locator: 'a/plain.flac'),
      );
      final davRemoteWithLrc = TrackId(
        await addTrack(
          db,
          davId,
          locator: 'b/fav.flac',
          status: TrackStatus.remote,
        ),
      );
      final davRemoteNoLrc = TrackId(
        await addTrack(
          db,
          davId,
          locator: 'c/browsed.flac',
          status: TrackStatus.remote,
        ),
      );
      final davMissingWithLrc = TrackId(
        await addTrack(
          db,
          davId,
          locator: 'd/gone.flac',
          status: TrackStatus.missing,
        ),
      );

      for (final pair in [
        (davPresentWithLrc, 'a/song.lrc'),
        (davRemoteWithLrc, 'b/fav.lrc'),
        (davMissingWithLrc, 'd/gone.lrc'),
      ]) {
        await db
            .into(db.trackDetails)
            .insert(
              TrackDetailsCompanion.insert(
                trackId: Value(pair.$1.value),
                lrcLocator: Value(pair.$2),
              ),
            );
      }

      expect(
        (await watchLyricsFacts(
          db,
          subTrack,
          traitsOf: testTraitsOf,
        ).first)!.cloudItem,
        CloudLyricsItem(
          sourceUid: subUid,
          kind: SourceKind.subsonic,
          locator: 'song-7',
        ),
      );
      expect(
        (await watchLyricsFacts(
          db,
          davPresentWithLrc,
          traitsOf: testTraitsOf,
        ).first)!.cloudItem,
        CloudLyricsItem(
          sourceUid: davUid,
          kind: SourceKind.webdav,
          locator: 'a/song.lrc',
        ),
      );
      expect(
        (await watchLyricsFacts(
          db,
          davRemoteWithLrc,
          traitsOf: testTraitsOf,
        ).first)!.cloudItem,
        CloudLyricsItem(
          sourceUid: davUid,
          kind: SourceKind.webdav,
          locator: 'b/fav.lrc',
        ),
      );
      expect(
        (await watchLyricsFacts(
          db,
          davPresentNoLrc,
          traitsOf: testTraitsOf,
        ).first)!.cloudItem,
        isNull,
      );
      expect(
        (await watchLyricsFacts(
          db,
          davRemoteNoLrc,
          traitsOf: testTraitsOf,
        ).first)!.cloudItem,
        CloudLyricsItem(
          sourceUid: davUid,
          kind: SourceKind.webdav,
          locator: 'c/browsed.lrc',
        ),
      );
      expect(
        (await watchLyricsFacts(
          db,
          davMissingWithLrc,
          traitsOf: testTraitsOf,
        ).first)!.cloudItem,
        isNull,
      );

      // Deleted source clears cloudItem.
      await (db.update(db.sources)..where((s) => s.id.equals(subId))).write(
        const SourcesCompanion(deletedAt: Value(99)),
      );
      expect(
        (await watchLyricsFacts(
          db,
          subTrack,
          traitsOf: testTraitsOf,
        ).first)!.cloudItem,
        isNull,
      );
    });
  });

  group('trackLyricsProvider with CloudLyrics', () {
    late AppDatabase db;

    setUp(() => db = openTestDb());
    tearDown(() => db.close());

    Future<TrackLyrics> settled(ProviderContainer container, TrackId id) async {
      final sub = container.listen(trackLyricsProvider(id), (_, _) {});
      addTearDown(sub.close);
      for (var i = 0; i < 30; i++) {
        await pumpEventQueue();
        final value = container.read(trackLyricsProvider(id));
        if (value is! LyricsLoading) return value;
      }
      return container.read(trackLyricsProvider(id));
    }

    test('shows synced/plain cloud lyrics as file lyrics, derives remote WebDAV sidecar lrc lazily, skips scanned present WebDAV without lrc_locator, and lets pin win', () async {
      final subId = await addSource(
        db,
        kind: SourceKind.subsonic,
        name: 'Nav',
        root: 'https://nav.local',
      );
      final davId = await addSource(
        db,
        kind: SourceKind.webdav,
        name: 'Dav',
        root: 'https://dav.local',
      );
      final subTrack = TrackId(
        await addTrack(db, subId, locator: 's-1', status: TrackStatus.remote),
      );
      final davRemoteLrc = TrackId(
        await addTrack(
          db,
          davId,
          locator: 'x/song.flac',
          status: TrackStatus.remote,
        ),
      );
      final davRemoteDerived = TrackId(
        await addTrack(
          db,
          davId,
          locator: 'Gapless/Thờ Ơ (part 1).flac',
          status: TrackStatus.remote,
        ),
      );
      final davPresentBare = TrackId(
        await addTrack(
          db,
          davId,
          locator: 'y/nolrc.flac',
          status: TrackStatus.present,
        ),
      );
      final davPresentLrc = TrackId(
        await addTrack(
          db,
          davId,
          locator: 'y/withlrc.flac',
          status: TrackStatus.present,
        ),
      );
      await db
          .into(db.trackDetails)
          .insert(
            TrackDetailsCompanion.insert(
              trackId: Value(davRemoteLrc.value),
              lrcLocator: const Value('x/song.lrc'),
            ),
          );
      await db
          .into(db.trackDetails)
          .insert(
            TrackDetailsCompanion.insert(
              trackId: Value(davPresentLrc.value),
              lrcLocator: const Value('y/withlrc.lrc'),
            ),
          );

      final fetchedLocators = <String>[];
      final cloudLyrics = CloudLyricsImpl(
        providerFor: (_) => _FakeLyricsProvider((locator, _) async {
          fetchedLocators.add(locator);
          if (locator == 's-1') {
            return const Ok('[00:01.00]Synced cloud line');
          }
          if (locator == 'x/song.lrc') {
            return const Ok('Plain sidecar line');
          }
          if (locator == 'Gapless/Thờ Ơ (part 1).lrc') {
            return const Ok('[00:05.00]test line');
          }
          if (locator == 'y/withlrc.lrc') {
            return const Ok('[00:03.00]library sidecar line');
          }
          return const Ok(null);
        }),
        hasFileNames: (uid) => !uid.contains('Nav'),
        reportAuthFailed: (_) {},
      );

      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          extensionRegistryProvider.overrideWithValue(
            ExtensionRegistry()..install(const [OnlineExtension()]),
          ),
          settingsStoreProvider.overrideWithValue(_MemSettings()),
          remotePlaybackProvider.overrideWithValue(_CloudAllowPort()),
          cloudLyricsProvider.overrideWithValue(cloudLyrics),
          installedPluginsProvider.overrideWith((_) => Stream.value(const [])),
        ],
      );
      addTearDown(container.dispose);

      // 1. Subsonic synced lyrics.
      final subState = await settled(container, subTrack);
      expect(subState, isA<LyricsShown>());
      final subShown = (subState as LyricsShown).lyrics;
      expect(subShown.synced, isTrue);
      expect(subShown.origin, LyricsOrigin.tag);
      expect(subShown.lines.single.text, 'Synced cloud line');

      // 2. WebDAV remote row with lrc_locator shows plain sidecar lyrics.
      final davState = await settled(container, davRemoteLrc);
      expect(davState, isA<LyricsShown>());
      final davShown = (davState as LyricsShown).lyrics;
      expect(davShown.synced, isFalse);
      expect(davShown.origin, LyricsOrigin.lrc);
      expect(davShown.lines.single.text, 'Plain sidecar line');

      // 3. WebDAV remote row outside Library without stored lrc_locator derives sibling .lrc lazily.
      final derivedState = await settled(container, davRemoteDerived);
      expect(derivedState, isA<LyricsShown>());
      final derivedShown = (derivedState as LyricsShown).lyrics;
      expect(derivedShown.synced, isTrue);
      expect(derivedShown.origin, LyricsOrigin.lrc);
      expect(derivedShown.lines.last.text, 'test line');

      // 4. WebDAV scanned Library row with lrc_locator resolves sidecar lyrics,
      //    while a scanned Library row without lrc_locator makes ZERO requests.
      final libState = await settled(container, davPresentLrc);
      expect(libState, isA<LyricsShown>());
      expect(
        (libState as LyricsShown).lyrics.lines.last.text,
        'library sidecar line',
      );

      final bareState = await settled(container, davPresentBare);
      expect(bareState, isNot(isA<LyricsShown>()));
      expect(fetchedLocators, [
        's-1',
        'x/song.lrc',
        'Gapless/Thờ Ơ (part 1).lrc',
        'y/withlrc.lrc',
      ]);

      // 5. Browsed WebDAV song ensured via BrowseTrackWriter persists lrcLocator and fetches it lazily on play.
      final davUid = (await (db.select(
        db.sources,
      )..where((s) => s.id.equals(davId))).getSingle()).uid;
      await addMount(db, davId, root: 'https://dav.local');
      final ensuredIds = await BrowseTrackWriter(db, traitsOf: testTraitsOf)
          .ensureTrack(davUid, [
            CloudSongItem(
              accountUid: davUid,
              locator: 'Music/Gapless/Thờ Ơ (part 1).flac',
              relPath: 'Music/Gapless/Thờ Ơ (part 1).flac',
              lrcLocator: 'Gapless/Thờ Ơ (part 1).lrc',
              lrcRevision: 'rev-lrc',
            ),
          ]);
      final browsedState = await settled(container, ensuredIds.single);
      expect(browsedState, isA<LyricsShown>());
      expect((browsedState as LyricsShown).lyrics.lines.last.text, 'test line');

      // 6. Pinned online copy wins over cloud file lyrics.
      await PinStore(db).put(
        subTrack,
        providerId: 'plugin-lrclib',
        providerName: 'LRCLIB',
        remoteId: 'r-1',
        syncedText: '[00:02.00]Pinned wins',
        now: 1000,
      );
      await pumpEventQueue();
      final afterPin = await settled(container, subTrack);
      expect(afterPin, isA<LyricsShown>());
      expect((afterPin as LyricsShown).lyrics.origin, LyricsOrigin.online);
      expect(afterPin.lyrics.lines.single.text, 'Pinned wins');
    });

    test('stored view starts zero cloud fetches cold, reuses loaded cloud lyrics, and pins do not wait on cloud fetch', () async {
      final davId = await addSource(
        db,
        kind: SourceKind.webdav,
        name: 'Dav',
        root: 'https://dav.local',
      );
      final subId = await addSource(
        db,
        kind: SourceKind.subsonic,
        name: 'Nav',
        root: 'https://nav.local',
      );
      final davTrack = TrackId(
        await addTrack(
          db,
          davId,
          locator: 'x/song.flac',
          status: TrackStatus.remote,
        ),
      );
      await db
          .into(db.trackDetails)
          .insert(
            TrackDetailsCompanion.insert(
              trackId: Value(davTrack.value),
              lrcLocator: const Value('x/song.lrc'),
            ),
          );
      final pinnedSubTrack = TrackId(
        await addTrack(
          db,
          subId,
          locator: 'hang-song',
          status: TrackStatus.remote,
        ),
      );
      await PinStore(db).put(
        pinnedSubTrack,
        providerId: 'plugin-lrclib',
        providerName: 'LRCLIB',
        remoteId: 'r-pin',
        syncedText: '[00:03.00]Pinned immediate',
        now: 1000,
      );

      final fetchedLocators = <String>[];
      final hangGate = Completer<Result<String?, SourceError>>();
      final cloudLyrics = CloudLyricsImpl(
        providerFor: (_) => _FakeLyricsProvider((locator, _) {
          fetchedLocators.add(locator);
          if (locator == 'hang-song') return hangGate.future;
          return Future.value(const Ok('Sidecar text'));
        }),
        hasFileNames: (_) => true,
        reportAuthFailed: (_) {},
      );

      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          extensionRegistryProvider.overrideWithValue(
            ExtensionRegistry()..install(const [OnlineExtension()]),
          ),
          settingsStoreProvider.overrideWithValue(_MemSettings()),
          remotePlaybackProvider.overrideWithValue(_CloudAllowPort()),
          cloudLyricsProvider.overrideWithValue(cloudLyrics),
          installedPluginsProvider.overrideWith((_) => Stream.value(const [])),
        ],
      );
      addTearDown(container.dispose);

      // 1. Cold stored view for cloud track makes ZERO network requests.
      final storedColdSub = container.listen(
        storedTrackLyricsProvider(davTrack),
        (_, _) {},
      );
      addTearDown(storedColdSub.close);
      for (var i = 0; i < 30; i++) {
        await pumpEventQueue();
        if (container.read(storedTrackLyricsProvider(davTrack))
            is! LyricsLoading) {
          break;
        }
      }
      expect(
        container.read(storedTrackLyricsProvider(davTrack)),
        isNot(isA<LyricsShown>()),
      );
      expect(fetchedLocators, isEmpty);

      // 2. Lookup-enabled view loads cloud lyrics once; stored view reuses them with 0 extra calls.
      final liveState = await settled(container, davTrack);
      expect(liveState, isA<LyricsShown>());
      expect(fetchedLocators, ['x/song.lrc']);
      await pumpEventQueue();
      final storedWarm = container.read(storedTrackLyricsProvider(davTrack));
      expect(storedWarm, isA<LyricsShown>());
      expect(
        (storedWarm as LyricsShown).lyrics.lines.single.text,
        'Sidecar text',
      );
      expect(fetchedLocators, ['x/song.lrc']);

      // 3. Track with an existing pin shows the pin immediately without waiting on or starting cloud fetch.
      final pinnedState = await settled(container, pinnedSubTrack);
      expect(pinnedState, isA<LyricsShown>());
      expect(
        (pinnedState as LyricsShown).lyrics.lines.single.text,
        'Pinned immediate',
      );
      expect(fetchedLocators, ['x/song.lrc']);
    });

    test('warm stored view does not keep cloud reader alive or fetch on locator or revision change', () async {
      final davId = await addSource(
        db,
        kind: SourceKind.webdav,
        name: 'Dav',
        root: 'https://dav.local',
      );
      final davTrack = TrackId(
        await addTrack(
          db,
          davId,
          locator: 'x/song.flac',
          status: TrackStatus.remote,
        ),
      );
      await db
          .into(db.trackDetails)
          .insert(
            TrackDetailsCompanion.insert(
              trackId: Value(davTrack.value),
              lrcLocator: const Value('x/song.lrc'),
              lrcRevision: const Value('rev-1'),
            ),
          );

      final fetchedLocators = <String>[];
      final cloudLyrics = CloudLyricsImpl(
        providerFor: (_) => _FakeLyricsProvider((locator, _) async {
          fetchedLocators.add(locator);
          return Ok('Text for $locator');
        }),
        hasFileNames: (_) => true,
        reportAuthFailed: (_) {},
      );

      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          extensionRegistryProvider.overrideWithValue(
            ExtensionRegistry()..install(const [OnlineExtension()]),
          ),
          settingsStoreProvider.overrideWithValue(_MemSettings()),
          remotePlaybackProvider.overrideWithValue(_CloudAllowPort()),
          cloudLyricsProvider.overrideWithValue(cloudLyrics),
          installedPluginsProvider.overrideWith((_) => Stream.value(const [])),
        ],
      );
      addTearDown(container.dispose);

      final storedSub = container.listen(
        storedTrackLyricsProvider(davTrack),
        (_, _) {},
      );
      addTearDown(storedSub.close);
      final liveSub = container.listen(
        trackLyricsProvider(davTrack),
        (_, _) {},
      );

      for (var i = 0; i < 30; i++) {
        await pumpEventQueue();
        if (container.read(trackLyricsProvider(davTrack)) is LyricsShown &&
            container.read(storedTrackLyricsProvider(davTrack))
                is LyricsShown) {
          break;
        }
      }
      expect(
        (container.read(
          storedTrackLyricsProvider(davTrack),
        ) as LyricsShown).lyrics.lines.single.text,
        'Text for x/song.lrc',
      );
      expect(fetchedLocators, ['x/song.lrc']);

      // Close the live listener: only the stored view remains.
      liveSub.close();
      await pumpEventQueue();
      expect(container.read(trackLyricsProvider(davTrack).exists), isFalse);
      expect(container.read(cloudLyricsReadProvider(davTrack).exists), isFalse);

      // Same-path revision change and locator change must not trigger network work.
      await (db.update(db.trackDetails)
            ..where((d) => d.trackId.equals(davTrack.value)))
          .write(const TrackDetailsCompanion(lrcRevision: Value('rev-2')));
      await pumpEventQueue();
      await (db.update(
        db.trackDetails,
      )..where((d) => d.trackId.equals(davTrack.value))).write(
        const TrackDetailsCompanion(lrcLocator: Value('x/changed.lrc')),
      );
      await pumpEventQueue();

      expect(fetchedLocators, ['x/song.lrc']);
      expect(container.read(cloudLyricsReadProvider(davTrack).exists), isFalse);
      expect(
        container.read(storedTrackLyricsProvider(davTrack)),
        isNot(isA<LyricsShown>()),
      );
    });

    test('same-path WebDAV sidecar revision change refetches live lyrics without refetching on choice or setting changes', () async {
      final davId = await addSource(
        db,
        kind: SourceKind.webdav,
        name: 'Dav',
        root: 'https://dav.local',
      );
      final davTrack = TrackId(
        await addTrack(
          db,
          davId,
          locator: 'x/song.flac',
          status: TrackStatus.remote,
        ),
      );
      await db
          .into(db.trackDetails)
          .insert(
            TrackDetailsCompanion.insert(
              trackId: Value(davTrack.value),
              lrcLocator: const Value('x/song.lrc'),
              lrcRevision: const Value('rev-1'),
            ),
          );

      final fetchedLocators = <String>[];
      var version = 1;
      final cloudLyrics = CloudLyricsImpl(
        providerFor: (_) => _FakeLyricsProvider((locator, _) async {
          fetchedLocators.add(locator);
          return Ok('Version $version text');
        }),
        hasFileNames: (_) => true,
        reportAuthFailed: (_) {},
      );
      final settings = _MemSettings();

      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          extensionRegistryProvider.overrideWithValue(
            ExtensionRegistry()..install(const [OnlineExtension()]),
          ),
          settingsStoreProvider.overrideWithValue(settings),
          remotePlaybackProvider.overrideWithValue(_CloudAllowPort()),
          cloudLyricsProvider.overrideWithValue(cloudLyrics),
          installedPluginsProvider.overrideWith((_) => Stream.value(const [])),
        ],
      );
      addTearDown(container.dispose);

      final initial = await settled(container, davTrack);
      expect(initial, isA<LyricsShown>());
      expect(
        (initial as LyricsShown).lyrics.lines.single.text,
        'Version 1 text',
      );
      expect(fetchedLocators, ['x/song.lrc']);

      // Setting flip and choice write must not refetch.
      await settings.write('lyrics.local_first', 'tag');
      await pumpEventQueue();
      await db
          .into(db.trackLyricsChoices)
          .insertOnConflictUpdate(
            TrackLyricsChoicesCompanion.insert(
              trackId: Value(davTrack.value),
              mode: 'file',
              updatedAt: 1000,
            ),
          );
      await pumpEventQueue();
      expect(fetchedLocators, ['x/song.lrc']);

      // Same-path revision change refetches and updates subscribed text.
      version = 2;
      await (db.update(db.trackDetails)
            ..where((d) => d.trackId.equals(davTrack.value)))
          .write(const TrackDetailsCompanion(lrcRevision: Value('rev-2')));
      for (var i = 0; i < 30; i++) {
        await pumpEventQueue();
        final state = container.read(trackLyricsProvider(davTrack));
        if (state is LyricsShown &&
            state.lyrics.lines.single.text == 'Version 2 text') {
          break;
        }
      }
      final updated = container.read(trackLyricsProvider(davTrack));
      expect(updated, isA<LyricsShown>());
      expect(
        (updated as LyricsShown).lyrics.lines.single.text,
        'Version 2 text',
      );
      expect(fetchedLocators, ['x/song.lrc', 'x/song.lrc']);

      // An empty sidecar cached as a miss at rev-3 is retried when rev-4 arrives.
      version = 0;
      final missTrack = TrackId(
        await addTrack(
          db,
          davId,
          locator: 'z/miss.flac',
          status: TrackStatus.remote,
        ),
      );
      await db
          .into(db.trackDetails)
          .insert(
            TrackDetailsCompanion.insert(
              trackId: Value(missTrack.value),
              lrcLocator: const Value('z/miss.lrc'),
              lrcRevision: const Value('rev-3'),
            ),
          );
      final emptyFetched = <String>[];
      var missReturnsText = false;
      final missCloud = CloudLyricsImpl(
        providerFor: (_) => _FakeLyricsProvider((locator, _) async {
          emptyFetched.add(locator);
          return Ok(missReturnsText ? 'Filled at rev 4' : null);
        }),
        hasFileNames: (_) => true,
        reportAuthFailed: (_) {},
      );
      final c2 = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          extensionRegistryProvider.overrideWithValue(
            ExtensionRegistry()..install(const [OnlineExtension()]),
          ),
          settingsStoreProvider.overrideWithValue(_MemSettings()),
          remotePlaybackProvider.overrideWithValue(_CloudAllowPort()),
          cloudLyricsProvider.overrideWithValue(missCloud),
          installedPluginsProvider.overrideWith((_) => Stream.value(const [])),
        ],
      );
      addTearDown(c2.dispose);
      final missInitial = await settled(c2, missTrack);
      expect(missInitial, isNot(isA<LyricsShown>()));
      expect(emptyFetched, ['z/miss.lrc']);

      missReturnsText = true;
      await (db.update(db.trackDetails)
            ..where((d) => d.trackId.equals(missTrack.value)))
          .write(const TrackDetailsCompanion(lrcRevision: Value('rev-4')));
      for (var i = 0; i < 30; i++) {
        await pumpEventQueue();
        if (c2.read(trackLyricsProvider(missTrack)) is LyricsShown) break;
      }
      final filled = c2.read(trackLyricsProvider(missTrack));
      expect(filled, isA<LyricsShown>());
      expect(
        (filled as LyricsShown).lyrics.lines.single.text,
        'Filled at rev 4',
      );
      expect(emptyFetched, ['z/miss.lrc', 'z/miss.lrc']);
    });

    test('empty Subsonic lyrics during probe retry cooldown are not cached as a session miss', () async {
      var allowProbe = false;
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((r) async {
        Future<void> ok(Map<String, Object?> data) async {
          r.response.headers.contentType = ContentType.json;
          r.response.write(
            jsonEncode({
              'subsonic-response': {
                'status': 'ok',
                'version': '1.16.1',
                ...data,
              },
            }),
          );
          await r.response.close();
        }

        if (r.uri.path.endsWith('getOpenSubsonicExtensions.view')) {
          if (!allowProbe) {
            r.response.statusCode = 503;
            await r.response.close();
            return;
          }
          await ok({
            'openSubsonicExtensions': [
              {
                'name': 'songLyrics',
                'versions': [1],
              },
            ],
          });
          return;
        }
        if (r.uri.path.endsWith('getSong.view')) {
          final id = r.uri.queryParameters['id'] ?? 's1';
          await ok({
            'song': {'id': id, 'artist': 'Artist', 'title': 'Track $id'},
          });
          return;
        }
        if (r.uri.path.endsWith('getLyrics.view')) {
          await ok({'lyrics': const <String, Object?>{}});
          return;
        }
        if (r.uri.path.endsWith('getLyricsBySongId.view')) {
          final id = r.uri.queryParameters['id'];
          if (id == 's1') {
            await ok({
              'lyricsList': {
                'structuredLyrics': [
                  {
                    'kind': 'main',
                    'synced': true,
                    'line': [
                      {'start': 1000, 'value': 'Structured line'},
                    ],
                  },
                ],
              },
            });
            return;
          }
          await ok({'lyricsList': const <String, Object?>{}});
          return;
        }
        r.response.statusCode = 404;
        await r.response.close();
      });

      final http = SourceHttpClient();
      addTearDown(http.close);
      final address = (SourceAddress.parse(
        'http://127.0.0.1:${server.port}/music',
      ) as Ok<SourceAddress, Object>).value;
      var clock = DateTime.utc(2026, 12, 17, 12, 0, 0);
      final client = SubsonicClient.restore(
        http,
        address,
        'u',
        {
          'auth': {
            'mode': 'token',
            's': '0123456789abcdef0123456789abcdef',
            't': 'abcdef0123456789abcdef0123456789',
          },
        },
        probeRetryCooldown: const Duration(minutes: 1),
        now: () => clock,
      );
      final provider = SubsonicProvider(client);
      final lyrics = CloudLyricsImpl(
        providerFor: (_) => provider,
        hasFileNames: (_) => false,
        reportAuthFailed: (_) {},
      );
      addTearDown(lyrics.dispose);

      // During probe failure/cooldown, legacy getLyrics returns empty; must not
      // be remembered as a session miss while extensions are pending.
      final first = await lyrics.fetch('src:sub1', 's1', cancel: CancelToken());
      expect(first, isNull);
      expect(client.extensionsPending, isTrue);
      expect(lyrics.missedCount, 0);

      // After cooldown, probe succeeds and structured lyrics are fetched.
      allowProbe = true;
      clock = clock.add(const Duration(minutes: 2));
      final second = await lyrics.fetch(
        'src:sub1',
        's1',
        cancel: CancelToken(),
      );
      expect(client.extensionsPending, isFalse);
      expect(second?.text, '[00:01.000]Structured line');
      expect(second?.fromSidecar, isFalse);

      // Once negotiated, a genuinely empty track is remembered as a miss.
      final emptyAfterNegotiation = await lyrics.fetch(
        'src:sub1',
        's2',
        cancel: CancelToken(),
      );
      expect(emptyAfterNegotiation, isNull);
      expect(lyrics.missedCount, 1);
    });

    test('cooldown expiry during a legacy Subsonic lookup does not cache a session miss', () async {
      var allowProbe = false;
      var advanceClockOnSong = false;
      var clock = DateTime.utc(2026, 12, 17, 12, 0, 0);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((r) async {
        Future<void> ok(Map<String, Object?> data) async {
          r.response.headers.contentType = ContentType.json;
          r.response.write(
            jsonEncode({
              'subsonic-response': {
                'status': 'ok',
                'version': '1.16.1',
                ...data,
              },
            }),
          );
          await r.response.close();
        }

        if (r.uri.path.endsWith('getOpenSubsonicExtensions.view')) {
          if (!allowProbe) {
            r.response.statusCode = 503;
            await r.response.close();
            return;
          }
          await ok({
            'openSubsonicExtensions': [
              {
                'name': 'songLyrics',
                'versions': [1],
              },
            ],
          });
          return;
        }
        if (r.uri.path.endsWith('getSong.view')) {
          if (advanceClockOnSong) {
            advanceClockOnSong = false;
            clock = clock.add(const Duration(seconds: 2));
          }
          final id = r.uri.queryParameters['id'] ?? 's1';
          await ok({
            'song': {'id': id, 'artist': 'Artist', 'title': 'Track $id'},
          });
          return;
        }
        if (r.uri.path.endsWith('getLyrics.view')) {
          await ok({'lyrics': const <String, Object?>{}});
          return;
        }
        if (r.uri.path.endsWith('getLyricsBySongId.view')) {
          final id = r.uri.queryParameters['id'];
          if (id == 's1') {
            await ok({
              'lyricsList': {
                'structuredLyrics': [
                  {
                    'kind': 'main',
                    'synced': true,
                    'line': [
                      {'start': 1000, 'value': 'Structured line'},
                    ],
                  },
                ],
              },
            });
            return;
          }
          await ok({'lyricsList': const <String, Object?>{}});
          return;
        }
        r.response.statusCode = 404;
        await r.response.close();
      });

      final http = SourceHttpClient();
      addTearDown(http.close);
      final address = (SourceAddress.parse(
        'http://127.0.0.1:${server.port}/music',
      ) as Ok<SourceAddress, Object>).value;
      final client = SubsonicClient.restore(
        http,
        address,
        'u',
        {
          'auth': {
            'mode': 'token',
            's': '0123456789abcdef0123456789abcdef',
            't': 'abcdef0123456789abcdef0123456789',
          },
        },
        probeRetryCooldown: const Duration(minutes: 1),
        now: () => clock,
      );
      final provider = SubsonicProvider(client);
      final lyrics = CloudLyricsImpl(
        providerFor: (_) => provider,
        hasFileNames: (_) => false,
        reportAuthFailed: (_) {},
      );
      addTearDown(lyrics.dispose);

      // Establish a 1-minute cooldown after a transient probe failure.
      expect(
        await lyrics.fetch('src:sub1', 's0', cancel: CancelToken()),
        isNull,
      );
      expect(client.extensionsPending, isTrue);
      expect(lyrics.missedCount, 0);

      // Start lookup for s1 at second 59 (still in cooldown so structured
      // lyrics are skipped), then cross the 60 s cooldown boundary while
      // answering getSong so getLyrics negotiates songLyrics before returning
      // empty.
      allowProbe = true;
      advanceClockOnSong = true;
      clock = clock.add(const Duration(seconds: 59));
      final atBoundary = await lyrics.fetch(
        'src:sub1',
        's1',
        cancel: CancelToken(),
      );
      expect(atBoundary, isNull);
      expect(client.songLyrics, isTrue);
      expect(client.extensionsPending, isFalse);
      expect(lyrics.missedCount, 0);

      // Next lookup uses the negotiated structured endpoint and finds text.
      final next = await lyrics.fetch('src:sub1', 's1', cancel: CancelToken());
      expect(next?.text, '[00:01.000]Structured line');
      expect(next?.fromSidecar, isFalse);

      // A subsequent empty track started after negotiation is cached as a miss.
      expect(
        await lyrics.fetch('src:sub1', 's2', cancel: CancelToken()),
        isNull,
      );
      expect(lyrics.missedCount, 1);
    });

    test('WebDAV no-lrc sidecar is cached per song for the session from Depth-1 browse and 404 misses, and refreshes on re-browse', () async {
      final db = openTestDb();
      addTearDown(db.close);
      final davId = await addSource(
        db,
        kind: SourceKind.webdav,
        uid: 'src:dav-lrc-cache',
        name: 'NAS',
        root: 'https://dav.example',
      );
      await addMount(db, davId, root: 'https://dav.example');

      final fetched = <String>[];
      var lrcBody = '[00:01.00]Added later';
      var returnLrc = false;
      final provider = _FakeLyricsProvider((locator, _) async {
        fetched.add(locator);
        if (!returnLrc) {
          return const Err(
            SourceError(SourceErrorKind.notFound, statusCode: 404),
          );
        }
        return Ok(lrcBody);
      });
      final lyrics = CloudLyricsImpl(
        providerFor: (uid) => uid == 'src:dav-lrc-cache' ? provider : null,
        hasFileNames: (_) => true,
        reportAuthFailed: (_) {},
      );
      addTearDown(lyrics.dispose);

      final writer = BrowseTrackWriter(
        db,
        traitsOf: testTraitsOf,
        onNoWebDavLrc: lyrics.markMissed,
        onWebDavLrcUpdated: lyrics.clearMissed,
      );

      // 1. Depth-1 browse proved no .lrc exists -> session miss cached up front,
      //    so fetching lyrics for this track makes ZERO HTTP requests.
      final browsedIds = await writer.ensureTrack('src:dav-lrc-cache', [
        const CloudSongItem(
          accountUid: 'src:dav-lrc-cache',
          locator: 'Album/NoLrc.flac',
          relPath: 'Album/NoLrc.flac',
          revision: 'rev-a',
          lrcLocator: null,
          sidecarsListed: true,
        ),
      ]);
      final facts1 = await watchLyricsFacts(
        db,
        browsedIds.single,
        traitsOf: testTraitsOf,
      ).first;
      expect(facts1?.cloudItem?.locator, 'Album/NoLrc.lrc');
      expect(
        await lyrics.fetch(
          facts1!.cloudItem!.sourceUid,
          facts1.cloudItem!.locator,
          revision: facts1.cloudItem!.revision,
          cancel: CancelToken(),
        ),
        isNull,
      );
      expect(fetched, isEmpty);

      // 2. When a later re-browse discovers NoLrc.lrc, cache clears and lyrics load.
      returnLrc = true;
      await writer.ensureTrack('src:dav-lrc-cache', [
        const CloudSongItem(
          accountUid: 'src:dav-lrc-cache',
          locator: 'Album/NoLrc.flac',
          relPath: 'Album/NoLrc.flac',
          revision: 'rev-a',
          lrcLocator: 'Album/NoLrc.lrc',
          lrcRevision: 'lrc-rev-1',
          sidecarsListed: true,
        ),
      ]);
      final facts2 = await watchLyricsFacts(
        db,
        browsedIds.single,
        traitsOf: testTraitsOf,
      ).first;
      final loaded = await lyrics.fetch(
        facts2!.cloudItem!.sourceUid,
        facts2.cloudItem!.locator,
        revision: facts2.cloudItem!.revision,
        cancel: CancelToken(),
      );
      expect(loaded?.text, '[00:01.00]Added later');
      expect(fetched, ['Album/NoLrc.lrc']);

      // 3. An unbrowsed remote WebDAV row whose derived .lrc 404s makes only
      //    one request for the session.
      returnLrc = false;
      final legacyId = TrackId(
        await addTrack(
          db,
          davId,
          locator: 'Legacy/Song.flac',
          status: TrackStatus.remote,
        ),
      );
      final legacyFacts = await watchLyricsFacts(
        db,
        legacyId,
        traitsOf: testTraitsOf,
      ).first;
      expect(
        await lyrics.fetch(
          legacyFacts!.cloudItem!.sourceUid,
          legacyFacts.cloudItem!.locator,
          revision: legacyFacts.cloudItem!.revision,
          cancel: CancelToken(),
        ),
        isNull,
      );
      expect(
        await lyrics.fetch(
          legacyFacts.cloudItem!.sourceUid,
          legacyFacts.cloudItem!.locator,
          revision: legacyFacts.cloudItem!.revision,
          cancel: CancelToken(),
        ),
        isNull,
      );
      expect(
        fetched.where((l) => l == 'Legacy/Song.lrc').toList(),
        hasLength(1),
      );
    });
  });
}
