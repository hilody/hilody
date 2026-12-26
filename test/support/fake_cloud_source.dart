import 'dart:async';
import 'dart:math' show max, min;
import 'dart:typed_data';

import 'package:hilody/hilody.dart' show CloudSourceEntry, ProFeature;
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_source_api/testing.dart';
import 'package:hilody_ui/hilody_ui.dart';

import 'fake_cloud_account_page.dart';

/// What the fake source talks to, and what it saw.
class FakeCloudServer {
  final identity = 'fake-77';

  /// Locator → bytes.
  final files = <String, List<int>>{};

  /// Locator → what a refresh answers.
  final songs = <String, CloudSongItem>{};

  /// Cover ref → image bytes.
  final covers = <String, Uint8List>{};

  /// Album id → what browsing answers.
  final albums = <String, CloudAlbumDetail>{};

  /// Locator → lyrics text.
  final lyrics = <String, String>{};
  int opened = 0, closed = 0, coverAsks = 0;
  final requests = <CloudOpenRequest>[];

  /// The tokens [FakeLoginSource] was asked to end, in order.
  final signedOut = <String>[];

  /// Tokens its `connect` refuses.
  final dead = <String>{};

  /// Run inside its `signOut`, with what that provider was opened with.
  Future<void> Function(CloudOpenRequest request)? onSignOut;

  /// Its `connect` and its `close` wait for these.
  Future<void>? holdConnect, holdClose;
}

/// A source without an address: the sign-in alone tells who the account is.
class FakeCloudSource implements CloudSource {
  FakeCloudSource(this.server);
  final FakeCloudServer server;

  @override
  String get kind => 'fake-cloud';

  @override
  CloudSourceTraits get traits => const CloudSourceTraits(
    browseView: CloudBrowseView.library,
    savesCollections: false,
    scansIntoLibrary: false,
    hasFileNames: false,
    refreshesSongs: true,
    loginInKeyring: false,
    songsDirectlyInFolder: false,
  );

  @override
  Result<String, SourceAddressError> normalizeRoot(String input) =>
      const Ok('');

  @override
  bool sameServer(String rootA, String rootB) => true;

  @override
  StorageProvider open(CloudOpenRequest request) {
    server.requests.add(request);
    server.opened++;
    return _FakeProvider(server, request);
  }

  @override
  Object? browse(StorageProvider provider, String accountUid) {
    Future<Result<BrowsePage<CloudAlbumCard>, SourceError>> page() async =>
        Ok(BrowsePage(items: [for (final a in server.albums.values) a.album]));
    return FakeCloudBrowse(
      onNewest: (_, _) => page(),
      onAlbums: (_, _) => page(),
      onAlbum: (id, _) async => switch (server.albums[id]) {
        final album? => Ok(album),
        null => const Err(SourceError(SourceErrorKind.notFound)),
      },
      onCover: (ref, _, _) async {
        server.coverAsks++;
        return Ok(server.covers[ref]);
      },
    );
  }
}

/// A source of folders that scans. A locator is `chat/message/name.mp3`; the
/// message stays when a file is renamed.
class FakeFolderSource implements CloudSource {
  FakeFolderSource(this.server);
  final FakeCloudServer server;

  @override
  String get kind => 'fake-folder';

  @override
  CloudSourceTraits get traits => const CloudSourceTraits(
    browseView: CloudBrowseView.folder,
    savesCollections: false,
    scansIntoLibrary: true,
    hasFileNames: true,
    refreshesSongs: false,
    loginInKeyring: false,
    songsDirectlyInFolder: false,
  );

  @override
  Result<String, SourceAddressError> normalizeRoot(String input) =>
      const Ok('');

  @override
  bool sameServer(String rootA, String rootB) => true;

  @override
  StorageProvider open(CloudOpenRequest request) {
    server.requests.add(request);
    server.opened++;
    return _FolderProvider(server, request);
  }

  @override
  Object? browse(StorageProvider provider, String accountUid) =>
      FakeCloudBrowse(
        onLevel: (folderId, _, _) async => Ok(
          FolderBrowsePage(
            folders: _folders(server, folderId),
            files: [
              for (final locator in server.files.keys)
                if (_parent(locator) == (folderId ?? ''))
                  CloudSongItem(
                    accountUid: accountUid,
                    locator: locator,
                    relPath: locator,
                    revision: '${server.files[locator]!.length}',
                  ),
            ],
          ),
        ),
      );
}

String _parent(String locator) =>
    locator.substring(0, max(locator.lastIndexOf('/'), 0));

bool _under(String locator, String folder) =>
    folder.isEmpty || locator.startsWith('$folder/');

