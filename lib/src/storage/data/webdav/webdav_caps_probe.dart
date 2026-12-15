import 'dart:collection';

import '../../../foundation/async/cancel_token.dart';
import '../../domain/cloud/scan_capabilities.dart';
import '../../domain/cloud/source_error.dart';
import 'propfind_parser.dart';
import 'webdav_client.dart';
import 'webdav_depth1.dart';

ScanCapabilities davCapabilities(
  DavItem item, {
  bool infinity = false,
  bool gzip = false,
  bool range = false,
  bool fileEtag = false,
}) {
  final fileId = item.entry.fileId != null;
  return ScanCapabilities(
    listingMode: infinity
        ? ListingMode.propfindInfinity
        : ListingMode.propfindDepth1,
    changeSignal: fileId && item.folder && item.entry.etag != null
        ? ChangeSignal.treeEtag
        : ChangeSignal.none,
    moveKey: fileId
        ? MoveKey.fileId
        : fileEtag
        ? MoveKey.sizeEtag
        : MoveKey.none,
    childCounts: item.folderCount != null || item.fileCount != null,
    gzip: gzip,
    rangeReads: range,
  );
}

Future<ScanCapabilities> measureDav(
  WebDavClient client,
  CancelToken cancel, {
  DavItem? knownRoot,
  ScanCapabilities? fallback,
}) async {
  try {
    return await _measure(client, cancel, knownRoot, fallback != null);
  } on SourceError catch (e) {
    if (fallback != null &&
        (e.kind == SourceErrorKind.timeout ||
            e.statusCode != null && e.statusCode! ~/ 100 == 5)) {
      return fallback;
    }
    rethrow;
  }
}

Future<ScanCapabilities> _measure(
  WebDavClient client,
  CancelToken cancel,
  DavItem? knownRoot,
  bool refreshing,
) async {
  bool optional(SourceError e) =>
      e.statusCode != null &&
      e.statusCode != 401 &&
      !(refreshing && e.statusCode! ~/ 100 == 5);
  var gzip = false, infinity = true, fileEtag = false;
  void record(bool compressed) => gzip = gzip || compressed;
  final roots = knownRoot != null
      ? [knownRoot]
      : await client.propfind('', '0', cancel, onGzip: record).take(2).toList();
  if (roots.length != 1 || roots.single.key != '' || !roots.single.folder) {
    throw invalidDav;
  }
  final root = roots.single;
  final caps = davCapabilities(root);
  String? sample;
  void inspect(DavItem item) {
    if (!item.folder && audioKey(item.key)) {
      fileEtag |= item.entry.etag != null;
      sample ??= item.key;
    }
  }

  try {
    await for (final item in client.propfind(
      '',
      'infinity',
      cancel,
      caps: caps,
      onGzip: record,
    )) {
      inspect(item);
      if (sample != null) break;
    }
  } on DavLimit {
    logDavLimit();
    infinity = false;
  } on SourceError catch (e) {
    if (!optional(e)) {
      rethrow;
    }
    infinity = false;
  }
  if (!infinity) {
    final queue = Queue.of(['']);
    while (sample == null && queue.isNotEmpty) {
      final page = await webDavDepth1(
        client,
        queue.removeFirst(),
        caps,
        cancel,
        onGzip: record,
      );
      for (final item in page.children) {
        inspect(item);
        if (item.folder &&
            scanKey(item.key) &&
            item.key.split('/').length < 32) {
          queue.add(item.key);
        }
      }
    }
  }
  var range = false;
  if (sample != null) {
    try {
      final r = await client.get(sample!, cancel, range: 'bytes=0-0');
      range = r.status == 206;
      r.close();
    } on SourceError catch (e) {
      if (!optional(e)) rethrow;
    }
  }
  return davCapabilities(
    root,
    infinity: infinity,
    gzip: gzip,
    range: range,
    fileEtag: fileEtag,
  );
}
