import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/data/cloud/cloud_connections.dart';
import 'package:hilody/src/storage/data/subsonic/subsonic_source.dart';
import 'package:hilody/src/storage/data/webdav/webdav_source.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_source_api/net.dart';

/// Connections whose sources are the real Subsonic and WebDAV ones, except
/// that [open] builds the provider.
CloudConnections testCloudConnections(
  StorageProvider Function(String kind, CloudOpenRequest request) open, {
  SourceHttpClient? http,
}) {
  final SourceHttpClient client;
  if (http == null) {
    client = SourceHttpClient();
    addTearDown(client.close);
  } else {
    client = http;
  }
  final sources = <CloudSource>[
    _TestSource(const SubsonicSource(), open),
    _TestSource(const WebDavSource(), open),
  ];
  return CloudConnections(
    http: client,
    sourceOf: (kind) => sources.where((s) => s.kind == kind).firstOrNull,
    blockOf: (_) => null,
  );
}

final class _TestSource implements CloudSource {
  _TestSource(this.real, this.build);
  final CloudSource real;
  final StorageProvider Function(String kind, CloudOpenRequest request) build;

  @override
  String get kind => real.kind;
  @override
  CloudSourceTraits get traits => real.traits;
  @override
  Result<String, SourceAddressError> normalizeRoot(String input) =>
      real.normalizeRoot(input);
  @override
  bool sameServer(String rootA, String rootB) => real.sameServer(rootA, rootB);
  @override
  Object? browse(StorageProvider provider, String accountUid) =>
      real.browse(provider, accountUid);

  /// Old fakes often do not match the traits of the source they stand in for.
  @override
  StorageProvider open(CloudOpenRequest request) {
    // Like the real sources: a stored root that is no address is refused.
    if (SourceAddress.parse(request.root ?? '') case Err(:final error)) {
      throw ArgumentError(error.name);
    }
    final provider = build(kind, request);
    if (traits.scansIntoLibrary == (provider is RemoteScanProvider) &&
        traits.refreshesSongs == (provider is SongRefreshProvider)) {
      return provider;
    }
    if (traits.scansIntoLibrary) return _Scanning(provider);
    return traits.refreshesSongs ? _Refreshing(provider) : _Plain(provider);
  }
}

/// The traits of the real Subsonic and WebDAV sources; null for other kinds.
CloudSourceTraits? testTraitsOf(String kind) => const <CloudSource>[
  SubsonicSource(),
  WebDavSource(),
].where((s) => s.kind == kind).firstOrNull?.traits;

class _Plain implements StorageProvider {
  _Plain(this.inner);
  final StorageProvider inner;

  @override
  Future<Result<ConnectionResult, SourceError>> connect({
    required CancelToken cancel,
  }) => inner.connect(cancel: cancel);

  @override
  Future<Result<SourceStreamResponse, SourceError>> openRange(
    String locator, {
    required int start,
    int? endInclusive,
    SourcePriority priority = SourcePriority.playback,
    required CancelToken cancel,
  }) => inner.openRange(
    locator,
    start: start,
    endInclusive: endInclusive,
    priority: priority,
    cancel: cancel,
  );

  @override
  Future<Result<Uint8List?, SourceError>> fetchCover(
    String locator, {
    required CancelToken cancel,
  }) => inner.fetchCover(locator, cancel: cancel);

  @override
  Future<Result<String?, SourceError>> fetchLyrics(
    String locator, {
    required CancelToken cancel,
  }) => inner.fetchLyrics(locator, cancel: cancel);

  @override
  Future<Result<CloudFolderPage, SourceError>> browseFolders(
    String? folderId, {
    String? pageToken,
    required CancelToken cancel,
  }) => inner.browseFolders(folderId, pageToken: pageToken, cancel: cancel);
}

/// Declares the scan interface only: a test whose WebDAV fake does not scan
/// never reaches these calls.
class _Scanning extends _Plain implements RemoteScanProvider {
  _Scanning(super.inner);

  @override
  Never noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('This fake does not scan');
}

/// Declares the song refresh interface only, like [_Scanning].
class _Refreshing extends _Plain implements SongRefreshProvider {
  _Refreshing(super.inner);

  @override
  Never noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('This fake does not refresh songs');
}