/// The immediate child folders of [folderId] (null = the root).
List<CloudFolder> _folders(FakeCloudServer server, String? folderId) {
  final prefix = folderId == null ? '' : '$folderId/';
  final names = {
    for (final locator in server.files.keys)
      if (locator.startsWith(prefix) &&
          locator.substring(prefix.length).contains('/'))
        locator.substring(prefix.length).split('/').first,
  };
  return [for (final n in names) CloudFolder(id: '$prefix$n', name: n)];
}

const _codes = ['code-1', 'code-2'];

abstract class _BaseProvider implements StorageProvider, ClosableProvider {
  _BaseProvider(this.server, this.request);
  final FakeCloudServer server;
  final CloudOpenRequest request;
  bool _closed = false;

  SourceError? get _refused => request.accountUid == null
      ? const SourceError(SourceErrorKind.protocol)
      : _closed
      ? const SourceError(SourceErrorKind.cancelled)
      : null;

  @override
  Future<Result<ConnectionResult, SourceError>> connect({
    required CancelToken cancel,
  }) async {
    final stored = request.storedAuth?['token'];
    final code =
        request.password ??
        (stored is String ? stored.replaceFirst('token-', '') : null);
    if (!_codes.contains(code)) {
      return const Err(SourceError(SourceErrorKind.authFailed));
    }
    return Ok(
      ConnectionResult(
        auth: {'token': 'token-$code'},
        account: server.identity,
      ),
    );
  }

  @override
  Future<Result<SourceStreamResponse, SourceError>> openRange(
    String locator, {
    required int start,
    int? endInclusive,
    SourcePriority priority = SourcePriority.playback,
    required CancelToken cancel,
  }) async {
    if (_refused case final error?) return Err(error);
    final bytes = server.files[locator];
    if (bytes == null) {
      return const Err(SourceError(SourceErrorKind.notFound, trackGone: true));
    }
    if (start >= bytes.length) {
      return const Err(SourceError(SourceErrorKind.protocol, statusCode: 416));
    }
    final last = min(endInclusive ?? bytes.length - 1, bytes.length - 1);
    final body = bytes.sublist(start, last + 1);
    return Ok(
      SourceStreamResponse(
        status: 206,
        headers: {
          'content-range': 'bytes $start-$last/${bytes.length}',
          'content-length': '${body.length}',
        },
        body: Stream.value(body),
        close: () {},
      ),
    );
  }

  @override
  Future<Result<Uint8List?, SourceError>> fetchCover(
    String locator, {
    required CancelToken cancel,
  }) async {
    server.coverAsks++;
    return _answer(server.covers[locator]);
  }

  @override
  Future<Result<String?, SourceError>> fetchLyrics(
    String locator, {
    required CancelToken cancel,
  }) async => _answer(server.lyrics[locator]);

  @override
  Future<Result<CloudFolderPage, SourceError>> browseFolders(
    String? folderId, {
    String? pageToken,
    required CancelToken cancel,
  }) async => _answer(const CloudFolderPage(folders: []));

  Result<T, SourceError> _answer<T>(T value) {
    if (_refused case final error?) return Err(error);
    return Ok(value);
  }

  /// Counts every call, so a second close is visible.
  @override
  Future<void> close() async {
    _closed = true;
    server.closed++;
  }
}

class _FakeProvider extends _BaseProvider implements SongRefreshProvider {
  _FakeProvider(super.server, super.request);

  @override
  Future<Result<CloudSongItem, SourceError>> fetchSong(
    String locator, {
    required CancelToken cancel,
  }) async {
    if (_refused case final error?) return Err(error);
    final song = server.songs[locator];
    if (song == null) {
      return const Err(SourceError(SourceErrorKind.notFound, trackGone: true));
    }
    return Ok(song);
  }
}

/// Lists [FakeCloudServer.files]; no range reader, so tags are read by
/// fetching the file.
class _FolderProvider extends _BaseProvider implements RemoteScanProvider {
  _FolderProvider(super.server, super.request);

  @override
  Future<Result<CloudFolderPage, SourceError>> browseFolders(
    String? folderId, {
    String? pageToken,
    required CancelToken cancel,
  }) async => _answer(CloudFolderPage(folders: _folders(server, folderId)));

  @override
  void beginScan(ScanCapabilities? stored, {required bool full}) {}

