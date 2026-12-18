import 'dart:collection';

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
import 'webdav_generic_listing.dart';

/// The runner already checked all supplied roots before opening this stream.
abstract interface class DavProbedState implements DavBranchState {
  void recordSidecar(RemoteEntry entry);
}

/// Optional engine hooks. Returning true certifies that all existing tracks
/// under this branch are present and have been marked seen for this generation.
abstract interface class DavBranchState implements ScanStateReader {
  Future<bool> retainPresentTree(String key, int gen);

  /// Null if this directory's children cannot be reconstructed on resume.
  Future<List<String>?> listedChildren(String key, int gen);
}

Stream<ScanBatch> davBreadthFirst(
  WebDavClient client,
  String root,
  int gen,
  ScanCapabilities caps,
  CancelToken cancel,
  ScanStateReader state,
  SidecarSink? sidecar, {
  required bool changes,
  required bool resume,
  bool loggedLimit = false,
}) async* {
  final pending = Queue.of([(root, 0)]);
  final visited = <String>{};
  var complete = true;
  while (pending.isNotEmpty) {
    final group = <({String key, int level})>[];
    while (group.length < 4 && pending.isNotEmpty) {
      final (key, level) = pending.removeFirst();
      if (!visited.add(key)) continue;
      if (level > 32) {
        if (!loggedLimit) logDavLimit();
        loggedLimit = true;
        complete = false;
        continue;
      }
      if (resume &&
          state is DavBranchState &&
          (await state.readNode(key))?.gen == gen) {
        final children = await state.listedChildren(key, gen);
        if (children != null) {
          for (final child in children) {
            if (folderKeyOf(child) != key) {
              complete = false;
              continue;
            }
            pending.add((child, level + 1));
          }
          continue;
        }
      }
      group.add((key: key, level: level));
    }
    final pages = await Future.wait(
      group.map((p) => webDavDepth1(client, p.key, caps, cancel)),
    );
    for (final (i, page) in pages.indexed) {
      if (!page.complete) {
        if (!loggedLimit) logDavLimit();
        loggedLimit = true;
        complete = false;
        continue;
      }
      final entries = <RemoteEntry>[];
      for (final item in page.children) {
        if (!scanKey(item.entry.name)) continue;
        if (!item.folder) {
          collectDavFile(item, entries, sidecar);
          continue;
        }
        if (changes &&
            state is DavBranchState &&
            item.entry.etag != null &&
            (await state.readNode(item.key))?.etag == item.entry.etag &&
            await state.retainPresentTree(item.key, gen)) {
          continue;
        }
        pending.add((item.key, group[i].level + 1));
      }
      yield ScanBatch(
        entries: entries,
        nodes: [
          ScanNode(key: page.self.key, gen: gen, etag: page.self.entry.etag),
        ],
      );
    }
  }
  if (complete) yield ScanBatch(completeScope: LibraryFolders([root]));
}
