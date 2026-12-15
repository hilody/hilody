import 'dart:io';

import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

import '../../domain/local_audio_catalog.dart';
import 'audio_tree_walk.dart';
import 'walk_isolate.dart';

/// The part of a [LocalAudioCatalog] that reads the file system itself: a
/// `dart:io` walk on a killable isolate. There is no media index.
abstract class FileTreeAudioCatalog
    with NoFolderAccess
    implements LocalAudioCatalog {
  FileTreeAudioCatalog({WalkIsolateRunner? runner})
    : _runner = runner ?? WalkIsolateRunner();

  static final _log = Logger('platform.files');

  final WalkIsolateRunner _runner;

  /// Mount points the walk must know; empty where folders cannot be mounted.
  Set<String> mountPoints();

  @override
  Future<AudioListing> listAudio({
    required String root,
    required Set<String> excludedKeys,
    int skipShorterThanMs = 0,
    bool respectNomedia = false,
  }) async {
    final listing = await _runner.run(
      WalkRequest(
        root: root,
        excludedKeys: excludedKeys,
        mountPoints: mountPoints(),
        respectNomedia: respectNomedia,
      ),
    );
    if (listing.skippedLinks > 0) {
      _log.info('$root: ${listing.skippedLinks} folder links not followed');
    }
    if (listing.undecodableNames > 0) {
      _log.warning(
        '$root: ${listing.undecodableNames} names are not valid UTF-8 '
        '(e.g. in ${listing.undecodableSampleDirs.join(', ')})',
      );
    }
    return listing;
  }

  @override
  Future<AudioFoldersResult> audioFolders({int minDurationMs = 30000}) async =>
      const AudioFoldersListed([]);

  @override
  Future<MediaIndexRefresh> refreshMediaIndex({
    required List<String> volumeRoots,
    required List<String> folders,
  }) => throw UnsupportedError('There is no media index to refresh');

  @override
  Future<String> canonicalize(String path) async {
    try {
      // Links first: `link/..` is the parent of the link's target.
      return _stripTrailingSlash(await Directory(path).resolveSymbolicLinks());
    } on FileSystemException catch (error) {
      final normalized = _stripTrailingSlash(p.normalize(path));
      _log.fine('Could not resolve $normalized: $error');
      return normalized;
    }
  }

  static String _stripTrailingSlash(String path) =>
      path.length > 1 && path.endsWith('/')
      ? path.substring(0, path.length - 1)
      : path;
}
