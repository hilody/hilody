import 'dart:convert';
import 'dart:typed_data';

import '../../../foundation/async/cancel_token.dart';
import '../../../foundation/result.dart';
import '../../domain/cloud/cloud_folder.dart';
import '../../domain/cloud/connection_result.dart';
import '../../domain/cloud/remote_scan_provider.dart';
import '../../domain/cloud/remote_entry.dart';
import '../../domain/cloud/scan_batch.dart';
import '../../domain/cloud/scan_capabilities.dart';
import '../../domain/cloud/scan_cursor.dart';
import '../../domain/cloud/scan_probe.dart';
import '../../domain/cloud/scan_scope.dart';
import '../../domain/cloud/scan_state_reader.dart';
import '../../domain/cloud/source_error.dart';
import '../../domain/cloud/storage_provider.dart';
import '../../domain/net/source_http_types.dart';
import '../../domain/net/source_priority.dart';
import 'propfind_parser.dart';
import 'webdav_caps_probe.dart';
import 'webdav_client.dart';
import 'webdav_depth1.dart';
import 'webdav_generic_listing.dart';
import 'webdav_tree_listing.dart';

Future<Result<T, SourceError>> _result<T>(Future<T> Function() run) async {
  try {
    return Ok(await run());
  } on SourceError catch (e) {
    return Err(e);
  } on FormatException {
    return const Err(SourceError(SourceErrorKind.protocol));
  }
}

final class WebDavProvider implements StorageProvider, RemoteScanProvider {
  WebDavProvider(this.client, {this.sidecar});
  final WebDavClient client;
  SidecarSink? sidecar;
  ScanCapabilities? _caps;

  ScanCapabilities? _fallback;

  void beginScan(ScanCapabilities? stored, {required bool full}) {
    _fallback = stored;
    _caps = full ? null : stored;
  }

  Future<ScanCapabilities> capabilities(
    CancelToken cancel, {
    ScanCapabilities? stored,
    DavItem? knownRoot,
  }) async => _caps ??=
      stored ??
      await measureDav(
        client,
        cancel,
        knownRoot: knownRoot,
        fallback: _fallback,
      );

  @override
  Future<Result<ConnectionResult, SourceError>> connect({
    required CancelToken cancel,
  }) => _result(() async {
    try {
      _caps = await measureDav(client, cancel);
    } on SourceError catch (e) {
      if (e.kind == SourceErrorKind.protocol ||
          e.kind == SourceErrorKind.notFound) {
        throw SourceError(
          SourceErrorKind.notThisProtocol,
          statusCode: e.statusCode,
        );
      }
      rethrow;
    }
    return ConnectionResult(auth: client.credentials);
  });

  @override
  Future<Result<ScanProbe, SourceError>> probe(
    String folderKey, {
    required CancelToken cancel,
  }) => _result(() async {
    final items = await client
        .propfind(folderKey, '0', cancel, caps: _caps)
        .take(2)
        .toList();
    if (items.length != 1 || items.first.key != folderKey) throw invalidDav;
    final item = items.single;
    return ScanProbe(
      caps: await capabilities(
        cancel,
        knownRoot: folderKey.isEmpty ? item : null,
      ),
      rootEtag: item.entry.etag,
    );
  });

  @override
  Future<Result<CloudFolderPage, SourceError>> browseFolders(
    String? folderId, {
    String? pageToken,
    required CancelToken cancel,
  }) => _result(() async {
    final page = await webDavDepth1(
      client,
      folderId ?? '',
      _caps,
      cancel,
      priority: SourcePriority.interactive,
    );
    if (!page.complete) throw invalidDav;
    final counts = _caps?.childCounts ?? true;
    final folders = [
      for (final i in page.children)
        if (i.folder)
          CloudFolder(
            id: i.key,
            name: i.entry.name,
            folderCount: counts ? i.folderCount : null,
            fileCount: counts ? i.fileCount : null,
          ),
    ]..sort((a, b) => a.name.compareTo(b.name));
    return CloudFolderPage(folders: folders);
  });

  @override
  Future<Result<SourceStreamResponse, SourceError>> openRange(
    String locator, {
    required int start,
    int? endInclusive,
    SourcePriority priority = SourcePriority.playback,
    required CancelToken cancel,
  }) => _result(() async {
    if (start < 0 || endInclusive != null && endInclusive < start) {
      throw invalidDav;
    }
    return client.get(
      locator,
      cancel,
      range: 'bytes=$start-${endInclusive ?? ''}',
      priority: priority,
    );
  });