  @override
  Future<Result<ScanProbe, SourceError>> probe(
    String folderKey, {
    required CancelToken cancel,
  }) async {
    if (!server.files.keys.any((l) => _under(l, folderKey))) {
      return const Err(SourceError(SourceErrorKind.notFound));
    }
    return _answer(
      const ScanProbe(
        caps: ScanCapabilities(
          listingMode: ListingMode.propfindDepth1,
          changeSignal: ChangeSignal.none,
          moveKey: MoveKey.fileId,
          childCounts: false,
          gzip: false,
          rangeReads: true,
        ),
      ),
    );
  }

  @override
  Stream<ScanBatch> listAll(
    LibraryFolders scope, {
    ScanCursor? resume,
    required ScanStateReader state,
    required CancelToken cancel,
  }) async* {
    for (final key in scope.keys) {
      yield ScanBatch(
        entries: [
          for (final e in server.files.entries)
            if (_under(e.key, key))
              RemoteEntry(
                locator: e.key,
                name: e.key.split('/').last,
                size: e.value.length,
                etag: '${e.value.length}',
                fileId: _parent(e.key).split('/').last,
                modifiedAt: DateTime.utc(2026),
              ),
        ],
        completeScope: LibraryFolders([key]),
      );
    }
  }

  @override
  Stream<ScanBatch> listChanges(
    LibraryFolders scope,
    ScanCursor cursor, {
    required ScanStateReader state,
    required CancelToken cancel,
  }) => listAll(scope, state: state, cancel: cancel);
}

CloudSourceEntry fakeCloudEntry(
  FakeCloudServer server, {
  ProFeature? requiredFeature,
}) => CloudSourceEntry(
  source: FakeCloudSource(server),
  name: (_) => 'Fake cloud',
  shortName: (_) => 'Fake',
  icon: KIcons.placeholder,
  hint: (_) => 'Fake cloud',
  emptyText: (_) => 'No account',
  accountPage: (_, {uid, prefill, setupPath}) =>
      FakeAccountPage(kind: 'fake-cloud', uid: uid),
  requiredFeature: requiredFeature,
);

CloudSourceEntry fakeFolderEntry(FakeCloudServer server) => CloudSourceEntry(
  source: FakeFolderSource(server),
  name: (_) => 'Fake folder',
  shortName: (_) => 'Folder',
  icon: KIcons.placeholder,
  hint: (_) => 'Fake folder',
  emptyText: (_) => 'No folder account',
  accountPage: (_, {uid, prefill, setupPath}) =>
      FakeAccountPage(kind: 'fake-folder', uid: uid),
);

/// A [FakeCloudSource] that keeps its login in the keyring, as
/// `{'token': ..., 'who': ...}`, and can end its session.
class FakeLoginSource extends FakeCloudSource {
  FakeLoginSource(super.server);

  @override
  String get kind => 'fake-login';

  @override
  CloudSourceTraits get traits => const CloudSourceTraits(
    browseView: CloudBrowseView.library,
    savesCollections: false,
    scansIntoLibrary: false,
    hasFileNames: false,
    refreshesSongs: true,
    loginInKeyring: true,
    songsDirectlyInFolder: false,
  );

  @override
  StorageProvider open(CloudOpenRequest request) {
    server.requests.add(request);
    server.opened++;
    return _LoginProvider(server, request);
  }
}

class _LoginProvider extends _FakeProvider implements SignOutProvider {
  _LoginProvider(super.server, super.request);

  @override
  Future<Result<ConnectionResult, SourceError>> connect({
    required CancelToken cancel,
  }) async {
    await server.holdConnect;
    final auth = request.storedAuth ?? await request.login?.read();
    final token = auth?['token'];
    if (auth == null || server.dead.contains(token)) {
      return const Err(SourceError(SourceErrorKind.authFailed));
    }
    return Ok(ConnectionResult(auth: auth, account: auth['who']! as String));
  }

  @override
  Future<Result<void, SourceError>> signOut({
    required CancelToken cancel,
  }) async {
    final auth = request.storedAuth ?? await request.login?.read();
    await server.onSignOut?.call(request);
    server.signedOut.add(auth?['token'] as String? ?? '');
    return const Ok(null);
  }

  @override
  Future<void> close() async {
    await server.holdClose;
    await super.close();
  }
}

CloudSourceEntry fakeLoginEntry(
  FakeCloudServer server, {
  ProFeature? requiredFeature,
}) => CloudSourceEntry(
  source: FakeLoginSource(server),
  name: (_) => 'Fake login',
  shortName: (_) => 'Login',
  icon: KIcons.placeholder,
  hint: (_) => 'Fake login',
  emptyText: (_) => 'No login account',
  accountPage: (_, {uid, prefill, setupPath}) =>
      FakeAccountPage(kind: 'fake-login', uid: uid),
  requiredFeature: requiredFeature,
);
