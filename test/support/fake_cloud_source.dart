import 'dart:async';
import 'dart:math' show min;
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:hilody/src/extension/domain/license.dart';
import 'package:hilody/src/extension/state/registry_entries.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_ui/hilody_ui.dart';

/// What the fake source talks to, and what it saw.
class FakeCloudServer {
  final identity = 'fake-77';

  /// Locator → bytes.
  final files = <String, List<int>>{};

  /// Locator → what a refresh answers.
  final songs = <String, CloudSongItem>{};

  /// Cover ref → image bytes.
  final covers = <String, Uint8List>{};
  int opened = 0, closed = 0;
  final requests = <CloudOpenRequest>[];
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
  Object? browse(StorageProvider provider, String accountUid) => null;
}

const _codes = ['code-1', 'code-2'];

class _FakeProvider
    implements StorageProvider, SongRefreshProvider, ClosableProvider {
  _FakeProvider(this.server, this.request);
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
  }) async => _answer(server.covers[locator]);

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

  @override
  Future<Result<String?, SourceError>> fetchLyrics(
    String locator, {
    required CancelToken cancel,
  }) async => _answer(null);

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
  accountPage: (_, {uid, prefill, setupPath}) => const SizedBox.shrink(),
  requiredFeature: requiredFeature,
);