  @override
  Future<Result<Uint8List?, SourceError>> fetchCover(
    String locator, {
    required CancelToken cancel,
  }) => _result(() => client.bytes(locator, 32 * 1024 * 1024, cancel));
  @override
  Future<Result<String?, SourceError>> fetchLyrics(
    String locator, {
    required CancelToken cancel,
  }) => _result(() async {
    final bytes = await client.bytes(locator, 1024 * 1024, cancel);
    if (bytes.length >= 2) {
      final data = ByteData.sublistView(bytes);
      final bom = data.getUint16(0);
      if (bom == 0xfffe || bom == 0xfeff) {
        final order = bom == 0xfffe ? Endian.little : Endian.big;
        return String.fromCharCodes([
          for (var i = 2; i + 1 < bytes.length; i += 2)
            data.getUint16(i, order),
        ]);
      }
    }
    try {
      return utf8.decode(bytes);
    } on FormatException {
      return latin1.decode(bytes);
    }
  });

  @override
  Stream<ScanBatch> listAll(
    LibraryFolders scope, {
    ScanCursor? resume,
    required ScanStateReader state,
    required CancelToken cancel,
  }) => _list(scope, resume, state, cancel, full: true);
  @override
  Stream<ScanBatch> listChanges(
    LibraryFolders scope,
    ScanCursor cursor, {
    required ScanStateReader state,
    required CancelToken cancel,
  }) => _list(scope, cursor, state, cancel, full: false);

  Stream<ScanBatch> _list(
    LibraryFolders scope,
    ScanCursor? previous,
    ScanStateReader state,
    CancelToken cancel, {
    required bool full,
  }) async* {
    if (scope.keys.isEmpty) return;
    final caps = _caps ?? previous?.caps ?? await measureDav(client, cancel);
    _caps = caps;
    final tree = caps.changeSignal == ChangeSignal.treeEtag;
    void collect(RemoteEntry entry) {
      if (state is DavProbedState) state.recordSidecar(entry);
      sidecar?.call(entry);
    }

    final folders = {
      for (final key in scope.keys) key: ?previous?.folders[key],
    };
    for (final root in scope.keys) {
      final old = folders[root];
      final changes = tree && !full && old != null;
      if (changes && state is! DavProbedState) {
        final check = await probe(root, cancel: cancel);
        if (check case Err(:final error)) {
          if (error.kind != SourceErrorKind.notFound) throw error;
          folders.remove(root);
          yield ScanBatch(
            cursor: ScanCursor(caps: caps, folders: folders),
            completeScope: LibraryFolders([root]),
          );
          continue;
        }
        if (check case Ok(:final value)
            when value.unchangedSince(old.rootEtag)) {
          continue;
        }
      }
      final gen = full && old != null
          ? old.gen
          : (old?.gen ?? (await state.readNode(root))?.gen ?? 0) + 1;
      Stream<ScanBatch> walk() async* {
        var fallback = false;
        if (!tree && caps.listingMode == ListingMode.propfindInfinity) {
          try {
            await for (final page in davInfinity(
              client,
              root,
              gen,
              caps,
              cancel,
              collect,
            )) {
              yield page;
            }
            return;
          } on DavLimit {
            logDavLimit();
            fallback = true;
          }
        }
        yield* davBreadthFirst(
          client,
          root,
          gen,
          caps,
          cancel,
          state,
          collect,
          changes: changes,
          resume: full && old != null,
          loggedLimit: fallback,
        );
      }

      String? etag;
      await for (final batch in walk()) {
        for (final node in batch.nodes) {
          if (node.key == root) etag = node.etag;
        }
        if (batch.completeScope == null) {
          yield batch;
          continue;
        }
        folders[root] = FolderCursor(
          gen: gen,
          rootEtag: etag,
          fullAt: changes ? old.fullAt : DateTime.now().toUtc(),
        );
        yield ScanBatch(
          entries: batch.entries,
          nodes: batch.nodes,
          cursor: ScanCursor(caps: caps, folders: folders),
          completeScope: batch.completeScope,
        );
      }
    }
  }
}
