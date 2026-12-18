import '../../../foundation/async/cancel_token.dart';
import '../../../foundation/path/posix_path.dart';
import '../../domain/cloud/remote_entry.dart';
import '../../domain/cloud/scan_batch.dart';
import '../../domain/cloud/scan_capabilities.dart';
import '../../domain/cloud/scan_scope.dart';
import '../../domain/cloud/scan_state_reader.dart';
import 'propfind_parser.dart';
import 'webdav_client.dart';
import 'webdav_depth1.dart';

typedef SidecarSink = void Function(RemoteEntry entry);

void collectDavFile(
  DavItem item,
  List<RemoteEntry> entries,
  SidecarSink? sidecar,
) {
  if (audioKey(item.key)) {
    entries.add(item.entry);
  } else if (RegExp(
    r'\.(lrc|jpg|jpeg|png)$',
    caseSensitive: false,
  ).hasMatch(item.key)) {
    sidecar?.call(item.entry);
  }
}

Stream<ScanBatch> davInfinity(
  WebDavClient client,
  String root,
  int gen,
  ScanCapabilities caps,
  CancelToken cancel,
  SidecarSink? sidecar,
) async* {
  final counts = <String, int>{};
  final prefix = root.isEmpty ? '' : '$root/';
  var entries = <RemoteEntry>[], nodes = <ScanNode>[];
  var found = false;
  await for (final item in client.propfind(
    root,
    'infinity',
    cancel,
    caps: caps,
  )) {
    if (item.key == root) {
      if (!item.folder) throw invalidDav;
      found = true;
    } else {
      if (!item.key.startsWith(prefix)) continue;
      final path = item.key.substring(prefix.length);
      final count = counts.update(
        folderKeyOf(item.key),
        (n) => n + 1,
        ifAbsent: () => 1,
      );
      if (count >= maxDavChildren || path.split('/').length > 32) {
        throw const DavLimit();
      }
      if (!scanKey(path)) continue;
    }
    if (item.folder) {
      nodes.add(ScanNode(key: item.key, gen: gen, etag: item.entry.etag));
    } else {
      collectDavFile(item, entries, sidecar);
    }
    if (entries.length + nodes.length >= 256) {
      yield ScanBatch(entries: entries, nodes: nodes);
      entries = [];
      nodes = [];
    }
  }
  if (!found) throw invalidDav;
  yield ScanBatch(
    entries: entries,
    nodes: nodes,
    completeScope: LibraryFolders([root]),
  );
}
